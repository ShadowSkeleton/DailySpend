import PhotosUI
import SwiftUI
import XCTest
@testable import DailySpend

/// The receipt beside the form on an open iPhone Duo.
@MainActor
final class ReceiptReviewTests: XCTestCase {
    private func cents(_ value: Int64) -> Money { Money(minorUnits: value) }

    /// 10.00, 0.90 tax, and 2.00 tip.
    private func reading(total: Int64?, isPrinted: Bool? = true, date: Date? = nil) -> ReceiptDraft {
        ReceiptDraft(merchant: "Blue Door Coffee", date: date, items: [.init(name: "Latte", quantity: 1, price: cents(1_000))],
                     subtotal: cents(1_000), tax: cents(90), tip: cents(200), total: total.map(cents), source: .appleIntelligence, totalIsPrinted: isPrinted)
    }

    private func words(_ draft: ReceiptDraft, with amount: Int64?) -> ReceiptDraftWords {
        ReceiptDraftWords(draft: draft.checked(with: amount.map(cents)), context: .expense)
    }

    // MARK: - The headline

    func testTheHeadlineFollowsTheAmountInTheForm() {
        let right = reading(total: 1_290)
        XCTAssertEqual(right.checked(with: cents(1_290)), right)
        XCTAssertEqual(right.checked(with: nil), right, "An empty field says nothing yet")
        XCTAssertEqual(words(right, with: 1_290).title, "Amounts check out")
        XCTAssertEqual(words(right, with: 1_290).totalColor(.teal), .green)

        let typed = words(right, with: 1_300)
        XCTAssertEqual(typed.title, "Check 1 thing before saving")
        XCTAssertEqual(typed.warnings, ["Check the amount. The receipt comes to $12.90, but the form has $13.00."])
        XCTAssertFalse(typed.hasScanIssues, "Scanning again wouldn't change what was typed")
        XCTAssertEqual(typed.totalColor(.teal), .orange)
    }

    func testAMisreadTotalIsPutRightByHand() {
        let misread = reading(total: 1_240)
        XCTAssertEqual(words(misread, with: 1_240).title, "Check 1 thing before saving")
        XCTAssertTrue(words(misread, with: 1_240).warnings[0].contains("the total reads $12.40"))
        XCTAssertTrue(words(misread, with: 1_240).hasScanIssues)
        XCTAssertEqual(words(misread, with: 1_290).title, "Amounts check out")
        XCTAssertEqual(words(misread, with: 1_290).totalColor(.teal), .green)
        XCTAssertEqual(words(misread, with: 1_300).warnings, ["Check the amount. The receipt comes to $12.90, but the form has $13.00."])
    }

    func testAMissingTotalIsTypedIn() {
        let missing = reading(total: nil, isPrinted: nil)
        XCTAssertEqual(words(missing, with: nil).warnings, ["Enter the total. It couldn’t be found on the receipt."])
        XCTAssertEqual(words(missing, with: 1_290).title, "Amounts check out")
        // Nothing to check it with.
        var bare = ReceiptDraft(source: .appleIntelligence)
        XCTAssertEqual(words(bare, with: 1_290).title, "Filled from receipt")
        // Only the total was read, and it can be wrong.
        bare = ReceiptDraft(total: cents(1_290), source: .textRecognition)
        XCTAssertEqual(words(bare, with: 1_300).title, "Filled from receipt")
        XCTAssertEqual(words(bare, with: 1_300).totalColor(.teal), .teal)
    }

    func testSeveralThingsToCheck() {
        let old = reading(total: 1_290, date: Date(timeIntervalSinceNow: -90 * 86_400))
        XCTAssertEqual(words(old, with: 1_290).title, "Check 1 thing before saving", "Its month")
        XCTAssertEqual(words(old, with: 1_290).totalColor(.teal), .green, "The total itself is right")
        XCTAssertEqual(words(old, with: 1_300).title, "Check 2 things before saving")
    }

    /// Items that leave a question say nothing against the total.
    func testTheTotalIsJudgedByItself() {
        var draft = reading(total: 1_290)
        draft.items[0].price = cents(950)
        XCTAssertFalse(draft.isVerified)
        XCTAssertEqual(words(draft, with: 1_290).title, "Filled from receipt")
        XCTAssertEqual(words(draft, with: 1_290).totalColor(.teal), .green, "10.00, 0.90, and 2.00 are 12.90")
        XCTAssertEqual(words(reading(total: 1_290, isPrinted: nil), with: 1_290).totalColor(.teal), .teal, "Not found on the receipt")
    }

    /// A receipt without a subtotal is checked by its items.
    func testATotalThatOnlyTheItemsCheck() {
        let draft = ReceiptDraft(items: [.init(name: "Bagel", quantity: 1, price: cents(450)), .init(name: "Tea", quantity: 1, price: cents(300))],
                                 total: cents(750), source: .appleIntelligence, totalIsPrinted: true)
        XCTAssertTrue(draft.isVerified)
        XCTAssertEqual(words(draft, with: 570).warnings, ["Check the amount. The receipt comes to $7.50, but the form has $5.70."])
    }

    func testCheckingChangesNothingElse() {
        let draft = reading(total: 1_290), checked = draft.checked(with: cents(5))
        XCTAssertEqual(checked.items, draft.items)
        XCTAssertEqual(checked.subtotal, draft.subtotal)
        XCTAssertEqual(checked.suggestedNote, draft.suggestedNote)
        XCTAssertEqual(checked.checked(with: cents(1_290)).total, cents(1_290))
    }

    // MARK: - The total in the photo

    private static let size = CGSize(width: 1_000, height: 2_000)

    /// A row at `y` points from the top of a photo that leans by `angle`.
    private func row(_ name: String, _ price: String?, y: CGFloat, leaning angle: CGFloat = 0) -> [ReceiptAmountParser.Line] {
        func line(_ text: String, x: CGFloat, width: CGFloat) -> ReceiptAmountParser.Line {
            let height: CGFloat = 40, middle = CGPoint(x: Self.size.width / 2, y: Self.size.height / 2)
            let dx = x + width / 2 - middle.x, dy = middle.y - y
            let turned = CGPoint(x: middle.x + dx * cos(angle) - dy * sin(angle), y: middle.y + dx * sin(angle) + dy * cos(angle))
            let bounds = CGSize(width: width, height: height + width * abs(sin(angle)))
            return ReceiptAmountParser.Line(text: text, boundingBox: CGRect(x: (turned.x - bounds.width / 2) / Self.size.width, y: (turned.y - bounds.height / 2) / Self.size.height,
                                                                          width: bounds.width / Self.size.width, height: bounds.height / Self.size.height))
        }
        return [line(name, x: 100, width: 300)] + (price.map { [line($0, x: 750, width: 150)] } ?? [])
    }

    private func page(_ rows: [[ReceiptAmountParser.Line]], leaning angle: CGFloat = 0, orientation: CGImagePropertyOrientation = .up) throws -> ReceiptReader.RecognizedPage {
        let isSideways = orientation == .right
        let image = try blankImage(width: isSideways ? 2_000 : 1_000, height: isSideways ? 1_000 : 2_000)
        return ReceiptReader.RecognizedPage(page: ReceiptPage(image: image, orientation: orientation),
                                            lines: ReceiptSkew.straighten(rows.flatMap { $0 }, angle: angle, imageSize: Self.size), angle: angle)
    }

    private func blankImage(width: Int, height: Int, onRelease: (() -> Void)? = nil) throws -> CGImage {
        final class Box { let action: (() -> Void)?; init(_ action: (() -> Void)?) { self.action = action }; nonisolated deinit { } }
        let bytes = UnsafeMutableRawPointer.allocate(byteCount: width * height, alignment: 1)
        bytes.initializeMemory(as: UInt8.self, repeating: 255, count: width * height)
        let provider = try XCTUnwrap(CGDataProvider(dataInfo: Unmanaged.passRetained(Box(onRelease)).toOpaque(), data: bytes, size: width * height) { info, data, _ in
            UnsafeMutableRawPointer(mutating: data).deallocate()
            if let info { Unmanaged<Box>.fromOpaque(info).takeRetainedValue().action?() }
        })
        return try XCTUnwrap(CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                     bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    func testTheRowThatNamesTheTotal() throws {
        let photo = try page([row("Latte", "12.90", y: 400), row("Subtotal", "12.90", y: 600), row("Total", "12.90", y: 800), row("Visa", "12.90", y: 1_000)])
        let place = try XCTUnwrap(ReceiptPlace.total(cents(1_290), in: [photo]))
        XCTAssertEqual(place.frame.midY, 800, accuracy: 1)
        XCTAssertEqual(place.frame.minX, 100, accuracy: 1)
        XCTAssertEqual(place.frame.maxX, 900, accuracy: 1)
        XCTAssertEqual(place.frame.height, 40, accuracy: 1)
        XCTAssertNil(ReceiptPlace.total(cents(1_300), in: [photo]), "Not printed anywhere")
        XCTAssertNil(ReceiptPlace.total(nil, in: [photo]))
    }

    func testNoRowIsBetterThanAWrongOne() throws {
        let unnamed = try page([row("Visa", "12.90", y: 400), row("Approved", "12.90", y: 600)])
        XCTAssertNil(ReceiptPlace.total(cents(1_290), in: [unnamed]))
        let only = try page([row("Latte", "10.00", y: 400), row("Visa", "12.90", y: 600)])
        XCTAssertEqual(try XCTUnwrap(ReceiptPlace.total(cents(1_290), in: [only])).frame.midY, 600, accuracy: 1)
        let above = try page([row("Total", nil, y: 400), row("12.90", nil, y: 500), row("Visa", "12.90", y: 700)])
        XCTAssertEqual(try XCTUnwrap(ReceiptPlace.total(cents(1_290), in: [above])).frame.midY, 500, accuracy: 1)
    }

    func testALeaningAndASidewaysPhoto() throws {
        for angle in [-0.06, 0.04] as [CGFloat] {
            let rows = [("Latte", "10.00", 400), ("Tax", "2.90", 600), ("Total", "12.90", 1_500)].map { row($0.0, $0.1, y: $0.2, leaning: angle) }
            let place = try XCTUnwrap(ReceiptPlace.total(cents(1_290), in: [page(rows, leaning: angle)]))
            // The middle of the row, where it was before it was straightened.
            XCTAssertEqual(place.frame.midX, 500 + 500 * sin(angle), accuracy: 6)
            XCTAssertEqual(place.frame.midY, 1_000 + 500 * cos(angle), accuracy: 6)
            XCTAssertEqual(place.frame.height, 40, accuracy: 4, "As high as its text, not as its leaning bounds")
            XCTAssertEqual(place.angle, -angle, accuracy: 0.001)
        }
        let sideways = try page([row("Total", "12.90", y: 800)], orientation: .right)
        XCTAssertEqual(sideways.page.uprightSize, Self.size)
        XCTAssertEqual(try XCTUnwrap(ReceiptPlace.total(cents(1_290), in: [sideways])).frame.midY, 800, accuracy: 1)
    }

    func testTheLastPhotoOfALongReceipt() throws {
        let first = try page([row("Total", "12.90", y: 800)]), last = try page([row("Total", "12.90", y: 300)])
        XCTAssertEqual(ReceiptPlace.total(cents(1_290), in: [first, last])?.page, 1)
    }

    // MARK: - The photo is only in memory, and only for as long as it is needed

    private struct Reader: ReceiptReading {
        var draft: ReceiptDraft?
        var delay: Duration = .zero
        func read(_ pages: [ReceiptPage]) async throws -> ReceiptDraft {
            try await Task.sleep(for: delay)
            guard let draft else { throw ReceiptReadingError.nothingFound }
            return draft
        }
    }

    private func waitUntil(_ message: String, _ condition: () -> Bool) async {
        for _ in 0..<400 where !condition() { try? await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(condition(), message)
    }

    /// Reads a photo whose memory tells when it is freed.
    private func scan(_ scanner: ReceiptScanController, freed: XCTestExpectation) throws {
        scanner.read([ReceiptPage(image: try blankImage(width: 8, height: 8) { freed.fulfill() }, orientation: .up)])
    }

    func testTheFormLetsGoOfThePhoto() async throws {
        // Saving and cancelling both close the form; the page can close the
        // result before that.
        for ending in [ExpenseFormLink.close, ExpenseFormLink.dismissReceipt] {
            let freed = expectation(description: "The photo is gone")
            let scanner = ReceiptScanController(reader: Reader(draft: reading(total: 1_290)), showsPhoto: true), form = ExpenseFormLink()
            scanner.onDraft = { [unowned scanner] draft in form.show(draft, sheet: scanner.sheet) }
            try scan(scanner, freed: freed)
            XCTAssertEqual(scanner.photo.count, 1, "Shown while it is read")
            await waitUntil("The form has it") { form.receipt != nil }
            XCTAssertNotNil(form.receipt?.sheet)
            XCTAssertTrue(scanner.photo.isEmpty)
            ending(form)()
            XCTAssertNil(form.receipt)
            await fulfillment(of: [freed], timeout: 5)
        }
    }

    func testAFailedOrCancelledScanLetsGoOfThePhoto() async throws {
        let failed = expectation(description: "Gone after a failure"), cancelled = expectation(description: "Gone after cancelling")
        let scanner = ReceiptScanController(reader: Reader(), showsPhoto: true)
        try scan(scanner, freed: failed)
        await waitUntil("It fails") { scanner.errorMessage != nil }
        XCTAssertTrue(scanner.photo.isEmpty)
        await fulfillment(of: [failed], timeout: 5)

        let slow = ReceiptScanController(reader: Reader(draft: reading(total: 1_290), delay: .seconds(60)), showsPhoto: true)
        slow.onDraft = { _ in XCTFail("Cancelled") }
        let form = ExpenseFormLink()
        form.follow(slow)
        try scan(slow, freed: cancelled)
        form.close()
        XCTAssertFalse(slow.isReading, "Closing the form ends its scan")
        XCTAssertTrue(slow.photo.isEmpty)
        await fulfillment(of: [cancelled], timeout: 5)
    }

    func testACancelledScanLeavesTheNextOneAlone() async throws {
        let scanner = ReceiptScanController(reader: Reader(draft: reading(total: 1_290), delay: .milliseconds(300)), showsPhoto: true)
        var drafts = 0
        scanner.onDraft = { _ in drafts += 1 }
        let page = ReceiptPage(image: try blankImage(width: 8, height: 8), orientation: .up)
        scanner.read([page])
        try await Task.sleep(for: .milliseconds(50))
        scanner.cancel()
        scanner.read([page])
        // The first one hears of its end now.
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(scanner.isReading)
        XCTAssertEqual(scanner.photo.count, 1)
        await waitUntil("The second is read") { drafts > 0 }
        XCTAssertEqual(drafts, 1)
        XCTAssertNil(scanner.errorMessage)
        XCTAssertFalse(scanner.isReading)
    }

    /// Cancelling while a picked photo is still being loaded, as from iCloud,
    /// is no failure.
    func testCancellingAPickedPhotoSaysNothing() async throws {
        let scanner = ReceiptScanController(reader: Reader(draft: reading(total: 1_290)))
        scanner.photoSelection = PhotosPickerItem(itemIdentifier: "no such photo")
        scanner.readSelectedPhoto()
        XCTAssertTrue(scanner.isReading)
        scanner.cancel()
        try await Task.sleep(for: .seconds(1))
        XCTAssertNil(scanner.errorMessage)
        XCTAssertFalse(scanner.isReading)

        scanner.photoSelection = PhotosPickerItem(itemIdentifier: "no such photo")
        scanner.readSelectedPhoto()
        await waitUntil("One that can't be opened still says so") { scanner.errorMessage != nil }
        XCTAssertFalse(scanner.isReading)
    }

    /// Every other device never keeps the photo at all.
    func testOnlyTwoPagesKeepThePhoto() async throws {
        let scanner = ReceiptScanController(reader: Reader(draft: reading(total: 1_290)))
        var photo: Int?
        scanner.onDraft = { [unowned scanner] _ in photo = scanner.photo.count }
        scanner.read([ReceiptPage(image: try blankImage(width: 8, height: 8), orientation: .up)])
        XCTAssertTrue(scanner.photo.isEmpty)
        await waitUntil("It is read") { photo != nil }
        XCTAssertEqual(photo, 0)
    }
}
