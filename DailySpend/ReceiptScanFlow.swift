import PhotosUI
import SwiftUI
import UIKit

enum ReceiptCaptureSource {
    case camera
    case photos
}

/// Owns one scan from capture to a finished draft. Each screen that scans
/// keeps its own controller, so a scan never fills a form it didn't start in.
@MainActor
@Observable
final class ReceiptScanController {
    // In iOS 18 to 26.3 the deinit Swift writes for a class of the main actor
    // can stop the app: when a task-local value is set and no task runs. An
    // empty one of our own doesn't go that way. Every such class has one, and
    // `MainActorClassTests` looks for new ones.
    nonisolated deinit { }

    var isCameraPresented = false
    var isPhotoPickerPresented = false
    var isCameraTipPresented = false
    var photoSelection: PhotosPickerItem?
    var errorMessage: String?
    private(set) var isReading = false
    /// What is being read, for the page of an open iPhone Duo that shows it.
    /// It is gone as soon as the reading ends; `onDraft` can still see it.
    private(set) var photo: [ReceiptPage] = []
    /// The same without the table it lies on, a moment later.
    private(set) var sheet: ReceiptSheet?
    /// Where its dishes and total are, once its text is recognized.
    private(set) var places: ReceiptReadingPlaces?
    /// Counts the readings, so that an earlier one can't say where things are.
    @ObservationIgnored private var reading = 0

    @ObservationIgnored var onDraft: ((ReceiptDraft) -> Void)?
    @ObservationIgnored private let reader: any ReceiptReading
    /// Only iPhone Duo has a page for the photo. Anywhere else it isn't kept.
    @ObservationIgnored var showsPhoto: Bool
    @ObservationIgnored private var readingTask: Task<Void, Never>?

    @ObservationIgnored private let finder: ReceiptCutout.Finder

    init(reader: any ReceiptReading = ReceiptReader(), showsPhoto: Bool = false, finder: @escaping ReceiptCutout.Finder = { PaperFinding(in: $0) }) {
        self.reader = reader
        self.finder = finder
        self.showsPhoto = showsPhoto
    }

    func start(_ source: ReceiptCaptureSource) {
        #if DEBUG
        // UI tests and screenshots can't drive the camera; this feeds a fixed
        // synthetic receipt through the same review path instead, with the
        // photo passed at launch, if any.
        if ProcessInfo.processInfo.arguments.contains(ReceiptDraft.uiTestLaunchArgument) {
            let isSlow = ProcessInfo.processInfo.arguments.contains(ReceiptDraft.uiTestSlowArgument)
            let page = showsPhoto ? ReceiptDraft.nextUITestReceiptFile() : nil
            guard isSlow || page != nil else {
                onDraft?(ReceiptDraft.uiTestSample)
                return
            }
            // Holds the reading on screen long enough to inspect it.
            isReading = true
            photo = page.map { [$0] } ?? []
            (sheet, places) = (nil, nil)
            reading += 1
            readingTask = Task { [reading] in
                await cutOut(in: reading)
                let pages = (try? await ReceiptReader.recognize(photo)) ?? []
                places = ReceiptReadingPlaces(pages)
                await keepInSight(places?.all ?? [], in: reading)
                if isSlow { try? await Task.sleep(for: .seconds(6)) }
                guard !Task.isCancelled else { return }
                var draft = ReceiptDraft.uiTestSample.placed(in: pages)
                draft.totalIsPrinted = draft.totalPlace == nil ? nil : true
                finish(draft)
            }
            return
        }
        // UI tests can't drive the photo picker; this reads the next image
        // file passed at launch with the real on-device reader.
        if let page = ReceiptDraft.nextUITestReceiptFile() {
            read([page])
            return
        }
        #endif
        ReceiptReader.prepare()
        switch source {
        case .camera:
            if UserDefaults.standard.object(forKey: "showScanTip") as? Bool ?? true {
                isCameraTipPresented = true
            } else {
                isCameraPresented = true
            }
        case .photos:
            isPhotoPickerPresented = true
        }
    }

    func read(_ pages: [ReceiptPage]) {
        readingTask?.cancel()
        isReading = true
        photo = showsPhoto ? pages : []
        (sheet, places) = (nil, nil)
        reading += 1
        let onRecognized = showsPhoto ? shower(of: reading) : nil
        readingTask = Task { [reading] in
            async let cut: Void = cutOut(in: reading)
            do {
                let draft = if let onRecognized { try await reader.read(pages, onRecognized: onRecognized) } else { try await reader.read(pages) }
                await cut
                await keepInSight([draft.totalPlace].compactMap(\.self), in: reading)
                guard !Task.isCancelled else { return }
                finish(draft)
            } catch {
                // Cancelling has ended it already, and another scan may have
                // begun since.
                guard !Task.isCancelled else { return }
                finish()
                if !(error is CancellationError) { errorMessage = error.localizedDescription }
            }
        }
    }

    /// Takes the places from where the text is recognized to the page that
    /// shows them, unless another reading has begun since.
    private func shower(of reading: Int) -> @Sendable (ReceiptReadingPlaces) -> Void {
        { [weak self] places in
            Task { @MainActor [weak self] in
                guard let self, isReading, reading == self.reading else { return }
                self.places = places
                await keepInSight(places.all, in: reading)
            }
        }
    }

    /// Takes the receipt off the table it lies on, while its text is read.
    private func cutOut(in reading: Int) async {
        guard !photo.isEmpty else { return }
        let sheet = await ReceiptSheet.make(of: photo, finder: finder)
        guard isReading, reading == self.reading else { return }
        self.sheet = sheet
        await keepInSight(places?.all ?? [], in: reading)
    }

    /// With two receipts in one photo, the other one can be what is read. Then
    /// the whole photo is shown.
    private func keepInSight(_ places: [ReceiptPlace], in reading: Int) async {
        guard let sheet, sheet.isCut, !sheet.has(places) else { return }
        let whole = await ReceiptSheet.make(of: photo, cutting: false)
        guard isReading, reading == self.reading else { return }
        self.sheet = whole
    }

    private func finish(_ draft: ReceiptDraft? = nil) {
        // The result first, so that there is never a moment with neither.
        if let draft { onDraft?(draft) }
        isReading = false
        photo = []
        (sheet, places) = (nil, nil)
    }

    /// Not while something is being read or asked.
    var canRead: Bool {
        !isReading && errorMessage == nil && !isCameraPresented && !isPhotoPickerPresented && !isCameraTipPresented
    }

    /// From here on, a dropped receipt is a picked photo.
    func read(dropped: [DroppedReceipt]) {
        guard canRead, let first = dropped.first else { return }
        guard dropped.count == 1 else {
            errorMessage = DroppedReceipt.Refusal.several.message
            return
        }
        switch first.page {
        case .success(let page):
            ReceiptReader.prepare()
            read([page])
        case .failure(let refusal):
            errorMessage = refusal.message
        }
    }

    func readSelectedPhoto() {
        guard let item = photoSelection else { return }
        photoSelection = nil
        isReading = true
        readingTask?.cancel()
        readingTask = Task {
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data),
                  let cgImage = image.cgImage else {
                // Cancelling has ended it already.
                guard !Task.isCancelled else { return }
                isReading = false
                errorMessage = L10n.isZh ? "无法打开这张照片。" : "This photo couldn’t be opened."
                return
            }
            guard !Task.isCancelled else { return }
            isReading = false
            read([ReceiptPage(image: cgImage, orientation: CGImagePropertyOrientation(image.imageOrientation))])
        }
    }

    func cancel() {
        readingTask?.cancel()
        readingTask = nil
        finish()
    }
}

/// Where the progress of a scan is shown.
enum ReceiptReadingPlace {
    /// Over this view, as on every other device.
    case here
    /// On the first page of an open iPhone Duo, in place of what it shows:
    /// wherever a scan starts, the receipt is on the same side. While the phone
    /// stands on a table, that is the half that faces you.
    case firstPage
    /// The same, but the first page sees to it itself, because it goes on to
    /// show the receipt beside the form.
    case ownFirstPage
    /// On the page beside this view, which waits meanwhile.
    case pageBeside
}

extension View {
    /// Presents the camera, photo picker, reading progress, and errors for a
    /// receipt scan started from this view.
    func receiptScanning(_ controller: ReceiptScanController, themeColor: Color, progress place: ReceiptReadingPlace = .here) -> some View {
        modifier(ReceiptScanningModifier(controller: controller, themeColor: themeColor, place: place))
    }
}

private struct ReceiptScanningModifier: ViewModifier {
    @Bindable var controller: ReceiptScanController
    let themeColor: Color
    let place: ReceiptReadingPlace
    @AppStorage("showScanTip") private var showScanTip = true
    @Environment(\.devicePosture) private var posture
    @Environment(\.isDuo) private var isDuo
    @Environment(DuoOpeningMotion.self) private var motion: DuoOpeningMotion?

    func body(content: Content) -> some View {
        content
            // Under the receipt it takes in what was read at once. Then it
            // comes back finished, instead of moving while it appears.
            .transaction(value: controller.isReading) { if isPage { $0.animation = nil } }
            .onChange(of: isDuo, initial: true) { _, isDuo in controller.showsPhoto = isDuo }
            // What lies under a veil waits, also for VoiceOver. A view that
            // shows the progress on a page of its own sees to it itself.
            .disabled(controller.isReading && place == .firstPage && posture != .compact)
            .fullScreenCover(isPresented: $controller.isCameraPresented) {
                ReceiptScannerView(
                    onCapture: { pages in
                        controller.isCameraPresented = false
                        controller.read(pages)
                    },
                    onCancel: { controller.isCameraPresented = false },
                    onError: { message in
                        controller.isCameraPresented = false
                        controller.errorMessage = message
                    }
                )
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $controller.isPhotoPickerPresented,
                          selection: $controller.photoSelection,
                          matching: .images)
            .onChange(of: controller.photoSelection) { _, item in
                if item != nil { controller.readSelectedPhoto() }
            }
            .overlay {
                if controller.isReading {
                    if isPage {
                        // On a page, one thing goes before the next comes: first
                        // what was there, and at the end the reading. So words
                        // are never on top of others.
                        FoldAwarePanes { ReceiptReadingVeil.background.ignoresSafeArea() } secondary: { Color.clear }
                            .ignoresSafeArea(.keyboard, edges: .bottom)
                            .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.14)), removal: .opacity.animation(ReceiptReadingPage.handover)))
                        progress.transition(.opacity.animation(.easeOut(duration: 0.14)))
                    } else {
                        progress.transition(.opacity)
                    }
                }
            }
            .animation(.snappy, value: controller.isReading)
            .overlay { if isPage { SecondPageVeil(isReading: controller.isReading) } }
            .onChange(of: controller.isReading) { _, isReading in motion?.isReadingReceipt = isReading }
            .alert(L10n.scanTipTitle, isPresented: $controller.isCameraTipPresented) {
                Button(L10n.dontShowAgain) { showScanTip = false; controller.isCameraPresented = true }
                Button(L10n.gotIt) { controller.isCameraPresented = true }
            } message: { Text(L10n.scanTipMessage) }
            .alert(L10n.isZh ? "无法读取收据" : "Couldn’t Read Receipt", isPresented: Binding(
                get: { controller.errorMessage != nil },
                set: { if !$0 { controller.errorMessage = nil } }
            )) {
                Button(L10n.ok, role: .cancel) { controller.errorMessage = nil }
            } message: {
                Text(controller.errorMessage ?? "")
            }
    }

    private var isPage: Bool { posture != .compact && (place == .firstPage || posture == .tabletop && place == .ownFirstPage) }

    @ViewBuilder
    private var progress: some View {
        let page = ReceiptReadingPage(sheet: controller.sheet, places: controller.places, themeColor: themeColor, onCancel: controller.cancel)
        switch (posture, place) {
        case (.compact, _), (_, .here), (.tabletop, .pageBeside):
            ReceiptReadingOverlay(themeColor: themeColor, onCancel: controller.cancel)
        case (.openFlat, .pageBeside):
            ReceiptReadingVeil()
        case (.openFlat, .ownFirstPage):
            FoldAwarePanes { Color.clear } secondary: { ReceiptReadingVeil() }
        case (.openFlat, .firstPage), (.tabletop, _):
            FoldAwarePanes { page } secondary: { Color.clear }
                .ignoresSafeArea(.keyboard, edges: .bottom)
        }
    }
}

/// Lies over what waits for a scan to finish.
private struct ReceiptReadingVeil: View {
    static var background: Color { Color(uiColor: .systemGroupedBackground) }
    static let thickness = 0.7

    var body: some View {
        Self.background.opacity(Self.thickness)
            .contentShape(Rectangle())
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

/// The veil over the second page while the first one shows a receipt. What it
/// covers can turn to something else once the receipt is read, and nobody should
/// see two pages in one: so it hides everything for a moment before it goes.
private struct SecondPageVeil: View {
    let isReading: Bool
    @State private var thickness = 0.0

    var body: some View {
        FoldAwarePanes { Color.clear } secondary: {
            if thickness > 0 || isReading {
                ReceiptReadingVeil.background.opacity(thickness)
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
            }
        }
        .ignoresSafeArea(.keyboard, edges: .bottom)
        .allowsHitTesting(isReading)
        .onChange(of: isReading, initial: true) { _, isReading in
            if isReading {
                withAnimation(.easeOut(duration: 0.14)) { thickness = ReceiptReadingVeil.thickness }
            } else if thickness > 0 {
                withAnimation(.easeOut(duration: 0.08)) { thickness = 1 } completion: {
                    guard !self.isReading else { return }
                    withAnimation(.easeInOut(duration: 0.3).delay(0.12)) { thickness = 0 }
                }
            }
        }
    }
}

/// Opens the camera, or offers Photos as well when both are available.
struct ReceiptScanButton: View {
    let controller: ReceiptScanController
    let themeColor: Color
    var title = L10n.isZh ? "扫描收据" : "Scan Receipt"

    var body: some View {
        Group {
            if ReceiptScannerView.isSupported {
                Menu {
                    Button { controller.start(.camera) } label: {
                        Label(L10n.isZh ? "用相机扫描" : "Scan with Camera", systemImage: "camera")
                    }
                    Button { controller.start(.photos) } label: {
                        Label(L10n.isZh ? "从照片中选择" : "Choose from Photos", systemImage: "photo.on.rectangle")
                    }
                } label: { label }
            } else {
                Button { controller.start(.photos) } label: { label }
            }
        }
        .accessibilityIdentifier("scan-receipt")
        .accessibilityHint(L10n.isZh ? "在设备上读取收据并填写金额" : "Reads a receipt on this device and fills in the amounts.")
    }

    private var label: some View {
        Label(title, systemImage: "doc.text.viewfinder")
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(themeColor)
            .background(themeColor.opacity(0.12), in: Capsule())
            .contentShape(Capsule())
    }
}

private struct ReceiptReadingOverlay: View {
    let themeColor: Color
    let onCancel: () -> Void

    @State private var appeared = false
    @State private var start = Date()

    var body: some View {
        ZStack {
            Color.black.opacity(0.12).ignoresSafeArea()
            VStack(spacing: 10) {
                ReceiptReadingAnimation(themeColor: themeColor, start: start)
                    .padding(.bottom, 2)
                ReceiptReadingStatus(start: start)
                Label(L10n.isZh ? "在此设备上处理" : "Processed on this device", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(L10n.cancel, action: onCancel)
                    .font(.subheadline.weight(.semibold))
                    .tint(themeColor)
                    .padding(.top, 4)
            }
            .padding(24)
            .frame(minWidth: 240)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 24))
            .shadow(color: .black.opacity(0.12), radius: 16, y: 8)
            .scaleEffect(appeared ? 1 : 0.88)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.isZh ? "正在读取收据" : "Reading receipt")
        }
        .onAppear {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.62)) { appeared = true }
        }
    }
}

/// What the reader is doing, in the order it is shown.
nonisolated enum ReceiptReadingStep: Int, CaseIterable {
    case reading, items, total, math

    /// Each is shown this long. The last one stays until the reading ends.
    static let duration: TimeInterval = 1.6

    static func at(_ time: TimeInterval) -> ReceiptReadingStep {
        ReceiptReadingStep(rawValue: min(max(Int(time / duration), 0), allCases.count - 1)) ?? .reading
    }

    /// How much of this step there is to see: it comes and goes smoothly.
    func presence(at time: TimeInterval) -> Double {
        let begin = Double(rawValue) * Self.duration, fade = 0.3
        func soft(_ x: Double) -> Double { let x = min(max(x, 0), 1); return x * x * (3 - 2 * x) }
        let coming = self == .reading ? 1 : soft((time - begin) / fade)
        let going = self == Self.allCases.last ? 0 : soft((time - begin - Self.duration) / fade)
        return coming * (1 - going)
    }

    var title: String {
        switch self {
        case .reading: L10n.isZh ? "正在读取收据…" : "Reading receipt…"
        case .items: L10n.isZh ? "正在识别项目…" : "Finding the items…"
        case .total: L10n.isZh ? "正在查找总额…" : "Spotting the total…"
        case .math: L10n.isZh ? "正在核对金额…" : "Checking the math…"
        }
    }

}

/// Steps through what the reader is doing, so a few seconds of waiting
/// feel like progress rather than a stall.
private struct ReceiptReadingStatus: View {
    let start: Date

    var body: some View {
        TimelineView(.periodic(from: start, by: ReceiptReadingStep.duration)) { context in
            ReceiptReadingWords(step: ReceiptReadingStep.at(context.date.timeIntervalSince(start)))
        }
    }
}

/// What is being done now, in words that push each other away.
struct ReceiptReadingWords: View {
    let step: ReceiptReadingStep
    /// Larger, on a page of its own.
    var isOnPage = false
    /// One line, at any text size.
    @ScaledMetric(relativeTo: .headline) private var line: CGFloat = 24

    var body: some View {
        ZStack {
            Text(step.title)
                .font(isOnPage ? .title3.bold() : .headline)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .id(step)
                .transition(.push(from: .bottom))
        }
        .frame(maxWidth: .infinity)
        .frame(height: isOnPage ? line * 1.25 : line)
        .clipped()
        // Around both words, or the old ones would be gone at once.
        .animation(.snappy, value: step)
    }
}

/// A star that twinkles beside a receipt.
struct ReceiptSparkle: View {
    let size: CGFloat
    let time: Double
    let phase: Double
    let themeColor: Color
    let isStill: Bool

    var body: some View {
        let pulse = isStill ? 0.8 : (sin(time * 3 + phase) + 1) / 2
        Image(systemName: "sparkle")
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(themeColor)
            .scaleEffect(0.6 + 0.5 * pulse)
            .rotationEffect(.degrees(pulse * 40))
            .opacity(0.35 + 0.65 * pulse)
    }
}

/// A receipt floating on a soft halo while it is read. First a beam sweeps
/// down it, and lines light up in the theme color; then a magnifying glass
/// goes from item to item, the total is outlined, and every line is ticked
/// off. Reduce Motion shows one still picture for each step.
private struct ReceiptReadingAnimation: View {
    let themeColor: Color
    let start: Date

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let paperSize = CGSize(width: 72, height: 94)
    private let lineWidths: [CGFloat] = [0.5, 0.82, 0.64, 0.74, 0.56]

    var body: some View {
        if reduceMotion {
            TimelineView(.periodic(from: start, by: ReceiptReadingStep.duration)) { context in
                let step = ReceiptReadingStep.at(context.date.timeIntervalSince(start))
                // In the middle of a step, and with every line ticked at the end.
                picture(at: 0.9, step: (Double(step.rawValue) + (step == .math ? 1.4 : 0.6)) * ReceiptReadingStep.duration)
            }
            .accessibilityHidden(true)
        } else {
            TimelineView(.animation) { context in
                let time = context.date.timeIntervalSince(start)
                picture(at: time, step: time)
            }
            .accessibilityHidden(true)
        }
    }

    /// `time` moves what always moves, and `step` what belongs to a step.
    private func picture(at time: Double, step: Double) -> some View {
        // Down the receipt and back, easing at each end like a scanner.
        let sweep = (1 - cos(time * 2.4)) / 2
        return ZStack {
            Circle()
                .fill(themeColor.opacity(0.14))
                .frame(width: 118, height: 118)
                .scaleEffect(1 + 0.05 * sin(time * 2.4))
            Circle()
                .stroke(themeColor.opacity(0.18), lineWidth: 1.5)
                .frame(width: 118, height: 118)
                .scaleEffect(1 + 0.18 * (time * 0.6).truncatingRemainder(dividingBy: 1))
                .opacity(reduceMotion ? 0 : 1 - (time * 0.6).truncatingRemainder(dividingBy: 1))

            ZStack {
                paper(sweep: sweep, step: step)
                glass(at: step)
                ticks(at: step)
            }
            .rotationEffect(.degrees(-4 + 3 * sin(time * 1.2)))
            .offset(y: -3 * sin(time * 2.4))

            sparkle(size: 15, time: time, phase: 0).offset(x: 46, y: -40)
            sparkle(size: 10, time: time, phase: 2.1).offset(x: -48, y: -22)
            sparkle(size: 12, time: time, phase: 4.2).offset(x: 44, y: 38)
                // The last tick is there.
                .opacity(1 - ReceiptReadingStep.math.presence(at: step))
        }
        .frame(width: 140, height: 132)
    }

    // MARK: The story

    /// Where the lines are on the paper, from its middle.
    private func rowY(_ row: Int) -> CGFloat { -paperSize.height / 2 + 15 + CGFloat(row) * 12 }

    /// Which item the magnifying glass is over, with the way between them.
    private func glassRow(at step: Double) -> Double {
        let part = (step - ReceiptReadingStep.duration) / ReceiptReadingStep.duration
        let along = min(max(part, 0), 1) * Double(lineWidths.count - 1)
        let row = along.rounded(.down), rest = along - row
        // It rests on each item for a moment.
        return row + min(max((rest - 0.35) / 0.65, 0), 1)
    }

    private func glass(at step: Double) -> some View {
        let presence = ReceiptReadingStep.items.presence(at: step)
        let row = glassRow(at: step)
        return Image(systemName: "magnifyingglass")
            .font(.system(size: 31, weight: .bold))
            .foregroundStyle(themeColor)
            .background(alignment: .topLeading) {
                Circle().fill(.white.opacity(0.55)).frame(width: 23, height: 23).offset(x: 3, y: 3)
            }
            .shadow(color: .black.opacity(0.14), radius: 4, y: 2)
            .scaleEffect(0.6 + 0.4 * presence)
            .offset(x: 9 + 9 * sin(row * .pi * 0.9), y: rowY(0) + CGFloat(row) * 12 + 5)
            .opacity(presence)
    }

    /// How many lines are checked, from 0 at the first item up to the total.
    /// It rests there, and begins again until the reading ends.
    private func checked(at step: Double) -> (rows: Double, fade: Double) {
        let period = 3.0, time = max(0, step - Double(ReceiptReadingStep.math.rawValue) * ReceiptReadingStep.duration)
        let turn = time.truncatingRemainder(dividingBy: period)
        let along = min(turn / 1.9, 1) * Double(lineWidths.count), row = along.rounded(.down)
        let rest = min(max((along - row - 0.3) / 0.7, 0), 1)
        let out = 1 - min(max((turn - period + 0.3) / 0.3, 0), 1), back = time < period ? 1 : min(turn / 0.25, 1)
        return (row + rest * rest * (3 - 2 * rest), out * back)
    }

    /// Each line is ticked off, and last the total.
    private func ticks(at step: Double) -> some View {
        let presence = ReceiptReadingStep.math.presence(at: step)
        let (rows, fade) = checked(at: step)
        return ForEach(0...lineWidths.count, id: \.self) { index in
            let isTotal = index == lineWidths.count
            let part = min(max((rows - Double(index) + (isTotal ? 0.25 : 0.1)) * 4, 0), 1)
            Image(systemName: isTotal ? "checkmark.circle.fill" : "checkmark")
                .font(.system(size: isTotal ? 17 : 9, weight: .heavy))
                .foregroundStyle(themeColor)
                .background { if isTotal { Circle().fill(.white).padding(-1.5) } }
                .scaleEffect(part * (1 + 0.35 * sin(.pi * part)))
                .offset(x: isTotal ? paperSize.width / 2 - 3 : 23, y: rowY(index))
                .opacity(presence * fade)
        }
    }

    /// How brightly a line glows. The beam lights it at first; then the glass
    /// finds the items, the total shines alone, and each line is checked.
    private func light(row: Int, sweep: Double, step: Double) -> Double {
        let rows = lineWidths.count + 1, isTotal = row == rows - 1
        let beam = lit(row: row, of: rows, sweep: sweep)
        let found = isTotal ? 0 : min(max(glassRow(at: step) - Double(row) + 1, 0), 1)
        let checks = checked(at: step), isChecked = min(max((checks.rows - Double(row) + 0.35) * 3, 0), 1) * checks.fade
        return min(1, beam * ReceiptReadingStep.reading.presence(at: step) + found * ReceiptReadingStep.items.presence(at: step)
            + (isTotal ? 1 : 0.25) * ReceiptReadingStep.total.presence(at: step) + (0.2 + 0.8 * isChecked) * ReceiptReadingStep.math.presence(at: step))
    }

    private func paper(sweep: Double, step: Double) -> some View {
        let rows = lineWidths.count + 1
        let beam = ReceiptReadingStep.reading.presence(at: step), outline = ReceiptReadingStep.total.presence(at: step)
        return ZStack(alignment: .topLeading) {
            ReceiptPaperShape()
                .fill(.white)
                .shadow(color: .black.opacity(0.14), radius: 6, y: 3)

            VStack(alignment: .leading, spacing: 8) {
                ForEach(lineWidths.indices, id: \.self) { index in
                    line(width: lineWidths[index], height: 4, lit: light(row: index, sweep: sweep, step: step))
                }
                HStack {
                    line(width: 0.3, height: 6, lit: light(row: rows - 1, sweep: sweep, step: step))
                    Spacer(minLength: 0)
                    line(width: 0.36, height: 6, lit: light(row: rows - 1, sweep: sweep, step: step))
                }
                .overlay {
                    // As the total is outlined on the photo of a receipt.
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(themeColor, lineWidth: 2)
                        .padding(.horizontal, -6)
                        .padding(.vertical, -5)
                        .scaleEffect(1.3 - 0.3 * outline)
                        .opacity(outline)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 13)

            LinearGradient(colors: [themeColor.opacity(0), themeColor.opacity(0.32)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: 22)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(themeColor)
                        .frame(height: 2)
                        .shadow(color: themeColor, radius: 4)
                }
                .offset(y: sweep * (paperSize.height - 12) - 12)
                .opacity(beam)
        }
        .frame(width: paperSize.width, height: paperSize.height)
        .clipShape(ReceiptPaperShape())
    }

    /// How brightly a row glows: full once the beam has passed it.
    private func lit(row: Int, of rows: Int, sweep: Double) -> Double {
        let position = (Double(row) + 0.5) / Double(rows)
        return min(max((sweep - position) * 6 + 0.5, 0), 1)
    }

    private func line(width: CGFloat, height: CGFloat, lit: Double) -> some View {
        Capsule()
            .fill(Color.black.opacity(0.12))
            .overlay(Capsule().fill(themeColor).opacity(lit))
            .frame(width: (paperSize.width - 24) * width, height: height)
    }

    private func sparkle(size: CGFloat, time: Double, phase: Double) -> some View {
        ReceiptSparkle(size: size, time: time, phase: phase, themeColor: themeColor, isStill: reduceMotion)
    }
}

/// A paper slip with rounded top corners and a torn, zigzag bottom edge.
private struct ReceiptPaperShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius: CGFloat = 8
        let tooth: CGFloat = 5
        let teeth = 7
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY - tooth))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + radius), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - tooth))
        let step = rect.width / CGFloat(teeth)
        for index in stride(from: teeth, to: 0, by: -1) {
            let x = rect.minX + CGFloat(index) * step
            path.addLine(to: CGPoint(x: x - step / 2, y: rect.maxY))
            path.addLine(to: CGPoint(x: x - step, y: rect.maxY - tooth))
        }
        path.closeSubpath()
        return path
    }
}

/// What a scan found, in words. Every layout says the same.
struct ReceiptDraftWords {
    enum Context {
        case expense
        case split
    }

    let draft: ReceiptDraft
    let context: Context

    static var verified: String {
        L10n.isZh ? "小计、税和小费与收据上的总额一致。" : "Subtotal, tax, and tip add up to the total printed on the receipt."
    }

    static var rescan: String {
        L10n.isZh ? "试试重新扫描：把整张收据平放，光线充足，四边都拍进去。重新扫描通常就能读对。"
                  : "Try scanning again: lay the whole receipt flat in good light with all four edges in view. A fresh scan usually fixes this."
    }

    /// Three plain states: checked and consistent, something to look at, or
    /// filled in without a way to check it.
    var title: String {
        if !warnings.isEmpty {
            return L10n.isZh
                ? "保存前请核对 \(warnings.count) 处"
                : (warnings.count == 1 ? "Check 1 thing before saving" : "Check \(warnings.count) things before saving")
        }
        if draft.isVerified { return L10n.isZh ? "金额已核对" : "Amounts check out" }
        return L10n.isZh ? "已从收据填写" : "Filled from receipt"
    }

    var symbol: String {
        if !warnings.isEmpty { return "exclamationmark.triangle.fill" }
        if draft.isVerified { return "checkmark.seal.fill" }
        return draft.source == .appleIntelligence ? "sparkles" : "doc.text.viewfinder"
    }

    func color(_ themeColor: Color) -> Color {
        if !warnings.isEmpty { return .orange }
        if draft.isVerified { return .green }
        return themeColor
    }

    /// The total alone: a line around it in the photo says whether it agrees.
    func totalColor(_ themeColor: Color) -> Color {
        let isDoubtful = draft.issues.contains { issue in
            switch issue {
            case .totalNotFound, .totalMismatch, .totalNotPrinted, .amountDiffers: true
            case .itemsAdjusted, .differentCurrency, .textTruncated: false
            }
        }
        return isDoubtful ? .orange : draft.isTotalVerified ? .green : themeColor
    }

    /// A check failed on what was read, not just an older receipt date,
    /// another currency, or an amount typed by hand, which a new photo can't
    /// change.
    var hasScanIssues: Bool {
        draft.issues.contains { issue in
            switch issue {
            case .amountDiffers, .differentCurrency: false
            default: message(for: issue) != nil
            }
        }
    }

    var disclaimer: String {
        // When a check failed, the rescan tip above already says this.
        let retry = hasScanIssues ? "" : (L10n.isZh ? "如有不对，请重新扫描整张收据。" : " If something looks off, scan the whole receipt again.")
        return draft.source == .appleIntelligence
            ? (L10n.isZh ? "由 Apple 智能在本机读取。AI 可能出错，请核对重要信息。"
                         : "Read on this device by Apple Intelligence. AI can make mistakes, so check important details.") + retry
            : (L10n.isZh ? "在本机读取。保存前请核对金额。" : "Read on this device. Check the amount before saving.") + retry
    }

    var summary: String {
        var parts: [String] = []
        if let merchant = draft.merchant { parts.append(merchant) }
        if !draft.items.isEmpty {
            parts.append(L10n.isZh ? "\(draft.items.count) 项" : "\(draft.items.count) \(draft.items.count == 1 ? "item" : "items")")
        }
        if let date = draft.date { parts.append(date.formatted(.dateTime.month().day())) }
        return parts.joined(separator: " · ")
    }

    /// Values that need checking before saving.
    var warnings: [String] {
        var messages: [String] = []
        // An older receipt saves into its own month, out of view on Home.
        if let date = draft.date, !Calendar.current.isDate(date, equalTo: Date(), toGranularity: .month) {
            let shown = date.formatted(.dateTime.year().month(.wide).day())
            messages.append(L10n.isZh
                ? "收据日期为 \(shown)，将记在那个月份。如需记在今天，请修改日期。"
                : "Dated \(shown), so it will be saved in that month. Change the date to record it today.")
        }
        return messages + draft.issues.compactMap(message(for:))
    }

    /// What the scan did on the person's behalf; nothing here is a problem.
    var notes: [String] {
        var messages: [String] = []
        if context == .split, let discount = draft.discountSpreadAcrossItems {
            let amount = discount.amount.formatted(.currency(code: L10n.currencyCode))
            messages.append(L10n.isZh
                ? "\(amount) 的折扣已按价格比例分摊到各项目。"
                : "A \(amount) discount is spread across items by price.")
        }
        if context == .split, draft.expectsNoTip, TipPreset.isCustomary {
            messages.append(L10n.isZh ? "这类消费通常不付小费，小费已设为“不加”。" : "Tip set to None: tips aren’t usual for this kind of purchase.")
        }
        if draft.source == .textRecognition {
            // Reading items can also run out of time with Apple Intelligence on.
            messages.append(context == .split
                ? (ReceiptIntelligenceStatus.current == .ready
                    ? (L10n.isZh ? "只读取到总额。" : "Only the total was read.")
                    : (L10n.isZh ? "只读取到总额。开启 Apple 智能后可识别明细。" : "Only the total was read. Turn on Apple Intelligence to read items."))
                : (L10n.isZh ? "只读取到总额，请选择分类。" : "Only the total was read. Choose a category."))
        }
        return messages
    }

    /// Each warning says what to check first, then why.
    private func message(for issue: ReceiptDraft.Issue) -> String? {
        func currency(_ money: Money) -> String { money.amount.formatted(.currency(code: L10n.currencyCode)) }
        switch issue {
        case .totalNotFound:
            return L10n.isZh ? "请输入总额：收据上没有找到。" : "Enter the total. It couldn’t be found on the receipt."
        case .totalNotPrinted(let total):
            return L10n.isZh
                ? "请核对总额：读到的 \(currency(total)) 在收据上没有出现，可能读错了。"
                : "Check the total. \(currency(total)) doesn’t appear anywhere on the receipt, so it may be misread."
        case .totalMismatch(let calculated, let printed):
            // Show the sum itself, so it's clear which number looks wrong.
            var parts: [String] = []
            if let subtotal = draft.subtotal {
                parts.append((L10n.isZh ? "小计 " : "subtotal ") + currency(subtotal))
            }
            if draft.isDiscountAfterSubtotal, let discount = draft.discount {
                parts.append((L10n.isZh ? "− 折扣 " : "− discount ") + currency(discount))
            }
            if let tax = draft.tax { parts.append((L10n.isZh ? "+ 税 " : "+ tax ") + currency(tax)) }
            if let tip = draft.tip { parts.append((L10n.isZh ? "+ 小费 " : "+ tip ") + currency(tip)) }
            let sum = parts.joined(separator: " ")
            return L10n.isZh
                ? "请核对总额：\(sum) = \(currency(calculated))，但总额读到的是 \(currency(printed))。"
                : "Check the total. The receipt’s parts add up to \(currency(calculated)) (\(sum)), but the total reads \(currency(printed))."
        case .amountDiffers(let receipt, let form):
            return L10n.isZh
                ? "请核对金额：收据上是 \(currency(receipt))，这里填的是 \(currency(form))。"
                : "Check the amount. The receipt comes to \(currency(receipt)), but the form has \(currency(form))."
        case .itemsAdjusted(let adjustment):
            guard context == .split else { return nil }
            if adjustment > .zero {
                return L10n.isZh
                    ? "可能漏读了项目：小计中有 \(currency(adjustment)) 没对应到项目，已列为“\(ReceiptDraft.otherItemsName)”。"
                    : "Some items may be missing. \(currency(adjustment)) of the subtotal didn’t match an item, so it’s listed as \(ReceiptDraft.otherItemsName)."
            }
            let excess = Money(minorUnits: -adjustment.minorUnits)
            let subtotal = draft.itemsTotal + adjustment
            return L10n.isZh
                ? "请核对项目：项目合计 \(currency(draft.itemsTotal))，比小计 \(currency(subtotal)) 多 \(currency(excess))，价格已按比例调低。"
                : "Check the items. They add up to \(currency(draft.itemsTotal)), \(currency(excess)) more than the \(currency(subtotal)) subtotal, so prices were lowered to match."
        case .differentCurrency(let code):
            return L10n.isZh
                ? "这张收据可能使用 \(code)。金额按原数字记录，不做换算。"
                : "This receipt looks like it’s in \(code). Amounts are recorded as printed, not converted."
        case .textTruncated:
            return L10n.isZh ? "收据很长，末尾的项目可能没有读到。" : "This receipt is long, so items near the end may be missing."
        }
    }
}

/// Shows what a scan filled in and anything that needs a second look.
struct ReceiptDraftBanner: View {
    let draft: ReceiptDraft
    let context: ReceiptDraftWords.Context
    let themeColor: Color
    /// Larger and without a card, under the photo it belongs to.
    var isOnPage = false
    let onDismiss: () -> Void

    var body: some View {
        let words = ReceiptDraftWords(draft: draft, context: context)
        let warnings = words.warnings
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: words.symbol)
                .font(isOnPage ? .largeTitle : .title3)
                .foregroundStyle(words.color(themeColor))
                .frame(width: isOnPage ? 40 : 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(words.title)
                        .font(isOnPage ? .title3.bold() : .subheadline.weight(.semibold))
                    if !words.summary.isEmpty {
                        Text(words.summary)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if warnings.isEmpty && draft.isVerified {
                    Text(ReceiptDraftWords.verified)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(warnings, id: \.self) { message in
                    Label(message, systemImage: "exclamationmark.circle.fill")
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if words.hasScanIssues {
                    Label(ReceiptDraftWords.rescan, systemImage: "arrow.clockwise")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(words.notes, id: \.self) { message in
                    Label(message, systemImage: "info.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(words.disclaimer)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                    .accessibilityIdentifier("receipt-ai-disclaimer")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.tertiary)
                    .padding(isOnPage ? 10 : 0)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(isOnPage ? -10 : 0)
            .accessibilityLabel(L10n.isZh ? "关闭提示" : "Dismiss")
        }
        .padding(isOnPage ? 0 : 16)
        .background(Color(uiColor: .secondarySystemGroupedBackground).opacity(isOnPage ? 0 : 1), in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            if !warnings.isEmpty && !isOnPage {
                RoundedRectangle(cornerRadius: 16).strokeBorder(Color.orange.opacity(0.35), lineWidth: 1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("receipt-draft-banner")
    }
}

nonisolated extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

#if DEBUG
extension ReceiptDraft {
    static let uiTestLaunchArgument = "-ui-test-receipt"
    static let uiTestSlowArgument = "-ui-test-receipt-slow"
    /// Followed by comma-separated image paths, read one per scan.
    static let uiTestFilesArgument = "-ui-test-receipt-files"
    @MainActor private static var uiTestFilesRead = 0

    @MainActor static func nextUITestReceiptFile() -> ReceiptPage? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: uiTestFilesArgument), index + 1 < arguments.count else { return nil }
        let paths = arguments[index + 1].split(separator: ",").map(String.init)
        guard uiTestFilesRead < paths.count,
              let image = UIImage(contentsOfFile: paths[uiTestFilesRead])?.cgImage else { return nil }
        uiTestFilesRead += 1
        return ReceiptPage(image: image, orientation: .up)
    }

    /// A fictional restaurant receipt for UI tests and screenshots.
    static var uiTestSample: ReceiptDraft {
        ReceiptDraft(
            merchant: "Harbor Noodle House",
            // Yesterday, but never last month: the app asks about that.
            date: Calendar.current.date(byAdding: .day, value: Calendar.current.component(.day, from: Date()) == 1 ? 0 : -1, to: Date()),
            items: [
                LineItem(name: "Spicy Beef Noodles", quantity: 1, price: Money(minorUnits: 1650)),
                LineItem(name: "Dumplings", quantity: 2, price: Money(minorUnits: 1800)),
                LineItem(name: "Jasmine Tea", quantity: 1, price: Money(minorUnits: 450))
            ],
            subtotal: Money(minorUnits: 3900),
            tax: Money(minorUnits: 351),
            total: Money(minorUnits: 4251),
            category: "Food",
            isTippedService: true,
            source: .appleIntelligence
        )
    }
}
#endif
