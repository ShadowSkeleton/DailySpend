import CoreGraphics
import Foundation

/// The part of a receipt that lists what was bought, read by where things are
/// printed. The text alone doesn't say that "Extra Noodles 2.50" belongs to
/// the soup above it, or that a lone "3" counts dishes; the columns do.
///
/// Only rows between the first priced row and the first summary row are
/// looked at. Whatever isn't clear from the print stays as it was recognized.
nonisolated struct ReceiptItemTable {
    typealias Line = ReceiptAmountParser.Line

    /// A place where a quantity should be printed but none was recognized.
    struct MissingQuantity: Equatable, Sendable {
        var row: Int
        /// In Vision's normalized coordinates, as are the words of the row
        /// that help to read a number.
        var area: CGRect
        var name: CGRect
        var price: CGRect
        /// Anything wider than this isn't a quantity.
        var widest: CGFloat
        /// The row could also be an add-on: it starts where dish names do,
        /// has a price, and nothing was recognized in the quantity column.
        var mayBeAddOn: Bool
    }

    /// Marks an add-on or note for the dish above it, for the model and for
    /// `ReceiptDraft.grounded(in:)`.
    static let addOnMark = "+ "

    /// Rows that begin with a dash, plus, or bullet: some receipts print the
    /// mark themselves.
    static func isMarkedAddOn(_ row: String) -> Bool {
        row.first { !$0.isWhitespace }.map { "-+•".contains($0) } ?? false
    }

    private(set) var missingQuantities: [MissingQuantity] = []
    private var fragments: [[Line]]
    private var addOns = Set<Int>()
    private var region = 0..<0
    /// The usual width of one printed character on this page.
    private var characterWidth: CGFloat = 0.02

    init(lines: [Line]) {
        fragments = ReceiptTextLayout.fragmentRows(from: lines)
        joinPriceRows()
        let texts = fragments.map { ReceiptTextLayout.joined($0).text }
        guard let first = texts.firstIndex(where: { Self.isPriced($0) && !ReceiptDraft.isSummaryLabel($0) && $0.contains(where: \.isLetter) }),
              let end = texts.indices.first(where: { $0 > first && Self.isPriced(texts[$0]) && ReceiptDraft.isSummaryLabel(texts[$0]) })
        else { return }
        region = first..<end
        let widths = fragments[region].joined()
            .filter { $0.text.count > 5 && $0.text.contains(where: \.isLetter) }
            .map { $0.boundingBox.width / Self.width($0.text) }
            .sorted()
        if !widths.isEmpty { characterWidth = widths[widths.count / 2] }
        readLeadingLetters()
        readQuantityColumn()
        markAddOns()
        missingQuantities.removeAll { addOns.contains($0.row) }
    }

    /// The rows as text, one line per printed row.
    var rows: [String] {
        fragments.indices.map { index in
            let text = ReceiptTextLayout.joined(fragments[index]).text
            return addOns.contains(index) && !Self.isMarkedAddOn(text) ? Self.addOnMark + text : text
        }
    }

    /// Fills in a quantity that a closer look at the photo found.
    mutating func setQuantity(_ quantity: Int, for missing: MissingQuantity) {
        insert(quantity, in: missing.area, row: missing.row)
    }

    /// Nothing is printed in the quantity column, so the row is an add-on.
    mutating func setAddOn(_ missing: MissingQuantity) {
        addOns.insert(missing.row)
    }

    // MARK: - Names above their prices

    /// Some shops print a name on one row and "2 x 39.90 | 79.80" or
    /// "3 | 18.90 | 56.70" on the next. Together they are one row like any
    /// other, and a lost quantity is the amount over the unit price.
    private mutating func joinPriceRows() {
        var joined: [[Line]] = []
        var isOpen = true
        for row in fragments {
            let text = ReceiptTextLayout.joined(row).text
            if ReceiptDraft.isSummaryLabel(text), Self.isPriced(text) { isOpen = false }
            guard isOpen, let above = joined.last, Self.isUnitPriceRow(text) else { joined.append(row); continue }
            let name = ReceiptTextLayout.joined(above).text
            guard name.contains(where: \.isLetter), ReceiptDraft.amounts(in: name).isEmpty, !ReceiptDraft.isSummaryLabel(name),
                  !Self.isMarkedAddOn(name), !Self.isTableHeading(name) else { joined.append(row); continue }
            var row = row
            let amounts = ReceiptDraft.amounts(in: text)
            if row.count == 2, amounts.count == 2, Self.isPriced(row[0].text), row[0].text.first?.isNumber == true, !row[0].text.contains(/[xX×@]/),
               let count = Self.quotient(amounts[1], by: amounts[0]) {
                row.insert(Line(text: String(count), boundingBox: row[0].boundingBox), at: 0)
            }
            joined[joined.count - 1] = above + row
        }
        fragments = joined
    }

    /// "2 x 39.90 | 79.80", "1 | 9.90 | 9.90", "6.90 | 20.70", or
    /// "1.90 lb @ 0.59/lb | 1.12": how an amount came about, and the amount.
    private static func isUnitPriceRow(_ text: String) -> Bool {
        if text.contains(/^\s*[$€£¥]?\d[\d.,]*\s*(?:[a-zA-Z]{1,3}\.?\s*)?[xX×@]\s*[$€£¥]?\d[^|]*\|\s*[$€£¥]?\d/) { return ReceiptDraft.lastAmount(in: text) != nil }
        return ReceiptDraft.amounts(in: text).count > 1 && !text.contains(where: \.isLetter)
            && text.contains(/^\s*(?:\d{1,3}\s*\|\s*)?[$€£¥]?\d[\d.,]*\s*\|/)
    }

    /// "数量 | 单价 | 金额" and "Qty | Price".
    private static func isTableHeading(_ text: String) -> Bool {
        text.contains(/单价|單價|金额|金額|数量|數量|价格|價格|(?i:\b(qty|price|amount)\b)/)
    }

    // MARK: - Quantity columns

    /// "l Gyoza" or "З | Karaage" where other rows begin with a number.
    private mutating func readLeadingLetters() {
        let starts = region.compactMap { leadingColumns($0)?.quantityX }
        guard starts.count > 1 else { return }
        for row in region {
            let first = fragments[row][0]
            guard starts.contains(where: { abs($0 - first.boundingBox.minX) < characterWidth * 0.7 }) else { continue }
            let word = first.text.prefix { $0 != " " }
            guard let number = Self.lookalikes[String(word)], word.count < first.text.count || fragments[row].count > 2 else { continue }
            fragments[row][0] = Line(text: String(number) + first.text.dropFirst(word.count), boundingBox: first.boundingBox)
        }
    }

    /// Looks between each name and its price. A column of lone numbers there
    /// counts dishes: letters in it are misread digits, and a gap is filled
    /// from the row's unit price and amount. What is still empty is left for
    /// the photo.
    private mutating func readQuantityColumn() {
        let priced = region.filter { Self.isPriced(ReceiptTextLayout.joined(fragments[$0]).text) && fragments[$0].count > 1 }
        var numbers: [CGRect] = []
        for row in priced {
            numbers += fragments[row].dropFirst().dropLast().filter { Self.quantity($0.text) != nil }.map(\.boundingBox)
        }
        let tolerance = characterWidth * 1.5
        let column = numbers.map { box in numbers.filter { abs($0.midX - box.midX) < tolerance } }.max { $0.count < $1.count } ?? []
        let midX = column.count > 1 ? column.map(\.midX).reduce(0, +) / CGFloat(column.count) : nil

        for row in priced {
            let name = fragments[row][0], price = fragments[row][fragments[row].count - 1]
            guard name.text.contains(where: \.isLetter), !Self.isPriced(name.text), Self.leadingQuantity(name.text) == nil,
                  !fragments[row].dropFirst().contains(where: { Self.quantity($0.text) != nil }) else { continue }
            if let midX, let index = fragments[row].indices.dropFirst().first(where: { abs(fragments[row][$0].boundingBox.midX - midX) < tolerance }) {
                // "З" or "l" alone in the quantity column is a number that was
                // read as a letter. Weights and anything longer stay.
                if let number = Self.lookalikes[fragments[row][index].text] {
                    fragments[row][index] = Line(text: String(number), boundingBox: fragments[row][index].boundingBox)
                }
                continue
            }
            let next = fragments[row][1]
            let area: CGRect
            if let midX, name.boundingBox.maxX < midX - tolerance / 2, next.boundingBox.minX > midX + tolerance / 2 {
                area = CGRect(x: midX - characterWidth * 1.8, y: name.boundingBox.minY, width: characterWidth * 3.6, height: name.boundingBox.height)
                let amounts = ReceiptDraft.amounts(in: ReceiptTextLayout.joined(fragments[row]).text)
                if amounts.count == 2, let count = Self.quotient(amounts[1], by: amounts[0]) {
                    insert(count, in: area, row: row)
                    continue
                }
            } else {
                let left = name.boundingBox.maxX + characterWidth * 0.8
                let right = next.boundingBox.minX - characterWidth * 0.8
                guard midX == nil, right - left > characterWidth * 2 else { continue }
                area = CGRect(x: left, y: name.boundingBox.minY, width: right - left, height: name.boundingBox.height)
            }
            missingQuantities.append(MissingQuantity(row: row, area: area, name: name.boundingBox, price: price.boundingBox,
                                                     widest: characterWidth * 5, mayBeAddOn: false))
        }
    }

    private mutating func insert(_ quantity: Int, in area: CGRect, row: Int) {
        let line = Line(text: String(quantity), boundingBox: area)
        let index = fragments[row].firstIndex { $0.boundingBox.minX > area.midX } ?? fragments[row].endIndex
        fragments[row].insert(line, at: index)
    }

    /// How many times `unit` goes into `amount`, when it does exactly.
    static func quotient(_ amount: Money, by unit: Money) -> Int? {
        guard unit > .zero, amount >= unit, amount.minorUnits % unit.minorUnits == 0 else { return nil }
        let count = amount.minorUnits / unit.minorUnits
        return count <= 99 ? Int(count) : nil
    }

    // MARK: - Add-ons

    /// A row that starts to the right of the dish names is an add-on or a note
    /// for the dish above it. Each row is compared with the nearest dish, so a
    /// margin that drifts across a photo doesn't matter.
    private mutating func markAddOns() {
        /// The dish above: where its quantity and its name start.
        struct Dish {
            var quantityX: CGFloat?
            var nameX: CGFloat
            var isPriced: Bool
        }
        var dish: Dish?
        // Some receipts print a number only when it is more than one, and then
        // a dish without a number isn't an add-on.
        let printsOnes = region.contains { row in
            let first = fragments[row][0].text
            return (leadingColumns(row) != nil) && (Self.quantity(first) ?? Self.leadingQuantity(first).flatMap(Self.quantity)) == 1
        }
        // The quantity column of a dish whose own number was lost.
        var quantityX: CGFloat?
        let firstColumns = region.compactMap { leadingColumns($0) }.first
        for row in region {
            let line = ReceiptTextLayout.joined(fragments[row])
            let isPriced = Self.isPriced(line.text)
            if let leading = leadingColumns(row) {
                // "  2 Extra Egg" under a dish: its number starts where names do.
                if let above = dish, above.isPriced, let quantityX = above.quantityX, quantityX < above.nameX - characterWidth,
                   leading.quantityX > above.nameX - characterWidth * 0.7 {
                    addOns.insert(row)
                    continue
                }
                dish = Dish(quantityX: leading.quantityX, nameX: leading.nameX, isPriced: isPriced)
                quantityX = leading.quantityX
                continue
            }
            guard line.text.contains(where: \.isLetter), !Self.describesPrice(line.text), !ReceiptDraft.isSummaryLabel(line.text) else {
                // "2 @ 8.50 | 17.00" is the price row of the dish above.
                if isPriced { dish?.isPriced = true }
                continue
            }
            // Fees and money off are often set further right than the dishes,
            // and belong to the whole bill. So does an item with its own number.
            if isPriced, ReceiptDraft.isCharge(line.text) || line.text.contains(/^\s*\d{4,}\s/) {
                if !ReceiptDraft.isCharge(line.text) { dish = Dish(quantityX: nil, nameX: nameX(row), isPriced: true) }
                continue
            }
            let startX = line.boundingBox.minX
            if dish == nil, isPriced, let column = firstColumns,
               abs(column.nameX - startX) < characterWidth, column.quantityX < startX - characterWidth {
                // The first dish, where the others show a number.
                missingQuantities.append(missingLeadingQuantity(row, quantityX: column.quantityX, mayBeAddOn: false))
                dish = Dish(quantityX: column.quantityX, nameX: startX, isPriced: true)
                quantityX = column.quantityX
                continue
            }
            guard let above = dish, above.isPriced || !isPriced else {
                dish = Dish(quantityX: nil, nameX: nameX(row), isPriced: isPriced)
                continue
            }
            if startX > above.nameX + characterWidth * 1.4 {
                addOns.insert(row)
            } else if let quantityX = above.quantityX ?? quantityX, quantityX < above.nameX - characterWidth, startX > quantityX + characterWidth * 0.6 {
                // Right of the numbers, about where names start. With a price,
                // only the photo can tell an add-on from a dish whose number
                // was lost.
                if isPriced {
                    missingQuantities.append(missingLeadingQuantity(row, quantityX: quantityX, mayBeAddOn: printsOnes))
                    dish = Dish(quantityX: quantityX, nameX: startX, isPriced: true)
                } else {
                    addOns.insert(row)
                }
            } else {
                dish = Dish(quantityX: nil, nameX: nameX(row), isPriced: isPriced)
            }
        }
    }

    /// Where a row's name starts. A single letter or star before it, such as
    /// the "E" or "*" of a tax group, isn't part of the name.
    private func nameX(_ row: Int) -> CGFloat {
        let first = fragments[row][0]
        if first.text.contains(/^\s*[A-Z*#]\s*$/), fragments[row].count > 1, fragments[row][1].text.contains(where: \.isLetter) {
            return fragments[row][1].boundingBox.minX
        }
        guard let mark = first.text.prefixMatch(of: /[A-Z*#]\s+(?=\S)/) else { return first.boundingBox.minX }
        return first.boundingBox.minX + first.boundingBox.width * Self.width(String(mark.output)) / max(Self.width(first.text), 1)
    }

    private func missingLeadingQuantity(_ row: Int, quantityX: CGFloat, mayBeAddOn: Bool) -> MissingQuantity {
        let name = fragments[row][0].boundingBox
        let left = quantityX - characterWidth * 0.6
        return MissingQuantity(row: row,
                               area: CGRect(x: left, y: name.minY, width: name.minX - characterWidth * 0.3 - left, height: name.height),
                               name: name, price: fragments[row][fragments[row].count - 1].boundingBox,
                               widest: characterWidth * 5, mayBeAddOn: mayBeAddOn)
    }

    /// Where a row's leading quantity and its name start: "2 | Ramen",
    /// "2 Ramen", or "2x Ramen".
    private func leadingColumns(_ row: Int) -> (quantityX: CGFloat, nameX: CGFloat)? {
        let first = fragments[row][0]
        if Self.quantity(first.text) != nil, fragments[row].count > 1, fragments[row][1].text.contains(where: \.isLetter) {
            return (first.boundingBox.minX, fragments[row][1].boundingBox.minX)
        }
        guard let quantity = Self.leadingQuantity(first.text) else { return nil }
        let share = Self.width(quantity) / max(Self.width(first.text), 1)
        return (first.boundingBox.minX, first.boundingBox.minX + first.boundingBox.width * share)
    }

    // MARK: - The price column

    /// A row whose amount wasn't recognized, or only as nonsense.
    struct MissingPrice: Equatable, Sendable {
        /// Where the amount should be, and the words it belongs to.
        var area: CGRect
        var name: CGRect
        /// What was recognized there instead, such as "117.9ąźł".
        var unreadable: Line?
    }

    /// Rows without an amount on a page whose amounts line up at the right,
    /// from just above the first priced row to just below the last. Most are notes and
    /// headings; only the photo shows whether something is printed there.
    static func missingPrices(in lines: [Line]) -> [MissingPrice] {
        let rows = ReceiptTextLayout.fragmentRows(from: lines)
        // "14.2šîł" for 14.25 has lost its last digit.
        func isWhole(_ text: String) -> Bool { isPriced(text) && !text.contains(/\d[.,]\d[^\d\s.,)]{1,4}$/) }
        let priced = rows.indices.filter { rows[$0].count > 1 && isWhole(rows[$0][rows[$0].count - 1].text) }
        guard priced.count > 1, let first = priced.first, let last = priced.last else { return [] }
        let amounts = priced.map { rows[$0][rows[$0].count - 1] }
        let edge = amounts.map(\.boundingBox.maxX).sorted()[amounts.count / 2]
        let widths = amounts.map { $0.boundingBox.width / width($0.text) }.sorted()
        let character = widths[widths.count / 2]
        let column = amounts.filter { abs($0.boundingBox.maxX - edge) < character * 2 }
        guard column.count * 3 > amounts.count * 2 else { return [] }
        let left = min(column.map(\.boundingBox.minX).min() ?? edge, edge - character * 7) - character

        // The first dishes may be the ones without a price.
        return (0..<min(rows.count, last + 3)).compactMap { index in
            let row = rows[index]
            let text = ReceiptTextLayout.joined(row).text
            guard text.contains(where: \.isLetter), !isWhole(text), !isTableHeading(text) else { return nil }
            // The amount may be on a row of its own, just above or below.
            for next in [index - 1, index + 1] where rows.indices.contains(next) {
                let text = ReceiptTextLayout.joined(rows[next]).text
                if isPriced(text), !text.contains(where: \.isLetter) || describesPrice(text) { return nil }
            }
            let unreadable = row.count > 1 && row[row.count - 1].boundingBox.midX > left ? row[row.count - 1] : nil
            if index < first - 3, unreadable == nil || unreadable!.text.count > 4 { return nil }
            // "Gallons 9.022" is read well, and isn't a price.
            if unreadable?.text.contains(/^\s*\d+[.,]\d{3}\s*$/) == true { return nil }
            // A total like "117.9ąźł" still starts with digits; "Table 7" doesn't.
            if let unreadable, unreadable.text.count > 4, unreadable.text.first(where: { !"$€£¥ ".contains($0) })?.isNumber != true { return nil }
            guard let words = row.last(where: { $0 != unreadable && $0.text.contains(where: \.isLetter) }),
                  row.allSatisfy({ $0 == unreadable || $0.boundingBox.maxX < left }) else { return nil }
            return MissingPrice(area: CGRect(x: left, y: words.boundingBox.minY, width: edge + character * 1.5 - left, height: words.boundingBox.height),
                                name: words.boundingBox, unreadable: unreadable)
        }
    }

    // MARK: - Reading text

    /// Characters wide, with Chinese characters twice as wide as Latin ones.
    private static func width(_ text: String) -> CGFloat {
        text.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2E7F ? 2 : 1) }
    }

    private static func isPriced(_ text: String) -> Bool { ReceiptDraft.lastAmount(in: text) != nil }

    /// Single letters that text recognition returns for a printed digit.
    private static let lookalikes = ["З": 3, "з": 3, "l": 1, "I": 1, "|": 1, "i": 1, "S": 5, "s": 5, "B": 8, "Z": 2, "z": 2]

    /// "2", "2x", "x2", or "×2" on its own. "02" numbers a line.
    static func quantity(_ text: String) -> Int? {
        guard let match = text.wholeMatch(of: /\s*(?:[xX×]\s?)?([1-9]\d?)\s?[xX×]?\s*/), let count = Int(match.1) else { return nil }
        return count
    }

    /// The quantity before a name with the space after it, such as "2 " in
    /// "2 Ramen". Sizes and weights ("1.90 lb", "12 oz") aren't quantities.
    private static func leadingQuantity(_ text: String) -> String? {
        // Chinese receipts often leave no space: "1雲吞麵".
        guard let match = text.prefixMatch(of: /[1-9]\d?\s?[xX×]?(?:\s+(?=\S)|(?=[\u{4E00}-\u{9FFF}]))/),
              text[match.range.upperBound...].contains(where: \.isLetter),
              !text[match.range.upperBound...].hasPrefix("@"),
              ReceiptDraft.packSize(Int(text[match.range].filter(\.isNumber)) ?? 0, in: String(text)) == nil else { return nil }
        return String(text[match.range])
    }

    /// Rows that explain a price instead of naming something: "2 @ 8.50",
    /// "1.90 lb @ 0.59/lb", "x2 | 56.00", "($20.00 ea.)".
    static func describesPrice(_ text: String) -> Bool {
        guard text.contains("@") || text.contains(/^\s*[($€£¥]*\s*[xX×]?\s*\d/) else { return false }
        // "2 Lobster Roll" begins with a number too, but names a dish.
        return !text.replacing(/(?i)\b(?:lbs?|kg|g|oz|ea|each|per|for|pcs?|stk|st|eur|x|[a-z])\b|[份个個件斤公克位杯瓶盒]/, with: "").contains(where: \.isLetter)
    }
}
