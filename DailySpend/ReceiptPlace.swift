import CoreGraphics
import ImageIO

/// Where a printed row is in a photo, so the photo can point to it.
nonisolated struct ReceiptPlace: Equatable, Sendable {
    /// Which of the photos.
    var page: Int
    /// In the pixels of the upright photo, from its top left corner, before it
    /// is turned.
    var frame: CGRect
    /// How far the row leans around its middle, clockwise, in radians.
    var angle: CGFloat
}

extension ReceiptPage {
    /// The size once the photo is turned upright.
    nonisolated var uprightSize: CGSize {
        let isSideways = [.left, .right, .leftMirrored, .rightMirrored].contains(orientation)
        return isSideways ? CGSize(width: image.height, height: image.width) : CGSize(width: image.width, height: image.height)
    }
}

extension ReceiptPlace {
    /// The row that prints the total: one that names it, or the only one with
    /// that amount. Nil when neither can be told, because pointing to the wrong
    /// row would be worse than pointing to none.
    nonisolated static func total(_ total: Money?, in pages: [ReceiptReader.RecognizedPage]) -> ReceiptPlace? {
        guard let total, total > .zero else { return nil }
        // A long receipt has its total on the last photo.
        for (index, page) in pages.enumerated().reversed() {
            let rows = ReceiptTextLayout.fragmentRows(from: page.lines)
            guard let row = totalRow(total, in: rows) else { continue }
            return ReceiptPlace(page: index, row: row, size: page.page.uprightSize, angle: page.angle)
        }
        return nil
    }

    private nonisolated static func totalRow(_ total: Money, in rows: [[ReceiptAmountParser.Line]]) -> [ReceiptAmountParser.Line]? {
        let texts = rows.map { ReceiptTextLayout.joined($0).text }
        let table = ReceiptDraft.tipTableRows(in: texts)
        let candidates = rows.indices.filter { !table.contains($0) && ReceiptDraft.lastAmount(in: texts[$0]) == total }
        if let named = candidates.first(where: { ReceiptCash.namesAmountDue(texts[$0], orReceived: true) }) { return rows[named] }
        // Some printers put the name on a row of its own, above the amount.
        if let below = candidates.first(where: { index in
            index > 0 && !texts[index].contains(where: \.isLetter) && ReceiptDraft.lastAmount(in: texts[index - 1]) == nil
                && ReceiptCash.namesAmountDue(texts[index - 1], orReceived: true)
        }) { return rows[below] }
        return candidates.count == 1 ? rows[candidates[0]] : nil
    }

    /// `row` was straightened by `angle`; this turns its place back.
    private nonisolated init(page: Int, row: [ReceiptAmountParser.Line], size: CGSize, angle: CGFloat) {
        // The bounds of leaning text are taller than the text.
        let boxes = row.map { line in
            let box = line.boundingBox
            let width = box.width * size.width, height = box.height * size.height
            let text = max(height / 2, height - width * abs(sin(angle)))
            return CGRect(x: box.minX * size.width, y: (1 - box.midY) * size.height - text / 2, width: width, height: text)
        }
        let straight = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }
        // Around the middle of the photo, in coordinates that go down.
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        let x = straight.midX - middle.x, y = straight.midY - middle.y
        let turned = CGPoint(x: middle.x + x * cos(angle) + y * sin(angle), y: middle.y - x * sin(angle) + y * cos(angle))
        self.init(page: page,
                  frame: CGRect(x: turned.x - straight.width / 2, y: turned.y - straight.height / 2, width: straight.width, height: straight.height),
                  angle: -angle)
    }
}
