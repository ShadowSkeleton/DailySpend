import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

/// The picture Share Receipt makes, for the app beside DailySpend. It is drawn
/// only when that app asks for it.
struct DraggedReceipt: Transferable, Identifiable {
    enum Failure: Error { case notDrawn }

    /// Every card is a container of its own, with one receipt in it.
    static let id = "receipt"
    var id: String { Self.id }
    let data: ReceiptData
    let themeColor: Color
    let scale: CGFloat

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { receipt in try await receipt.png() }
            .suggestedFileName("DailySpend.png")
    }

    @MainActor func png() throws -> Data {
        guard let picture = ReceiptImageExporter.image(data: data, scale: scale, accent: themeColor)?.pngData() else { throw Failure.notDrawn }
        return picture
    }
}

extension View {
    /// On an open iPhone Duo, a card can be dragged into the app beside this one
    /// as a receipt. `receipt` is nil while the bill isn't ready to share, and
    /// then nothing lifts. `margin` is for what has no background of its own.
    @ViewBuilder
    func draggableReceipt(cornerRadius: CGFloat, margin: CGFloat = 0, themeColor: Color, _ receipt: @escaping () -> ReceiptData?) -> some View {
        // The switch can't change while the app runs, so neither branch ever
        // replaces the other.
        if DuoFeatures.twoPages {
            modifier(ReceiptDrag(cornerRadius: cornerRadius, margin: margin, themeColor: themeColor, receipt: receipt))
        } else {
            self
        }
    }
}

private struct ReceiptDrag: ViewModifier {
    let cornerRadius: CGFloat
    let margin: CGFloat
    let themeColor: Color
    let receipt: () -> ReceiptData?

    @Environment(\.deviceFold) private var fold
    @Environment(\.isDuo) private var isDuo
    @Environment(\.displayScale) private var displayScale

    func body(content: Content) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *), isDuo {
            content
                .contentShape(.dragPreview, RoundedRectangle(cornerRadius: cornerRadius).inset(by: -margin))
                .draggable(containerItemID: DraggedReceipt.id)
                .dragContainer(for: DraggedReceipt.self) { (_: [String]) -> [DraggedReceipt] in
                    guard fold != nil, let data = receipt() else { return [] }
                    return [DraggedReceipt(data: data, themeColor: themeColor, scale: displayScale)]
                }
        } else {
            content
        }
        #else
        content
        #endif
    }
}
