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

/// Where the dishes and the total are printed. It is known as soon as the text
/// is recognized, long before a model has read it, and only shows people what
/// is being read: nothing is filled in from it.
nonisolated struct ReceiptReadingPlaces: Equatable, Sendable {
    var items: [ReceiptPlace] = []
    var total: ReceiptPlace?

    var all: [ReceiptPlace] { items + [total].compactMap(\.self) }

    init(items: [ReceiptPlace] = [], total: ReceiptPlace? = nil) {
        self.items = items
        self.total = total
    }

    init(_ pages: [ReceiptReader.RecognizedPage]) {
        pages: for (index, page) in pages.enumerated() {
            for row in ReceiptTextLayout.fragmentRows(from: page.lines) {
                let text = ReceiptTextLayout.joined(row).text
                guard ReceiptDraft.lastAmount(in: text) != nil else { continue }
                // Dishes end where the sums begin.
                if ReceiptDraft.isSummaryLabel(text) { if items.isEmpty { continue } else { break pages } }
                guard text.contains(where: \.isLetter), !ReceiptItemTable.describesPrice(text) else { continue }
                items.append(ReceiptPlace(page: index, row: row, size: page.page.uprightSize, angle: page.angle))
            }
        }
        total = ReceiptReader.totalOnly(from: pages.map(\.lines)).flatMap { ReceiptPlace.total(Money($0), in: pages) }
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
    fileprivate nonisolated init(page: Int, row: [ReceiptAmountParser.Line], size: CGSize, angle: CGFloat) {
        // The bounds of leaning text are taller than the text.
        let boxes = row.map { line in
            let box = line.boundingBox
            let width = box.width * size.width, height = box.height * size.height
            let text = max(height / 2, height - width * abs(sin(angle)))
            return CGRect(x: box.minX * size.width, y: (1 - box.midY) * size.height - text / 2, width: width, height: text)
        }
        var straight = boxes.dropFirst().reduce(boxes[0]) { $0.union($1) }
        // Paper that is curled leans more in one row than in another.
        var lean: CGFloat = 0
        if let first = boxes.min(by: { $0.midX < $1.midX }), let last = boxes.max(by: { $0.midX < $1.midX }), last.midX - first.midX > size.width * 0.25 {
            let own = atan2(last.midY - first.midY, last.midX - first.midX)
            if abs(own) < .pi / 45 {
                lean = own
                let height = max(first.height, last.height)
                straight = CGRect(x: straight.minX, y: straight.midY - height / 2, width: straight.width, height: height)
            }
        }
        // Around the middle of the photo, in coordinates that go down.
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        let x = straight.midX - middle.x, y = straight.midY - middle.y
        let turned = CGPoint(x: middle.x + x * cos(angle) + y * sin(angle), y: middle.y - x * sin(angle) + y * cos(angle))
        self.init(page: page,
                  frame: CGRect(x: turned.x - straight.width / 2, y: turned.y - straight.height / 2, width: straight.width, height: straight.height),
                  angle: lean - angle)
    }
}
