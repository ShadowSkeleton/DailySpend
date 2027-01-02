import CoreGraphics
import Foundation
import ImageIO
import Vision
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Whether receipts can be read item by item on this device. Every path is
/// on-device: DailySpend uses Apple's system model only, never a server model.
nonisolated enum ReceiptIntelligenceStatus: Equatable, Sendable {
    case ready
    case appleIntelligenceOff
    case modelDownloading
    case deviceNotSupported
    case systemTooOld

    static var current: ReceiptIntelligenceStatus {
        #if DEBUG
        // Matches `ReceiptDraft.uiTestLaunchArgument`: UI tests feed a fixed
        // receipt, so they need the itemized controls on every simulator.
        if ProcessInfo.processInfo.arguments.contains("-ui-test-receipt") { return .ready }
        #endif
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .ready
            case .unavailable(.appleIntelligenceNotEnabled):
                return .appleIntelligenceOff
            case .unavailable(.modelNotReady):
                return .modelDownloading
            case .unavailable:
                return .deviceNotSupported
            @unknown default:
                return .deviceNotSupported
            }
        }
        #endif
        return .systemTooOld
    }

    var canReadItems: Bool { self == .ready }

    var title: String {
        switch self {
        case .ready:
            return L10n.isZh ? "已开启 · 在设备上处理" : "On · Processed on this device"
        case .appleIntelligenceOff:
            return L10n.isZh ? "请在系统设置中开启 Apple 智能" : "Turn on Apple Intelligence in Settings"
        case .modelDownloading:
            return L10n.isZh ? "Apple 智能模型正在下载" : "Apple Intelligence is still downloading"
        case .deviceNotSupported:
            return L10n.isZh ? "此设备仅支持识别总额" : "This device reads totals only"
        case .systemTooOld:
            return L10n.isZh ? "升级到 iOS 26 以识别明细" : "Update to iOS 26 to read items"
        }
    }
}

/// One captured receipt page. Orientation is carried separately because
/// photos are often stored sideways with an orientation flag.
nonisolated struct ReceiptPage: @unchecked Sendable {
    let image: CGImage
    let orientation: CGImagePropertyOrientation
}

enum ReceiptReadingError: LocalizedError, Equatable {
    case noText
    case nothingFound

    var errorDescription: String? {
        switch self {
        case .noText:
            return L10n.isZh ? "没有在图片中找到文字。请在光线充足处拍摄完整的收据。" : "No text was found. Try again with the whole receipt in good light."
        case .nothingFound:
            return L10n.isZh ? "没有找到收据总额。你可以手动输入金额。" : "No total was found on this receipt. You can enter the amount manually."
        }
    }
}

protocol ReceiptReading: Sendable {
    func read(_ pages: [ReceiptPage]) async throws -> ReceiptDraft
    /// The same, and says where things are printed as soon as that is known.
    func read(_ pages: [ReceiptPage], onRecognized: @escaping @Sendable (ReceiptReadingPlaces) -> Void) async throws -> ReceiptDraft
}

extension ReceiptReading {
    func read(_ pages: [ReceiptPage], onRecognized: @escaping @Sendable (ReceiptReadingPlaces) -> Void) async throws -> ReceiptDraft { try await read(pages) }
}

/// Stops waiting for work that takes too long. The on-device model can write
/// without end, and a scan must always finish.
nonisolated enum ReceiptTimeLimit {
    struct Exceeded: Error {}

    /// Runs `work` until `deadline`. It returns at the deadline, or as soon as
    /// the scan is cancelled, even when the work ignores being cancelled.
    static func run<Value: Sendable>(until deadline: ContinuousClock.Instant,
                                     _ work: @escaping @Sendable () async throws -> Value) async throws -> Value {
        let (results, continuation) = AsyncThrowingStream.makeStream(of: Value.self)
        let worker = Task {
            do {
                continuation.yield(try await work())
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        let timer = Task {
            try await Task.sleep(until: deadline, clock: .continuous)
            continuation.finish(throwing: Exceeded())
        }
        defer {
            worker.cancel()
            timer.cancel()
        }
        for try await value in results { return value }
        throw CancellationError()
    }
}

/// Reads receipts with Vision, then asks Apple's on-device model to structure
/// the text. Devices without Apple Intelligence keep the earlier behaviour:
/// Vision plus the deterministic total parser.
nonisolated struct ReceiptReader: ReceiptReading {
    /// Structures the rows; nil uses this device's model when it has one.
    /// Tests pass their own to check what happens when a model fails.
    var modelReading: (@Sendable (_ rows: [String]) async throws -> ReceiptDraft)?
    /// The closer look before the model reads takes about a second.
    var closerLookLimit: Duration = .seconds(8)

    func read(_ pages: [ReceiptPage]) async throws -> ReceiptDraft { try await read(pages) { _ in } }

    func read(_ pages: [ReceiptPage], onRecognized: @escaping @Sendable (ReceiptReadingPlaces) -> Void) async throws -> ReceiptDraft {
        let recognized = try await Self.recognize(pages)
        onRecognized(ReceiptReadingPlaces(recognized))
        let lines = recognized.map(\.lines)
        guard lines.contains(where: { !ReceiptTextLayout.rows(from: $0).isEmpty }) else { throw ReceiptReadingError.noText }

        if let modelReading = modelReading ?? Self.deviceModelReading(of: recognized) {
            do {
                let rows = try await Self.itemRows(of: recognized, within: closerLookLimit)
                let draft = try await modelReading(rows)
                #if DEBUG
                Self.saveDebugLog(rows: rows, draft: draft)
                #endif
                if draft.amountToRecord != nil || !draft.items.isEmpty { return draft.placed(in: recognized) }
            } catch is CancellationError where Task.isCancelled {
                throw CancellationError()
            } catch {
                // Guardrails, an unsupported language, a busy model, or one
                // that never finishes should never block scanning. The total
                // parser below still works.
                #if DEBUG
                print("Receipt model fell back to text recognition: \(error)")
                #endif
            }
        }

        try Task.checkCancellation()
        guard let total = Self.totalOnly(from: lines) else { throw ReceiptReadingError.nothingFound }
        return ReceiptDraft(total: Money(total), source: .textRecognition).placed(in: recognized)
    }

    private static func deviceModelReading(of pages: [RecognizedPage]) -> (@Sendable ([String]) async throws -> ReceiptDraft)? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), ReceiptIntelligenceStatus.current == .ready {
            let extractor = ReceiptModelExtractor(lookAgain: { try await itemRows(of: pages, rereadingAmounts: true) })
            return { try await extractor.extract(rows: $0) }
        }
        #endif
        return nil
    }

    /// The payable total alone, read without a model. It is usually on the
    /// last page of a long receipt. Whole rows keep a "Total" label beside its
    /// amount; the original fragments remain a fallback for unusual layouts.
    static func totalOnly(from pages: [[ReceiptAmountParser.Line]]) -> Double? {
        for page in pages.reversed() {
            let rows = ReceiptTextLayout.rowLines(from: page)
            guard let amount = ReceiptAmountParser.bestAmount(from: rows) ?? ReceiptAmountParser.bestAmount(from: page) else { continue }
            // The cash handed over can look just like a total.
            if let spent = ReceiptCash(rows: rows.map(\.text)).spent(insteadOf: Money(amount), allowingAdjustments: true) {
                return spent.amount
            }
        }
        return nil
    }

    #if DEBUG
    /// Debug builds keep the last scan's recognized rows and reading in the
    /// app's caches, so a misread on a test device can be diagnosed. Release
    /// builds never write receipt text anywhere.
    static func saveDebugLog(rows: [String], draft: ReceiptDraft) {
        guard let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
        let text = "ROWS\n" + rows.joined(separator: "\n") + "\n\nREAD\n\(draft)\n"
        try? text.write(to: folder.appendingPathComponent("last-receipt-scan.txt"), atomically: true, encoding: .utf8)
    }
    #endif

    /// Starts loading the model while the camera is open, so reading begins
    /// sooner after capture. It does nothing when the model is unavailable.
    static func prepare() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), ReceiptIntelligenceStatus.current == .ready {
            LanguageModelSession(instructions: ReceiptModelExtractor.instructions).prewarm()
        }
        #endif
    }

    /// The text found on one page, straightened, and what is needed to look
    /// at the photo again.
    struct RecognizedPage: Sendable {
        let page: ReceiptPage
        let lines: [ReceiptAmountParser.Line]
        let angle: CGFloat
    }

    /// Recognized, straightened text fragments for each page.
    static func recognizeText(in pages: [ReceiptPage]) async throws -> [[ReceiptAmountParser.Line]] {
        try await recognize(pages).map(\.lines)
    }

    /// The rows a model reads: add-ons are marked, and quantities that text
    /// recognition missed are filled in from the photo.
    @concurrent
    static func itemRows(of pages: [RecognizedPage], rereadingAmounts: Bool = false) async throws -> [String] {
        try pages.flatMap { recognized in
            try Task.checkCancellation()
            return ReceiptSecondLook.rows(for: recognized.lines, page: recognized.page, angle: recognized.angle,
                                          rereadingAmounts: rereadingAmounts)
        }
    }

    /// As above, but when it takes too long the rows are used as recognized.
    static func itemRows(of pages: [RecognizedPage], within limit: Duration) async throws -> [String] {
        do {
            return try await ReceiptTimeLimit.run(until: .now + limit) { try await itemRows(of: pages) }
        } catch is ReceiptTimeLimit.Exceeded {
            return pages.flatMap { ReceiptItemTable(lines: $0.lines).rows }
        }
    }

    @concurrent
    static func recognize(_ pages: [ReceiptPage]) async throws -> [RecognizedPage] {
        try pages.map { page in
            try Task.checkCancellation()
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            // With English listed first and no detection, Chinese receipts
            // came back as unreadable Latin characters. Detection reads both;
            // the person's own language still breaks ties.
            request.automaticallyDetectsLanguage = true
            request.recognitionLanguages = L10n.isZh
                ? ["zh-Hans", "zh-Hant", "en-US"]
                : ["en-US", "zh-Hans", "zh-Hant"]
            try VNImageRequestHandler(cgImage: page.image, orientation: page.orientation).perform([request])
            let observations = request.results ?? []
            let lines = observations.compactMap { observation in
                observation.topCandidates(1).first.map {
                    ReceiptAmountParser.Line(text: $0.string, boundingBox: observation.boundingBox)
                }
            }
            // Observations use the upright image, and so does the tilt.
            let size = page.uprightSize
            let baselineAngle = ReceiptSkew.angle(
                baselines: observations.map { (left: $0.bottomLeft, right: $0.bottomRight, height: $0.boundingBox.height) },
                imageSize: size
            )
            let angle = ReceiptSkew.angle(aligning: lines, from: baselineAngle, imageSize: size)
            let straight = ReceiptSkew.straighten(lines, angle: angle, imageSize: size)
            return RecognizedPage(page: page, lines: ReceiptWrappedNames.joined(ReceiptTextLayout.addingCents(to: straight)), angle: angle)
        }
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
extension GenerationOptions {
    /// Always the most likely answer, so the same words read the same way.
    /// Xcode 27 renamed the label; CI still builds with Xcode 26.
    static var mostLikely: GenerationOptions {
        #if compiler(>=6.4)
        GenerationOptions(samplingMode: .greedy)
        #else
        GenerationOptions(sampling: .greedy)
        #endif
    }
}

@available(iOS 26.0, *)
@Generable(description: "Values printed on one purchase receipt")
nonisolated struct GeneratedReceipt {
    @Guide(description: "Store, restaurant, or business name as printed, without address or phone")
    var merchant: String?

    @Guide(description: "Purchase date as YYYY-MM-DD, only if printed")
    var date: String?

    @Guide(description: "ISO 4217 currency code only if shown, such as USD, EUR, CNY")
    var currencyCode: String?

    @Guide(description: "Purchased products, dishes, or services in printed order", .maximumCount(60))
    var items: [GeneratedReceiptItem]

    @Guide(description: "Subtotal before tax and tip, exactly as printed")
    var subtotal: String?

    @Guide(description: "Total discount or coupon amount as a number, only if printed on its own summary row")
    var discount: String?

    @Guide(description: "Total tax, VAT, or GST as a number. Not a service charge.")
    var tax: String?

    @Guide(description: "Tip, gratuity, or service charge (服务费) actually charged, as a number. Ignore suggested tip tables.")
    var tip: String?

    @Guide(description: "Final amount paid or due, exactly as printed")
    var total: String?

    @Guide(description: "True only for a restaurant, bar, cafe, food delivery, or ride where a tip is customary. False for supermarkets, grocery stores, pharmacies, and other shops.")
    var isTippedService: Bool

    @Guide(description: "Spending category. Food: restaurants, cafes, bars, takeout, food delivery. Grocery: supermarkets, grocery and convenience stores. Shopping: clothing, electronics, household goods, general retail. Transport: rides, taxis, transit, fuel, parking. Housing: rent, furniture, home repair. Entertainment: movies, concerts, events, games, streaming. Health: pharmacy, medical, dental, fitness. Utilities: electricity, water, gas, phone, internet. Other: anything else.",
           .anyOf(["Food", "Grocery", "Shopping", "Transport", "Housing", "Entertainment", "Health", "Utilities", "Other"]))
    var category: String
}

@available(iOS 26.0, *)
@Generable(description: "One purchased line on a receipt")
nonisolated struct GeneratedReceiptItem {
    @Guide(description: "Item name as printed, without SKU codes or prices")
    var name: String

    @Guide(description: "How many units were bought. A number printed before the item name, or a separate quantity column, is the quantity; 1 if none is printed. Pack sizes and weights such as 12CT, 10枚, or 5kg are part of the name, not the quantity.", .range(1...99))
    var quantity: Int

    @Guide(description: "Line total printed at the right of the row, such as 12.50, not a unit price")
    var price: String
}

@available(iOS 26.0, *)
nonisolated struct ReceiptModelExtractor {
    static let instructions = """
    You read the text of one receipt. The text came from OCR: each line is one printed row, and " | " separates columns on the same row.
    Copy values exactly as printed. Never calculate, estimate, convert, or invent a value. If a value is not printed, leave it empty.
    Every amount is a number only, such as 12.50, never a word or label.
    Items are the products, dishes, or services bought. Do not list subtotal, tax, tip, service charge, total, payment, card, cash, change, or loyalty rows as items.
    """

    /// One reading by the model, optionally told what to look at again.
    /// Tests pass their own; nil asks this device's model.
    var generate: (@Sendable (_ rows: [String], _ hint: String?) async throws -> ReceiptDraft)?
    /// Nil uses the limit for the receipt's length.
    var timeLimit: Duration?
    /// The rows again after a closer look at the photo, for a reading that
    /// doesn't check out. Nil reads the same rows twice.
    var lookAgain: (@Sendable () async throws -> [String])?

    /// How long the model may take, both reads together. The longest test
    /// receipts, about 50 rows, need 10 seconds a read on a fast Mac, so long
    /// receipts get more time for slower devices to finish.
    static func timeLimit(forRowCount count: Int) -> Duration {
        .seconds(max(20, count))
    }

    func extract(rows: [String]) async throws -> ReceiptDraft {
        let read = generate ?? { try await ReceiptModelExtractor().generatedDraft(rows: $0, hint: $1) }
        let deadline = ContinuousClock.now + (timeLimit ?? Self.timeLimit(forRowCount: rows.count))
        let first = try await ReceiptTimeLimit.run(until: deadline) { try await read(rows, nil) }
            .grounded(in: rows).reconciled()
        guard first.issueSeverity >= 2 else { return first }
        // A reading that doesn't check out gets one more careful read: of the
        // amounts seen up close when they differ, or else of the same rows,
        // told what went wrong. Whichever has fewer problems is kept. The first
        // one stands if the second fails or the time runs out.
        try Task.checkCancellation()
        let hint = Self.hint(for: first)
        let lookAgain = lookAgain
        let second = try? await ReceiptTimeLimit.run(until: deadline) {
            if let closer = try? await lookAgain?(), closer != rows {
                return try await read(closer, nil).grounded(in: closer).reconciled()
            }
            return try await read(rows, hint).grounded(in: rows).reconciled()
        }
        try Task.checkCancellation()
        guard let second else { return first }
        return second.issueSeverity < first.issueSeverity ? second : first
    }

    /// What to look at again, in the model's terms.
    static func hint(for draft: ReceiptDraft) -> String {
        var notes = ["Read every amount again exactly as printed."]
        for issue in draft.issues {
            switch issue {
            case .totalNotFound:
                notes.append("Find the amount on the Total row.")
            case .totalNotPrinted(let total):
                notes.append("The total \(total.amount) is not printed on the receipt. Use the amount on the Total row.")
            case .totalMismatch:
                notes.append("Subtotal, tax, and tip must match the amounts printed on those rows, and the total must be the Total row.")
            case .itemsAdjusted:
                notes.append("List every item row once with its printed line price; don't add or repeat items.")
            case .amountDiffers, .differentCurrency, .textTruncated:
                break
            }
        }
        return notes.joined(separator: " ")
    }

    /// The model's reading as is, before it is checked against the rows.
    private func generatedDraft(rows: [String], hint: String? = nil) async throws -> ReceiptDraft {
        var budget = ReceiptTextLayout.defaultCharacterBudget
        while true {
            let prompt = ReceiptTextLayout.prompt(fromRows: rows, characterBudget: budget)
            // A fresh session per receipt: earlier receipts must never leak
            // into the next one through the conversation transcript.
            let session = LanguageModelSession(instructions: Self.instructions)
            do {
                let response = try await session.respond(
                    to: (hint.map { "Note: \($0)\n\n" } ?? "") + "Receipt text:\n\(prompt.text)",
                    generating: GeneratedReceipt.self,
                    options: .mostLikely
                )
                return ReceiptDraft(response.content, truncated: prompt.truncated)
            } catch let error where Self.isContextOverflow(error) && budget > 1_200 {
                budget = budget * 6 / 10
            }
        }
    }

    private static func isContextOverflow(_ error: Error) -> Bool {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *), let error = error as? LanguageModelError,
           case .contextSizeExceeded = error {
            return true
        }
        #endif
        if let error = error as? LanguageModelSession.GenerationError,
           case .exceededContextWindowSize = error {
            return true
        }
        return false
    }
}

@available(iOS 26.0, *)
extension ReceiptDraft {
    nonisolated init(_ generated: GeneratedReceipt, truncated: Bool) {
        self.init(
            merchant: generated.merchant,
            date: ReceiptNumberParser.date(from: generated.date),
            currencyCode: generated.currencyCode,
            // A price that isn't a number stays 0 until the printed row fills
            // it in; items still at 0 are left out.
            items: generated.items.map { item in
                LineItem(name: item.name, quantity: item.quantity, price: ReceiptNumberParser.money(from: item.price) ?? .zero)
            },
            subtotal: ReceiptNumberParser.money(from: generated.subtotal),
            discount: ReceiptNumberParser.money(from: generated.discount),
            tax: ReceiptNumberParser.money(from: generated.tax),
            tip: ReceiptNumberParser.money(from: generated.tip),
            total: ReceiptNumberParser.money(from: generated.total),
            category: generated.category,
            isTippedService: generated.isTippedService,
            source: .appleIntelligence,
            wasTextTruncated: truncated
        )
    }
}
#endif
