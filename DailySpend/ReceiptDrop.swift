import CoreTransferable
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// A picture or PDF of a receipt that another app hands over. Its size is
/// checked before anything opens it, and it is only read, never kept.
nonisolated struct DroppedReceipt: Transferable {
    enum Refusal: Error, Equatable {
        case tooLarge, unreadable, several
    }

    /// More than any photo of a receipt needs.
    static let largestFile = 25_000_000
    /// A small file can still unfold into a huge picture. The largest photo an
    /// iPhone takes has 49 million.
    static let mostPixels = 64_000_000

    let page: Result<ReceiptPage, Refusal>

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .pdf) { DroppedReceipt(received: $0, isPDF: true) }
        FileRepresentation(importedContentType: .image) { DroppedReceipt(received: $0, isPDF: false) }
    }

    private init(received: ReceivedTransferredFile, isPDF: Bool) {
        self.init(file: received.file, isPDF: isPDF)
        // iOS made this copy for the app. It is gone before the reading begins.
        if !received.isOriginalFile { try? FileManager.default.removeItem(at: received.file) }
    }

    static let unreadable = DroppedReceipt(page: .failure(.unreadable))

    private init(page: Result<ReceiptPage, Refusal>) { self.page = page }

    init(file: URL, isPDF: Bool) {
        page = Result { () throws(Refusal) in
            guard file.isFileURL, let facts = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  facts.isRegularFile == true, let size = facts.fileSize else { throw .unreadable }
            guard size <= Self.largestFile else { throw .tooLarge }
            guard let data = try? Data(contentsOf: file) else { throw .unreadable }
            return isPDF ? try Self.firstPage(ofPDF: data) : try Self.picture(data)
        }
    }

    /// Opened like a photo picked from the library, once its size is known.
    static func picture(_ data: Data) throws(Refusal) -> ReceiptPage {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let facts = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = facts[kCGImagePropertyPixelWidth] as? Int, let height = facts[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { throw .unreadable }
        let (pixels, isHuge) = width.multipliedReportingOverflow(by: height)
        guard !isHuge, pixels <= mostPixels else { throw .tooLarge }
        guard let image = UIImage(data: data), let drawing = image.cgImage else { throw .unreadable }
        return ReceiptPage(image: drawing, orientation: CGImagePropertyOrientation(image.imageOrientation))
    }

    /// Only drawn: nothing in the PDF runs, and no link in it is followed.
    static func firstPage(ofPDF data: Data) throws(Refusal) -> ReceiptPage {
        guard let provider = CGDataProvider(data: data as CFData), let document = CGPDFDocument(provider),
              document.isUnlocked, let page = document.page(at: 1) else { throw .unreadable }
        let box = page.getBoxRect(.cropBox), isSideways = page.rotationAngle % 180 != 0
        let size = isSideways ? CGSize(width: box.height, height: box.width) : box.size
        guard size.width >= 1, size.height >= 1, size.width.isFinite, size.height.isFinite else { throw .unreadable }
        // Sharp enough for small print, whatever size the page claims to be.
        let scale = min(3, 6000 / max(size.width, size.height))
        let width = Int((size.width * scale).rounded()), height = Int((size.height * scale).rounded())
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw .unreadable }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        guard let image = context.makeImage() else { throw .unreadable }
        return ReceiptPage(image: image, orientation: .up)
    }
}

extension DroppedReceipt.Refusal {
    var message: String {
        switch self {
        case .tooLarge: L10n.isZh ? "这个文件太大，无法读取。" : "This file is too large to read."
        case .unreadable: L10n.isZh ? "无法打开这个文件。" : "This file couldn’t be opened."
        case .several: L10n.isZh ? "请一次放入一张收据。" : "Drop one receipt at a time."
        }
    }
}

// MARK: - Where a receipt can be dropped

extension EnvironmentValues {
    /// Behind App Lock nothing takes a drop.
    @Entry var isAppLocked = false
}

extension View {
    /// Takes a receipt from an app beside this one, on an open iPhone Duo. It
    /// is read like a picked photo, so nothing is saved without a look at it.
    /// It belongs inside a navigation stack: around one, iOS never asks it.
    @ViewBuilder
    func receiptDropTarget(_ controller: ReceiptScanController, themeColor: Color, isEnabled: Bool = true, isList: Bool = false) -> some View {
        // The switch can't change while the app runs, so neither branch ever
        // replaces the other.
        if DuoFeatures.twoPages {
            modifier(ReceiptDropTarget(controller: controller, themeColor: themeColor, isEnabled: isEnabled, isList: isList))
        } else {
            self
        }
    }
}

private struct ReceiptDropTarget: ViewModifier {
    let controller: ReceiptScanController
    let themeColor: Color
    let isEnabled: Bool
    let isList: Bool

    /// Also there when another app has the other half of the screen, and nil on
    /// every other device.
    @Environment(\.deviceFold) private var fold
    @Environment(\.isDuo) private var isDuo
    @Environment(\.isAppLocked) private var isAppLocked
    @State private var isOver = false

    private var takesDrops: Bool { isEnabled && fold != nil && !isAppLocked && controller.canRead }

    func body(content: Content) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            content
                .dropDestination(for: DroppedReceipt.self, isEnabled: takesDrops && !isList) { dropped, _ in take(dropped) }
                // Not a receipt DailySpend made itself.
                .dropConfiguration { DropConfiguration(operation: $0.localSession == nil ? .copy : .cancel) }
                .onDropSessionUpdated { session in
                    switch session.phase {
                    case .entering, .active: isOver = takesDrops && session.localSession == nil
                    default: isOver = false
                    }
                }
                .overlay { if isList, isDuo { ReceiptDropLayer(isEnabled: takesDrops, isOver: $isOver, onDrop: take) } }
                .overlay {
                    if isOver {
                        RoundedRectangle(cornerRadius: 24)
                            .strokeBorder(themeColor, lineWidth: 3)
                            .padding(4)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.15), value: isOver)
        } else {
            content
        }
        #else
        content
        #endif
    }

    private func take(_ dropped: [DroppedReceipt]) {
        isOver = false
        // Loading takes a moment, in which the app can be locked.
        if takesDrops { controller.read(dropped: dropped) }
    }
}

/// In front of a list. A list answers every drag itself, with no, and nothing
/// around it or in its rows is asked. Only for screens without text fields:
/// those take dragged text on their own.
private struct ReceiptDropLayer: UIViewRepresentable {
    let isEnabled: Bool
    @Binding var isOver: Bool
    let onDrop: ([DroppedReceipt]) -> Void

    func makeUIView(context: Context) -> ReceiptDropView {
        let view = ReceiptDropView()
        view.addInteraction(UIDropInteraction(delegate: view))
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: ReceiptDropView, context: Context) {
        view.isEnabled = isEnabled
        view.onOver = { isOver = $0 }
        view.onDrop = onDrop
    }
}

final class ReceiptDropView: UIView, UIDropInteractionDelegate {
    nonisolated deinit { }
    var isEnabled = false
    var onOver: ((Bool) -> Void)?
    var onDrop: (([DroppedReceipt]) -> Void)?

    /// Touches, scrolling, the pointer, and VoiceOver reach the list as if
    /// nothing were here. What is left are drags.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard isEnabled else { return nil }
        switch event?.type {
        case nil, .touches, .motion, .remoteControl, .presses, .scroll, .hover, .transform: return nil
        default: return super.hitTest(point, with: event)
        }
    }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        isEnabled && session.localDragSession == nil && session.hasItemsConforming(toTypeIdentifiers: [UTType.image.identifier, UTType.pdf.identifier])
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: any UIDropSession) { onOver?(true) }
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: any UIDropSession) { onOver?(false) }
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnd session: any UIDropSession) { onOver?(false) }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: isEnabled ? .copy : .cancel)
    }

    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        // Only what is asked for before this returns is handed over.
        let loads = session.items.map { item in
            let (load, result) = AsyncStream.makeStream(of: DroppedReceipt.self)
            _ = item.itemProvider.loadTransferable(type: DroppedReceipt.self) {
                result.yield((try? $0.get()) ?? .unreadable)
                result.finish()
            }
            return load
        }
        Task {
            var dropped: [DroppedReceipt] = []
            for load in loads { for await receipt in load { dropped.append(receipt) } }
            onDrop?(dropped)
        }
    }
}
