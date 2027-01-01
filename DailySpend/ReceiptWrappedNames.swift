import CoreGraphics
import Foundation

/// Puts a dish back on one row when its name is printed over several lines:
///
///     Signature Pickled Ca   1/Mild      58.00
///     bbage Fish
///     招牌酸菜鱼
///
/// Many Chinese restaurants print receipts this way, with "1/Serving" or
/// "2/份" between the name and the price. Row by row, every line of a name
/// looks like a dish of its own, and takes the price of the next one. The
/// quantities say where each dish begins.
///
/// Receipts without that column stay exactly as they were recognized.
nonisolated enum ReceiptWrappedNames {
    typealias Line = ReceiptAmountParser.Line

    /// A quantity and its price, and later the name that goes with them.
    private struct Dish {
        var quantity: Line?
        var count: Int?
        var price: Line?
        var midY: CGFloat { (quantity ?? price)?.boundingBox.midY ?? 0 }
    }

    static func joined(_ recognized: [Line]) -> [Line] {
        let lines = recognized.flatMap(separated)
        let quantities = lines.filter { count($0.text) != nil }.sorted { $0.boundingBox.midY > $1.boundingBox.midY }
        guard quantities.count > 1, let first = quantities.first, let last = quantities.last else { return recognized }
        let heights = quantities.map(\.boundingBox.height).sorted(), height = heights[heights.count / 2]
        let nameEdge = quantities.map(\.boundingBox.minX).min() ?? 0, priceEdge = quantities.map(\.boundingBox.minX).max() ?? 1

        // Vision's coordinates start at the bottom: the summary is lower. Each
        // column is looked at by itself, as a bent page moves them apart.
        let bottom = lines.filter { $0.boundingBox.midX < nameEdge && $0.boundingBox.midY < first.boundingBox.midY && ReceiptDraft.isSummaryLabel($0.text) }
            .map(\.boundingBox.midY).max() ?? last.boundingBox.midY - height * 5
        let prices = lines.filter { line in
            line.boundingBox.minX > priceEdge && ReceiptDraft.lastAmount(in: line.text) != nil && !line.text.contains(where: \.isLetter)
                && line.boundingBox.midY < first.boundingBox.midY + height * 2 && line.boundingBox.midY > last.boundingBox.midY - height * 4
        }.sorted { $0.boundingBox.midY > $1.boundingBox.midY }

        var dishes = quantities.map { Dish(quantity: $0, count: count($0.text)) }
        for (dish, price) in pairs(dishes.map(\.midY), prices.map(\.boundingBox.midY), within: height * 0.9) { dishes[dish].price = prices[price] }
        // A quantity that wasn't recognized leaves a price on its own, between
        // the others or right above the summary.
        let taken = dishes.compactMap(\.price), sum = taken.reduce(Money.zero) { $0 + (ReceiptDraft.lastAmount(in: $1.text) ?? .zero) }
        guard let lowest = taken.map(\.boundingBox.midY).min() else { return recognized }
        dishes += prices.filter { price in
            !taken.contains(price) && (price.boundingBox.midY > lowest || price.boundingBox.midY > bottom + height * 0.5)
                && ReceiptDraft.lastAmount(in: price.text) ?? .zero < sum
        }.map { Dish(price: $0) }
        dishes.sort { $0.midY > $1.midY }

        let names = nameLines(lines.filter { line in
            line.boundingBox.midX < nameEdge && line.boundingBox.midY > bottom + height * 0.4
                && line.boundingBox.midY < first.boundingBox.midY + height * 2.5 && ReceiptDraft.lastAmount(in: line.text) == nil && count(line.text) == nil
                && !isHeading(line.text)
        })
        guard let heads = firstLines(of: dishes.map(\.midY), in: names.map(\.line), height: height) else { return recognized }

        // Where the printer breaks a name. Two lines read as one are longer.
        let lengths = names.map(\.line.text).filter { !isChinese($0) }.map(\.count).sorted()
        let widest = lengths[safe: lengths.count * 9 / 10] ?? 0
        var used = names[heads[0]...].flatMap(\.fragments) + lines.filter { $0.boundingBox.midX < nameEdge && isHeading($0.text) }
        var result: [Line] = []
        // Every dish here has its own quantity, so none is an add-on, even when
        // the first word of a name was lost.
        let left = heads.map { names[$0].line.boundingBox.minX }.min() ?? 0
        for (index, head) in heads.enumerated() {
            let dish = dishes[index], end = index + 1 < heads.count ? heads[index + 1] : names.count
            var name = names[head].line.text, previous = name
            for other in names[(head + 1)..<end].map(\.line) {
                // The same dish in the other language.
                guard isChinese(other.text) == isChinese(name) else { continue }
                if let more = continuation(of: previous, with: other.text, widest: widest) {
                    name += more
                    previous = other.text
                } else {
                    // Too short to have been wrapped, so this is a note.
                    result.append(Line(text: ReceiptItemTable.addOnMark + other.text, boundingBox: other.boundingBox))
                }
            }
            if name.contains("("), !name.contains(")") { name += ")" }
            name = withLetters(name)
            // The price stays where it is printed: it may be read again.
            let midY = (dish.price ?? dish.quantity)?.boundingBox.midY ?? 0
            func beside(_ box: CGRect) -> CGRect { CGRect(x: box.minX, y: midY - box.height / 2, width: box.width, height: box.height) }
            let box = beside(names[head].line.boundingBox)
            result.append(Line(text: String(name.trimmingPrefix(/[^\p{L}\p{N}(（]+/)), boundingBox: CGRect(x: left, y: box.minY, width: box.maxX - left, height: box.height)))
            if let quantity = dish.quantity, let count = dish.count { result.append(Line(text: String(count), boundingBox: beside(quantity.boundingBox))) }
            if let price = dish.price { result.append(price) }
            used += [dish.quantity, dish.price].compactMap { $0 }
        }
        return lines.filter { !used.contains($0) } + result
    }

    // MARK: - Reading the columns

    /// "1/Serving", "7/Serving", "1/Mild", or "2/份". An "l" is a misread 1.
    private static func count(_ text: String) -> Int? {
        guard let match = text.wholeMatch(of: /\s*([1-9]\d?|[lI|])\s?[\/／]\s?\p{L}[\p{L} .]{0,14}/) else { return nil }
        return Int(match.1) ?? 1
    }

    /// Recognition sometimes reads two columns as one.
    private static func separated(_ line: Line) -> [Line] {
        func parts(_ first: Substring, _ second: Substring) -> [Line] {
            let box = line.boundingBox, all = CGFloat(line.text.count)
            let left = box.width * CGFloat(first.count) / all, right = box.width * CGFloat(second.count) / all
            return [Line(text: String(first), boundingBox: CGRect(x: box.minX, y: box.minY, width: left, height: box.height)),
                    Line(text: String(second), boundingBox: CGRect(x: box.maxX - right, y: box.minY, width: right, height: box.height))]
        }
        if let match = line.text.wholeMatch(of: /(.*\p{L}.*?)\s+((?:[1-9]\d?|[lI|])\s?[\/／]\s?\p{L}+)/), count(String(match.2)) != nil { return parts(match.1, match.2) }
        if let match = line.text.wholeMatch(of: /((?:[1-9]\d?|[lI|])\s?[\/／]\s?\p{L}+)\s+([$¥€£]?\d+[.,]\d{2})/) { return parts(match.1, match.2) }
        return [line]
    }

    /// "Dishes", "Item", "菜品".
    private static func isHeading(_ text: String) -> Bool {
        text.contains(/^\s*(?:(?i:dish(?:es)?|items?|name|description|qty)|菜品|菜名|品名|名称|名稱|项目|項目)\s*$/)
    }

    /// The printed lines of the name column, top first. On a bent page the
    /// boxes of two lines overlap, but what is on one line is side by side.
    private static func nameLines(_ fragments: [Line]) -> [(line: Line, fragments: [Line])] {
        var rows: [[Line]] = []
        for fragment in fragments.sorted(by: { $0.boundingBox.midY > $1.boundingBox.midY }) {
            let box = fragment.boundingBox
            if let row = rows.lastIndex(where: { row in
                row.allSatisfy { other in
                    abs(other.boundingBox.midY - box.midY) < min(other.boundingBox.height, box.height) * 0.5
                        && min(other.boundingBox.maxX, box.maxX) - max(other.boundingBox.minX, box.minX) < min(other.boundingBox.width, box.width) * 0.3
                }
            }) {
                rows[row].append(fragment)
            } else {
                rows.append([fragment])
            }
        }
        return rows.compactMap { row in
            let row = row.sorted { $0.boundingBox.minX < $1.boundingBox.minX }
            let text = row.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }.joined(separator: " ")
            guard text.contains(where: \.isLetter) else { return nil }
            return (Line(text: text, boundingBox: ReceiptTextLayout.joined(row).boundingBox), row)
        }
    }

    /// The line each dish begins with. A page that is bent or tilted moves the
    /// names against the prices, by a line or more, but never suddenly: from
    /// one dish to the next that move is about the same. A dish also begins
    /// with more space above it, not in the middle of a word, and in the same
    /// language as the others. Nil when that leaves a doubt.
    ///
    /// On a bent page a long line leans, and the middle of its box is off to
    /// one side. So lines are also compared by where they begin: at the top of
    /// their boxes if they lean one way, at the bottom if they lean the other.
    private static func firstLines(of dishes: [CGFloat], in names: [Line], height: CGFloat) -> [Int]? {
        guard !dishes.isEmpty, names.count >= dishes.count else { return nil }
        let places = [names.map(\.boundingBox.midY), names.map { $0.boundingBox.maxY - height / 2 }, names.map { $0.boundingBox.minY + height / 2 }]
        func best(at places: [CGFloat], beginsInChinese: Bool) -> (lines: [Int], cost: CGFloat)? {
            let gaps = places.indices.dropFirst().map { places[$0 - 1] - places[$0] }
            let usual = max(gaps.sorted()[safe: gaps.count / 2] ?? height, height * 0.5)
            let unlikely = names.indices.map { index -> CGFloat in
                let text = names[index].text, space = index == 0 ? 0 : gaps[index - 1] / usual - 1
                return (text.first { $0.isLetter }?.isLowercase == true ? 1.5 : 0) + (isChinese(text) == beginsInChinese ? 0 : 1) - 2 * min(max(space, -0.5), 1)
            }
            func move(_ dish: Int, _ name: Int) -> CGFloat { (places[name] - dishes[dish]) / height }
            var costs = names.indices.map { abs(move(0, $0)) * 0.25 + unlikely[$0] }
            var origins: [[Int]] = []
            for dish in dishes.indices.dropFirst() {
                var next = [CGFloat](repeating: .infinity, count: names.count), origin = [Int](repeating: 0, count: names.count)
                for name in names.indices {
                    for before in 0..<name where costs[before] + abs(move(dish, name) - move(dish - 1, before)) + unlikely[name] < next[name] {
                        next[name] = costs[before] + abs(move(dish, name) - move(dish - 1, before)) + unlikely[name]
                        origin[name] = before
                    }
                }
                costs = next
                origins.append(origin)
            }
            guard let last = costs.indices.min(by: { costs[$0] < costs[$1] }), costs[last] < .infinity else { return nil }
            var lines = [last]
            for origin in origins.reversed() { lines.insert(origin[lines[0]], at: 0) }
            return (lines, costs[last])
        }
        guard let lines = places.flatMap({ places in [false, true].compactMap { best(at: places, beginsInChinese: $0) } }).min(by: { $0.cost < $1.cost })?.lines else { return nil }
        let isOdd = lines.filter { names[$0].text.first { $0.isLetter }?.isLowercase == true || isChinese(names[$0].text) != isChinese(names[lines[0]].text) }
        return isOdd.count * 6 > lines.count ? nil : lines
    }

    /// Matches quantities and prices from top to bottom, never crossing. They
    /// may be moved against each other, by the same everywhere.
    private static func pairs(_ left: [CGFloat], _ right: [CGFloat], within limit: CGFloat) -> [(Int, Int)] {
        (-8...8).map { step -> (pairs: [(Int, Int)], cost: CGFloat) in
            let shift = limit * CGFloat(step) * 0.2
            let (found, distance) = pairs(left, right, within: limit, shift: shift)
            return (found, distance + abs(shift) * 0.25 * CGFloat(left.count))
        }.min { $0.cost < $1.cost }?.pairs ?? []
    }

    /// The least distance overall, where leaving one of the left out costs the
    /// limit.
    private static func pairs(_ left: [CGFloat], _ right: [CGFloat], within limit: CGFloat, shift: CGFloat) -> (pairs: [(Int, Int)], distance: CGFloat) {
        var cost = [[CGFloat]](repeating: [CGFloat](repeating: 0, count: right.count + 1), count: left.count + 1)
        func distance(_ l: Int, _ r: Int) -> CGFloat { abs(right[r] - left[l] - shift) }
        for l in stride(from: left.count - 1, through: 0, by: -1) {
            cost[l][right.count] = cost[l + 1][right.count] + limit
            for r in stride(from: right.count - 1, through: 0, by: -1) {
                let both = distance(l, r) < limit ? distance(l, r) + cost[l + 1][r + 1] : .infinity
                cost[l][r] = min(both, cost[l][r + 1], cost[l + 1][r] + limit)
            }
        }
        var result: [(Int, Int)] = [], l = 0, r = 0
        while l < left.count, r < right.count {
            if distance(l, r) < limit, cost[l][r] == distance(l, r) + cost[l + 1][r + 1] {
                result.append((l, r))
                l += 1
                r += 1
            } else if cost[l][r] == cost[l][r + 1] {
                r += 1
            } else {
                l += 1
            }
        }
        return (result, cost[0][0])
    }

    // MARK: - Joining a name

    /// "0range" and "Specia]": digits and brackets that are letters in a word.
    private static func withLetters(_ name: String) -> String {
        name.replacing(/\b0(?=\p{Ll})/, with: "O").replacing(/(\p{Ll})[\]|](?=\p{L}|\s|$)/) { "\($0.1)l" }
    }

    private static func isChinese(_ text: String) -> Bool {
        text.unicodeScalars.filter { (0x4E00...0x9FFF).contains($0.value) }.count * 2 > text.filter(\.isLetter).count
    }

    /// Lowercase words that begin a line of a name. Anything else in lowercase
    /// is the rest of a word: "Ve" and "getables".
    private static let smallWords: Set<String> = ["with", "and", "in", "on", "of", "or", "for", "the", "to", "from", "by", "over", "w", "de", "la", "al"]

    /// What to add to a name for its next line, or nil when that line would
    /// have fit beside the one above it.
    private static func continuation(of line: String, with next: String, widest: Int) -> String? {
        if isChinese(next) { return next }
        let word = next.prefix { !$0.isWhitespace }
        // One letter may have been lost in recognition.
        guard line.count + 1 + word.count > widest - 1 else { return nil }
        let isCut = line.count >= widest - 2 && next.first?.isLowercase == true && !smallWords.contains(String(word.prefix(while: \.isLetter)))
        return isCut || line.hasSuffix("-") ? next : " " + next
    }
}

private nonisolated extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
