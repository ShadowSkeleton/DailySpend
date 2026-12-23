import Foundation

/// The cash and the change a receipt prints, used for one question only: is
/// an amount that was read as the total really the cash handed over?
///
/// The total that was read stays unless the receipt's own numbers speak
/// against it, such as 200.00 in cash, 89.40 in change, and 110.60 printed as
/// due. Printed layouts vary too much for anything looser: every rule that
/// guessed fixed some receipts and broke others.
nonisolated struct ReceiptCash {
    private let rows: [String]
    /// Rows labeled as cash handed over, and as change.
    private var cashRows = Set<Int>()
    private var changeRows = Set<Int>()
    /// Rows that name the amount due, without subtotals, savings, or points.
    private var dueRows = Set<Int>()
    private let table: Set<Int>
    private let cash: Money?
    /// The change given back. Nil when none is printed or it is 0.00.
    private let change: Money?

    init(rows printedRows: [String]) {
        let rows = printedRows.flatMap(Self.separatingLabels)
        let table = ReceiptDraft.tipTableRows(in: rows)
        let folded = rows.map(Self.folded)
        let hasAmount = rows.map { ReceiptDraft.lastAmount(in: $0) != nil }

        let due = Set(rows.indices.filter { !table.contains($0) && hasAmount[$0] && Self.namesAmountDue(rows[$0]) })
        let canBeCash = rows.indices.filter {
            !due.contains($0) && !Self.matches(folded[$0], Self.lowersTotal) && !Self.matches(folded[$0], Self.raisesTotal)
        }
        var cashRows = Set(canBeCash.filter { Self.matches(folded[$0], Self.cashLabel) })
        // "Oil Change 45.00" above the total is something that was bought.
        let anchor = due.union(cashRows).min()
        var changeRows = Set(canBeCash.filter { index in
            Self.matches(folded[index], Self.changeLabel)
                || (anchor.map { index > $0 } == true && Self.matches(folded[index], Self.possibleChangeLabel))
        })
        cashRows.subtract(changeRows)
        // Recognition can put a label and its amount on separate rows. When
        // several labels come first, nothing tells whose amounts follow.
        for index in rows.indices.dropFirst().dropLast() where cashRows.contains(index) || changeRows.contains(index) {
            guard !hasAmount[index], hasAmount[index - 1], hasAmount[index + 1],
                  !rows[index + 1].contains(where: \.isLetter) else { continue }
            if cashRows.contains(index) { cashRows.insert(index + 1) } else { changeRows.insert(index + 1) }
        }

        self.rows = rows
        self.table = table
        self.dueRows = due
        self.cashRows = cashRows
        self.changeRows = changeRows
        cash = cashRows.compactMap { ReceiptDraft.lastAmount(in: rows[$0]) }.filter { $0 > .zero }.max()
        change = changeRows.compactMap { ReceiptDraft.lastAmount(in: rows[$0])?.magnitude }.filter { $0 > .zero }.max()
    }

    /// The cash less any change, when the receipt labels the cash.
    var kept: Money? {
        guard let cash else { return nil }
        let kept = cash - (change ?? .zero)
        return kept > .zero ? kept : nil
    }

    /// The amount due when every row that names one agrees.
    var onlyAmountDue: Money? {
        let named = rows.indices.filter { !table.contains($0) && Self.namesAmountDue(rows[$0], orReceived: true) }
            .compactMap { ReceiptDraft.lastAmount(in: rows[$0]) }.filter { $0 > .zero }
        return Set(named).count == 1 ? named.first : nil
    }

    /// Whether an amount is printed as the change and nowhere else.
    func isOnlyChange(_ amount: Money) -> Bool {
        let found = rowsPrinting(amount)
        return !found.isEmpty && found.isSubset(of: changeRows)
    }

    /// What was spent: `total` itself, or another amount when the receipt
    /// proves that `total` is the cash or the change. Nil when it is only the
    /// change and nothing shows what was spent. With `allowingAdjustments`, a
    /// printed discount, tip, or fee below the total may explain the cash.
    func spent(insteadOf total: Money, allowingAdjustments: Bool) -> Money? {
        // With the change printed, even as 0.00, the cash settles it.
        let showsChange = changeRows.contains { ReceiptDraft.lastAmount(in: rows[$0]) != nil }
        if showsChange, kept == total { return total }
        let printing = rowsPrinting(total)

        if !printing.isEmpty, printing.isSubset(of: changeRows) {
            if let kept { return kept }
            guard let change else { return nil }
            return dueAmounts.first { !rowsPrinting($0 + change).isEmpty }
        }
        if let change, total > change {
            let difference = total - change
            // 200.00 less 89.40 in change is the 110.60 printed as due. A total
            // the receipt asks for itself stays: with a tip, two totals can
            // differ by exactly the change.
            let isAskedFor = printing.contains { dueRows.contains($0) && !Self.matches(Self.folded(rows[$0]), Self.maybePaid) }
            if !isAskedFor, dueAmounts.contains(difference) { return difference }
            let isPaid = !printing.isEmpty && printing.allSatisfy {
                cashRows.contains($0) || (!dueRows.contains($0) && Self.matches(Self.folded(rows[$0]), Self.paidLabel))
            }
            // Total plus change is the cash, so the total isn't.
            let isLessThanCash = !rowsPrinting(total + change).isEmpty && !printing.isSubset(of: cashRows)
            let isPrinted = !rowsPrinting(difference).subtracting(cashRows).subtracting(changeRows).isEmpty
            if isPaid, !isLessThanCash, isPrinted || printing.isSubset(of: cashRows) { return difference }
        }
        if !showsChange, !printing.isEmpty, printing.isSubset(of: cashRows), let due = dueAmounts.last {
            // More cash than was due: the change wasn't recognized, unless a
            // labeled row prints the difference, such as a donation. Less cash
            // is only part of the payment when a card or wallet paid the rest.
            if total > due {
                let isLabeled = rowsPrinting(total - due).contains { rows[$0].contains(where: \.isLetter) }
                return isLabeled || isExplained(total, from: due) ? total : due
            }
            let paidOtherwise = rowsPrinting(due - total).contains { index in
                // "Member card discount" lowers the total; it pays nothing.
                let text = Self.folded(rows[index])
                return Self.matches(text, Self.otherPayment) && !Self.matches(text, Self.lowersTotal)
                    && ReceiptDraft.lastAmount(in: rows[index]).map { $0 > .zero } == true
            }
            if total < due, paidOtherwise { return due }
        }
        if allowingAdjustments, let kept, dueAmounts.contains(total), isExplained(kept, from: total) { return kept }
        return total
    }

    /// The amount due after a discount, when `total` is what was due before
    /// it: "Total 126.00", "Discount -13.20", then "Amount due 112.80". All
    /// three have to be printed in that order and add up.
    func due(afterDiscountFrom total: Money) -> Money? {
        guard let start = rows.indices.first(where: { !table.contains($0) && ReceiptDraft.lastAmount(in: rows[$0]) == total && rows[$0].contains(where: \.isLetter) })
        else { return nil }
        var discounts = Money.zero
        for index in rows.indices where index > start && !table.contains(index) {
            guard let amount = ReceiptDraft.lastAmount(in: rows[index]) else { continue }
            if dueRows.contains(index) {
                if discounts > .zero, total - discounts == amount { return amount }
            } else if Self.matches(Self.folded(rows[index]), Self.lowersTotal), !ReceiptDraft.isPrepayment(rows[index]) {
                discounts = discounts + amount.magnitude
            }
        }
        return nil
    }

    // MARK: - Rows

    private var dueAmounts: [Money] {
        dueRows.sorted().compactMap { ReceiptDraft.lastAmount(in: rows[$0]) }.filter { $0 > .zero }
    }

    /// Rows that print an amount, apart from a suggested-tip table.
    private func rowsPrinting(_ amount: Money) -> Set<Int> {
        Set(rows.indices.filter {
            !table.contains($0) && ReceiptDraft.amounts(in: rows[$0]).contains { $0.magnitude == amount.magnitude }
        })
    }

    /// Whether discounts, or tips and fees, printed below the amount due lead
    /// from it to `paid`. Discounts only lower it and tips only raise it.
    private func isExplained(_ paid: Money, from due: Money) -> Bool {
        guard let start = dueRows.filter({ ReceiptDraft.lastAmount(in: rows[$0]) == due }).max() else { return false }
        var changes: [Money] = []
        for index in rows.indices where index > start && !cashRows.contains(index) && !changeRows.contains(index) && !table.contains(index) {
            let text = Self.folded(rows[index])
            // "Service charge included" is already part of the amount due,
            // unless the printed change shows it was paid on top.
            guard let amount = ReceiptDraft.lastAmount(in: rows[index]),
                  change != nil || !Self.matches(text, #"\bin[ck]l"#) else { continue }
            if Self.matches(text, Self.rounding) {
                if amount.magnitude < Money(minorUnits: 100) { changes += [amount.magnitude, .zero - amount.magnitude] }
            } else if Self.matches(text, Self.lowersTotal) {
                changes.append(.zero - amount.magnitude)
            } else if Self.matches(text, Self.raisesTotal), amount > .zero {
                changes.append(amount)
            }
        }
        return changes.contains { due + $0 == paid } || (changes.count > 1 && due + changes.reduce(.zero, +) == paid)
    }

    // MARK: - Labels

    private static let cashLabel = #"现金|現金|\b(cash|tendered|bargeld|especes|efectivo|contanti)\b"#
    private static let changeLabel = #"找零|找续|找續|找回|找赎|找贖|找钱|找錢|应找|應找|\b(ruckgeld|wechselgeld|vuelto)\b"#
    /// Words that mean change only below the total or the cash.
    private static let possibleChangeLabel = #"\b(change|rendue?|monnaie|cambio|resto)\b"#
    private static let paidLabel = #"付款|收款|支付|实收|實收|\b(paid|payment|received)\b"#
    /// Rows that name the amount due on some receipts and the cash on others.
    private static let maybePaid = paidLabel + "|实付|實付|" + cashLabel
    private static let otherPayment = #"卡|微信|支付|银联|銀聯|闪付|八达通|八達通|人民币|\b(card|visa|mastercard|amex|discover|debit|credit|ebt|check|paypal|venmo|zelle|octopus|karte|tarjeta|carte|cb|bancomat)\b"#
    private static let lowersTotal = #"优惠|優惠|折扣|折讓|满减|滿減|立减|立減|减免|減免|抵扣|红包|紅包|券|\b(disc|discounts?|coupons?|vouchers?|savings?|promo|dto|descuento|remise|rabatt|sconto|kohl's|cash back)\b"#
    private static let raisesTotal = #"小费|小費|服务费|服務費|餐位|茶位|打包费|包装费|配送费|手续费|手續費|\b(tip|gratuity|service|surcharge|fees?)\b"#
    private static let rounding = #"抹零|舍入|四舍五入|\brounding\b"#
    private static let dueLabel = #"合计|合計|总计|總計|总额|總額|总金额|總金額|应付|應付|实付|實付|应收|應收|\b(total[a-z]*|amount due|balance due|summe|gesamtbetrag|net a payer|importe)\b"#
    /// Totals of something other than money due, or of only a part of it.
    private static let otherTotals = #"小计|小計|节省|節省|积分|積分|数量|數量|件数|件數|累计|累計|押金|商家|平台|余额|餘額|税|稅|\b((sub|sous)[ -]?total|points|items|qty|tax|total( cash)? (tendered|received|change))\b"#

    /// "Totale IVA" and "Summe Netto" are parts of the total. "Total TVA incl."
    /// and "Netto a pagare" can be all of it.
    private static let partialTotals = #"\b(iva|mwst|ust|tva|btw|vat|netto|ht|sconti|desconto)\b"#
    private static let wholeTotals = #"\b(in[ck]l|compres|a pagare|a pagar|a payer|zu zahlen)"#

    /// Whether a row names the amount a receipt asks for. "Received" (实收)
    /// means that on some receipts and the cash on others.
    static func namesAmountDue(_ row: String, orReceived: Bool = false) -> Bool {
        let text = folded(row)
        guard !matches(text, otherTotals), !matches(text, lowersTotal),
              !matches(text, partialTotals) || matches(text, wholeTotals) else { return false }
        return matches(text, dueLabel) || (orReceived && matches(text, "实收|實收"))
    }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    /// Small printers put several labels on one line, such as "合计: 110.60
    /// 现金: 200.00". It becomes one row per label when every part has its own
    /// label and one amount after it.
    private static func separatingLabels(_ row: String) -> [String] {
        guard ReceiptDraft.amounts(in: row).count > 1,
              let gap = try? NSRegularExpression(pattern: #"(?<=\d[.,]\d{2})[\s|,;]+(?=\p{L})"#) else { return [row] }
        let marked = gap.stringByReplacingMatches(in: row, range: NSRange(row.startIndex..., in: row), withTemplate: "\n")
        let parts = marked.components(separatedBy: "\n")
        let isClear = parts.allSatisfy { part in
            ReceiptDraft.amounts(in: part).count == 1 && part.first(where: { $0.isLetter || $0.isNumber })?.isLetter == true
        }
        return isClear ? parts : [row]
    }
}

nonisolated extension Money {
    var magnitude: Money { Money(minorUnits: abs(minorUnits)) }
}
