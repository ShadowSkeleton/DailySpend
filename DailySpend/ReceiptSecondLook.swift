import CoreGraphics
import CoreImage
import Foundation
import Vision

/// Looks again at small parts of the photo that was already taken, where text
/// recognition left something out. Everything stays in memory on the device.
///
/// Recognition often skips a digit standing alone in its column. Moved next to
/// the words of its own row, the same digit is read.
nonisolated struct ReceiptSecondLook {
    typealias Line = ReceiptAmountParser.Line

    private let image: CIImage
    private let context = CIContext(options: [.cacheIntermediates: false])

    /// Chinese is only read well when it is asked for first.
    private let languages: [String]

    /// `angle` is the tilt that `ReceiptSkew` straightened the lines by.
    init(page: ReceiptPage, lines: [Line], angle: CGFloat) {
        let isChinese = lines.contains { $0.text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }
        languages = isChinese ? ["zh-Hans", "zh-Hant", "en-US"] : ["en-US"]
        let upright = CIImage(cgImage: page.image).oriented(page.orientation)
        let center = CGPoint(x: upright.extent.midX, y: upright.extent.midY)
        image = angle == 0 ? upright : upright.transformed(
            by: CGAffineTransform(translationX: center.x, y: center.y).rotated(by: -angle).translatedBy(x: -center.x, y: -center.y))
        size = upright.extent.size
    }

    private let size: CGSize

    /// The rows of a page for the model: lost amounts and quantities are filled
    /// in, and add-ons are marked. With `rereadingAmounts`, every amount is
    /// read again up close, for a receipt that doesn't add up.
    static func rows(for recognized: [Line], page: ReceiptPage, angle: CGFloat, rereadingAmounts: Bool = false) -> [String] {
        var lines = recognized
        // Many receipts need no second look, so the photo is prepared late.
        var prepared: ReceiptSecondLook?
        func look() -> ReceiptSecondLook {
            if let prepared { return prepared }
            let new = ReceiptSecondLook(page: page, lines: lines, angle: angle)
            prepared = new
            return new
        }

        let isWithoutCents = ReceiptTextLayout.isWithoutCents(lines)
        for missing in ReceiptItemTable.missingPrices(in: lines) {
            // "12 00" only lost its point.
            let spaced = missing.unreadable.flatMap { $0.text.wholeMatch(of: /[$€£¥]?\s?(\d{1,4})[\s_]{1,3}(\d{2})/) }
                .flatMap { ReceiptDraft.lastAmount(in: "\($0.1).\($0.2)") }
            var read: Money?
            if case .found(let area) = look().print(in: missing.area, like: missing.name) { read = look().amount(in: area, name: missing.name, isWithoutCents: isWithoutCents) }
            guard let amount = read ?? spaced else { continue }
            lines.removeAll { $0 == missing.unreadable }
            lines.append(Line(text: Self.printed(amount), boundingBox: missing.area))
        }
        if rereadingAmounts { lines = look().rereadingAmounts(in: lines) }

        var table = ReceiptItemTable(lines: lines)
        for missing in table.missingQuantities {
            switch look().print(in: missing.area, like: missing.name) {
            case .blank:
                if missing.mayBeAddOn { table.setAddOn(missing) }
            case .found(let area):
                // Dots that lead to the price, or a longer note.
                guard area.width <= missing.widest else { continue }
                if let quantity = look().quantity(in: area, name: missing.name, price: missing.price) {
                    table.setQuantity(quantity, for: missing)
                }
            case .unclear:
                break
            }
        }
        return table.rows
    }

    /// Replaces each amount that reads differently, twice, up close.
    private func rereadingAmounts(in lines: [Line]) -> [Line] {
        let amounts = lines.filter { ReceiptDraft.lastAmount(in: $0.text) != nil && !$0.text.contains(where: \.isLetter) }
        let heights = amounts.map(\.boundingBox.height).sorted(), edges = amounts.map(\.boundingBox.maxX).sorted()
        return lines.map { line in
            guard amounts.contains(line), let read = ReceiptDraft.lastAmount(in: line.text),
                  let row = lines.filter({ $0 != line && $0.text.contains(where: \.isLetter)
                      && abs($0.boundingBox.midY - line.boundingBox.midY) < line.boundingBox.height * 0.5 && $0.boundingBox.maxX < line.boundingBox.minX })
                      .max(by: { $0.boundingBox.maxX < $1.boundingBox.maxX }) else { return line }
            var area = line.boundingBox
            // A box much smaller than the others holds only part of a number.
            if area.height < heights[heights.count / 2] * 0.7 {
                let height = heights[heights.count / 2], right = max(edges[edges.count / 2], area.maxX) + height * 0.2
                let whole = CGRect(x: row.boundingBox.maxX + height * 0.5, y: area.midY - height / 2,
                                   width: right - row.boundingBox.maxX - height * 0.5, height: height)
                let start = max(whole.minX, right - height * 6)
                if case .found(let found) = print(in: CGRect(x: start, y: whole.minY, width: right - start, height: height), like: row.boundingBox) { area = found }
            }
            guard let amount = amount(in: area, name: row.boundingBox), amount.magnitude != read.magnitude else { return line }
            return Line(text: Self.printed(amount), boundingBox: area)
        }
    }

    /// The number printed in `area`, when two reads of it agree.
    func quantity(in area: CGRect, name: CGRect, price: CGRect) -> Int? {
        // The gap keeps "1" and "16.00" from becoming "116.00".
        agreed([(name, 2, 0), (price, 2, 0.5), (name, 3, 0), (price, 3, 0.5)].lazy.map { (words: CGRect, scale: CGFloat, gap: CGFloat) in
            guard let digit = crop(area, row: words), let text = crop(words, row: words),
                  let line = recognize(beside(digit, text, gap: gap * digit.extent.height), scale: scale),
                  let match = line.prefixMatch(of: /\s*(?:[xX×]\s?)?(\d{1,2})(?![\d.,])/) else { return nil }
            return Int(match.1).flatMap { $0 > 0 ? $0 : nil }
        })
    }

    /// The amount printed in `area`, when two reads of it agree.
    func amount(in area: CGRect, name: CGRect, isWithoutCents: Bool = false) -> Money? {
        agreed([(nil, 3), (name, 2), (name, 3), (nil, 2), (nil, 4)].lazy.map { (words: CGRect?, scale: CGFloat) in
            guard let price = crop(area, row: words ?? area) else { return nil }
            var image = price
            if let words {
                guard let text = crop(words, row: words) else { return nil }
                // A gap, so "Visa 4021" doesn't run into the amount.
                image = beside(text, price, gap: price.extent.height * 0.5)
            }
            // Up close, "15.00" can come back as "15. 00".
            guard let text = recognize(image, scale: scale)?.replacing(/(\d[.,])\s(\d)/, with: { "\($0.1)\($0.2)" }) else { return nil }
            if let amount = ReceiptDraft.lastAmount(in: text) { return amount }
            // "¥9" by itself, but not the guests in "人数：4".
            guard isWithoutCents, words == nil, let match = text.wholeMatch(of: /\s*[¥￥$€£·]?\s?(\d{1,5})\s*[元圆円]?\s*/) else { return nil }
            return Int64(match.1).map { Money(minorUnits: $0 * 100) }
        })
    }

    /// The first answer given twice, unless another one was given too. Three
    /// reads without any answer are enough.
    private func agreed<Answer: Hashable>(_ reads: some Sequence<Answer?>) -> Answer? {
        var found: [Answer: Int] = [:], tries = 0
        for read in reads {
            tries += 1
            if let read {
                found[read, default: 0] += 1
                if found[read] == 2 { return found.count == 1 ? read : nil }
            } else if tries > 2, found.isEmpty {
                return nil
            }
        }
        return nil
    }

    private static func printed(_ amount: Money) -> String {
        let cents = amount.magnitude.minorUnits
        return (amount < .zero ? "-" : "") + "\(cents / 100)." + (cents % 100 < 10 ? "0" : "") + "\(cents % 100)"
    }

    /// Two crops side by side on paper of the same color.
    private func beside(_ left: CIImage, _ right: CIImage, gap: CGFloat = 0) -> CIImage {
        let paper = left.clampedToExtent().cropped(to: CGRect(x: 0, y: 0, width: left.extent.width + gap + right.extent.width, height: left.extent.height))
        return right.transformed(by: CGAffineTransform(translationX: left.extent.width + gap, y: 0)).composited(over: paper)
    }

    private func recognize(_ small: CIImage, scale: CGFloat) -> String? {
        let image = small.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard !Task.isCancelled, let rendered = context.createCGImage(image, from: image.extent.integral) else { return nil }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.recognitionLanguages = languages
        try? VNImageRequestHandler(cgImage: rendered).perform([request])
        let found = (request.results ?? []).sorted { $0.boundingBox.minX < $1.boundingBox.minX }
        return found.isEmpty ? nil : found.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ")
    }

    enum Print: Equatable {
        case blank
        /// Something is printed, in this narrower area.
        case found(CGRect)
        /// The photo is too faint or uneven to tell.
        case unclear
    }

    /// Whether anything is printed in `area`, judged by how dark the words of
    /// the same row are.
    func print(in area: CGRect, like words: CGRect) -> Print {
        guard let sample = pixels(of: words), let place = pixels(of: area) else { return .unclear }
        let shades = sample.values.sorted()
        let paper = Int(shades[shades.count * 9 / 10]), ink = Int(shades[shades.count / 50])
        guard paper > ink + 25 else { return .unclear }
        let isDark = place.values.map { Int($0) < (paper + ink) / 2 }
        // A thin "1" is little ink, however wide the area around it is.
        let height = isDark.count / place.width
        guard isDark.lazy.filter({ $0 }).count > min(isDark.count / 100, height * height / 60) else { return .blank }
        let columns = (0..<place.width).filter { x in
            stride(from: x, to: isDark.count, by: place.width).lazy.filter { isDark[$0] }.count > 1
        }
        guard let first = columns.first, let last = columns.last else { return .blank }
        let step = area.width / CGFloat(place.width), margin = area.height * size.height / size.width * 0.3
        return .found(CGRect(x: area.minX + CGFloat(first) * step - margin, y: area.minY,
                             width: CGFloat(last - first + 1) * step + margin * 2, height: area.height))
    }

    /// The brightness of every pixel in an area, row by row.
    private func pixels(of area: CGRect) -> (values: [UInt8], width: Int)? {
        guard let image = crop(area, row: area, margin: 0) else { return nil }
        let width = Int(image.extent.width), height = Int(image.extent.height)
        var values = [UInt8](repeating: 0, count: width * height)
        context.render(image, toBitmap: &values, rowBytes: width, bounds: image.extent,
                       format: .L8, colorSpace: CGColorSpace(name: CGColorSpace.linearGray))
        return (values, width)
    }

    /// Part of the page at the origin, a little taller than its `row`.
    private func crop(_ area: CGRect, row: CGRect, margin: CGFloat = 0.15) -> CIImage? {
        let rect = CGRect(x: area.minX * size.width, y: (row.minY - row.height * margin) * size.height,
                          width: area.width * size.width, height: row.height * (1 + margin * 2) * size.height)
            .integral.intersection(CGRect(origin: .zero, size: size))
        guard rect.width >= 4, rect.height >= 4 else { return nil }
        return image.cropped(to: rect).transformed(by: CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
    }
}
