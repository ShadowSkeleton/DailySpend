import ImageIO
import os
import XCTest
@testable import DailySpend

/// Receipts paid in cash print amounts that were never spent: the cash handed
/// over and the change. Neither reader may take them for the total. A scan
/// must also always finish, even when the on-device model doesn't.
@MainActor
final class ReceiptCashAndLimitsTests: XCTestCase {
    private func cents(_ minorUnits: Int64) -> Money { Money(minorUnits: minorUnits) }

    /// Rows as the total-only reader sees them, top to bottom.
    private func lines(_ rows: [String]) -> [ReceiptAmountParser.Line] {
        rows.enumerated().map { index, text in
            .init(text: text, boundingBox: CGRect(x: 0.1, y: 0.9 - 0.8 * Double(index) / Double(max(rows.count, 2)),
                                                  width: 0.8, height: 0.03))
        }
    }

    private func totalOnly(_ rows: [String]) -> Double? { ReceiptReader.totalOnly(from: [lines(rows)]) }

    private let chineseRows = ["老王面馆", "2026-12-18 | 12:10", "红烧牛肉面 | 1 | 38.00", "凉拌黄瓜 | 1 | 12.60",
                               "小笼包 | 2 | 60.00", "应收金额 | 110.60", "现金 | 200.00", "找零 | 89.40", "谢谢惠顾"]
    private let deliRows = ["CORNER BAGEL CO", "Everything Bagel | 4.25", "Cashew Latte | 6.50", "Tomato Soup | 6.25",
                            "Subtotal | 17.00", "Tax | 1.51", "Total | 18.51", "Cash | 20.00", "Change Due | 1.49"]

    // MARK: - When the receipt proves a total is the cash

    /// `total` when nothing on the receipt disproves it.
    private func spent(_ total: Int64, _ rows: [String], allowingAdjustments: Bool = false) -> Int64? {
        ReceiptCash(rows: rows).spent(insteadOf: cents(total), allowingAdjustments: allowingAdjustments)?.minorUnits
    }

    func testCashIsReplacedByTheAmountDue() {
        XCTAssertEqual(spent(20000, chineseRows), 11060)
        XCTAssertEqual(spent(2000, deliRows), 1851)
        XCTAssertEqual(spent(8940, chineseRows), 11060, "The change was read as the total")
        XCTAssertEqual(spent(20000, ["牛肉面 110.60", "应收 110.60", "实收 200.00", "找零 89.40"]), 11060)
        XCTAssertEqual(spent(2000, ["Total | 18.51", "Cash", "20.00", "Change", "1.49"]), 1851, "Amounts on the row below their label")
        for change in ["RÜCKGELD 1,49", "Rendu 1,49 €", "Monnaie 1,49", "Vuelto 1,49", "RESTO 1,49", "Change -1.49", "1.49"] {
            XCTAssertEqual(spent(2000, ["TOTAL 18,51", "Cash 20,00", change]), 1851, change)
        }
    }

    func testATotalThatFitsIsNeverReplaced() {
        XCTAssertEqual(spent(11060, chineseRows), 11060)
        XCTAssertEqual(spent(1851, deliRows), 1851)
        XCTAssertEqual(spent(11060, ["现金 200.00", "找零 89.40", "实收 110.60"]), 11060)
        XCTAssertEqual(spent(2500, ["Noodles 20.00", "Drink 5.00", "Total 25.00", "Change 5.00"]), 2500, "The cash wasn't recognized")
        XCTAssertEqual(spent(1500, ["Subtotal 20.00", "Discount -5.00", "Total 15.00", "Cash 20.00", "Change 5.00"]), 1500)
        XCTAssertEqual(spent(6500, ["Service Qty Total", "Oil Change 45.00", "Wiper 20.00", "Visa 65.00"]), 6500)
        // A receipt can explain cash that isn't the labeled total.
        XCTAssertEqual(spent(6400, ["Total 54.00", "Tip 10.00", "Cash 64.00"]), 6400)
        XCTAssertEqual(spent(5000, ["Total 80.00", "Deposit 30.00", "Cash 50.00"]), 5000)
        XCTAssertEqual(spent(1000, ["Total 8.25", "Donation 1.75", "Cash 10.00"]), 1000)
        XCTAssertEqual(spent(2178, ["Subtotal 20.00", "Tax 1.78", "Total 22.65", "Cash 21.78"]), 2178, "A lower price for cash")
        XCTAssertEqual(spent(10600, ["合计 100.00", "餐位费 4.00", "打包费 2.00", "实收 106.00", "微信支付"]), 10600)
    }

    func testOnlyALabeledAdjustmentExplainsTheCash() {
        XCTAssertEqual(spent(12060, ["合计 120.60", "优惠 -10.00", "现金 200.00", "找零 89.40"], allowingAdjustments: true), 11060)
        XCTAssertEqual(spent(5400, ["Total 54.00", "Tip 10.00", "Cash 64.00"], allowingAdjustments: true), 6400)
        for (total, rows) in [(1851, ["Total 18.51", "Cash 20.00", "1.49"]), (11060, ["合计 110.60", "现金 200.00", "找 89.40"]),
                              (10000, ["合计 100.00", "云闪付 60.00", "现金 40.00"]), (10000, ["Total 100.00", "EBT 60.00", "Cash 40.00"]),
                              (4500, ["Total 45.00", "Cash 50.00", "Points earned 5.00"]), (6000, ["Total 60.00", "Cash Back 40.00", "Visa 100.00"]),
                              (4500, ["Total 45.00", "Discover 5.00", "Cash 40.00"])] as [(Int64, [String])] {
            XCTAssertEqual(spent(total, rows, allowingAdjustments: true), total, rows.joined(separator: " / "))
        }
        XCTAssertEqual(spent(11000, ["Total 110.00", "Service charge included 10.00", "Cash 120.00"], allowingAdjustments: true), 11000)
        XCTAssertEqual(spent(9000, ["Total 90.00", "Service incl. 9.00", "Cash 100.00", "Change 1.00"], allowingAdjustments: true), 9900)
    }

    func testAMemberCardDiscountIsNotACardPayment() {
        for (total, rows) in [(6500, ["合计 70.80", "会员卡优惠 5.80", "现金 65.00"]),
                              (5000, ["Total 60.00", "Loyalty Card Reward -10.00", "Cash 50.00"]),
                              (40000, ["Total 600.00", "Trade-in credit -200.00", "Cash 400.00"])] as [(Int64, [String])] {
            XCTAssertEqual(spent(total, rows), total, rows.joined(separator: " / "))
        }
        XCTAssertEqual(spent(4000, ["Total 100.00", "Visa Credit 60.00", "Cash 40.00"]), 10000, "A card that did pay")
    }

    func testTwoTotalsThatDifferByTheChange() {
        XCTAssertEqual(spent(6000, ["Total 50.00", "Tip 10.00", "Grand Total 60.00", "Cash 50.00", "Cash 20.00", "Change 10.00"]), 6000)
        XCTAssertEqual(spent(10000, ["牛排 80.00", "小菜 20.00", "收 120.00", "找零 20.00", "实收 100.00"]), 10000)
    }

    func testOnlyTheWholeAmountIsNamedAsDue() {
        for row in ["Totale IVA 1,18", "Summe MwSt 3,79", "Summe Netto 228,34", "Importe IVA 0,85", "Sous-total 9,50",
                    "Total HT 100,00", "Totale sconti 2,00", "平台合计 5.00"] {
            XCTAssertFalse(ReceiptCash.namesAmountDue(row), row)
        }
        for row in ["TOTALE EURO 13,00", "Summe 251,17", "Importe a pagar 13,00", "Total TVA incl. 12,00", "Summe inkl. MwSt 251,17",
                    "NET A PAYER 10,45", "应收 110.60"] {
            XCTAssertTrue(ReceiptCash.namesAmountDue(row), row)
        }
        XCTAssertEqual(totalOnly(["BAR ROMA", "Caffè 3,00", "Panino 10,00", "TOTALE EURO 13,00", "Bancomat 13,00", "Totale IVA 1,18"]), 13)
        XCTAssertEqual(totalOnly(["便利店", "饮料 38.00", "应收 38.00", "会员余额支付 38.00", "还应收 0.00"]), 38, "Nothing left to pay")
    }

    /// The model's total stays when its own items or subtotal lead to it.
    func testATotalThatAddsUpIsKept() {
        func total(_ items: [(String, Int64)], subtotal: Int64? = nil, tax: Int64? = nil, _ total: Int64, _ rows: [String]) -> Int64? {
            ReceiptDraft(items: items.map { .init(name: $0.0, quantity: 1, price: cents($0.1)) }, subtotal: subtotal.map(cents),
                         tax: tax.map(cents), total: cents(total), source: .appleIntelligence)
                .grounded(in: rows).reconciled().total?.minorUnits
        }
        XCTAssertEqual(total([("牛肉面", 2000), ("加菜", 1500), ("饮料", 600)], 4100,
                             ["牛肉面 20.00", "合计 20.00", "加菜 15.00", "饮料 6.00", "现金 41.00"]), 4100)
        XCTAssertEqual(total([], subtotal: 10000, tax: 1500, 11500,
                             ["Total HT 100,00", "TVA 5,00", "TVA 10,00", "Espèces 115,00"]), 11500)
        // Cash and its change always add up too. That proves nothing.
        XCTAssertEqual(ReceiptDraft(items: [.init(name: "红烧牛肉面", quantity: 1, price: cents(11060))], tip: cents(8940),
                                    total: cents(20000), source: .appleIntelligence)
            .grounded(in: chineseRows).reconciled().total, cents(11060))
    }

    func testWordsThatOnlyLookLikeCash() {
        XCTAssertFalse(ReceiptCash(rows: deliRows).isOnlyChange(cents(650)), "Cashew Latte")
        XCTAssertTrue(ReceiptCash(rows: deliRows).isOnlyChange(cents(149)))
        XCTAssertFalse(ReceiptCash(rows: ["Oil Change 45.00", "Total 45.00"]).isOnlyChange(cents(4500)))
        XCTAssertNil(ReceiptCash(rows: ["No exchanges 5.00", "Cashmere Scarf 80.00", "Cashier 12.00", "Cash Discount 1.00", "Cash tip 10.00",
                                        "Total (Cash) 18.51"]).kept)
    }

    // MARK: - Checking what the model read

    func testCashIsNeverTheModelsTotal() {
        // The model takes the cash for the total and the change for the tip.
        let chinese = ReceiptDraft(items: [.init(name: "红烧牛肉面", quantity: 1, price: cents(3800)),
                                           .init(name: "凉拌黄瓜", quantity: 1, price: cents(1260)),
                                           .init(name: "小笼包", quantity: 2, price: cents(6000))],
                                   tip: cents(8940), total: cents(20000), source: .appleIntelligence)
            .grounded(in: chineseRows).reconciled()
        XCTAssertEqual(chinese.amountToRecord, cents(11060))
        XCTAssertNil(chinese.tip)
        XCTAssertEqual(chinese.itemsForSplit().reduce(Money.zero) { $0 + $1.price }, cents(11060))
        XCTAssertTrue(chinese.isVerified, "The amount due is printed and the items add up to it")

        let deli = ReceiptDraft(subtotal: cents(1700), tax: cents(149), total: cents(2000), source: .appleIntelligence)
            .grounded(in: deliRows).reconciled()
        XCTAssertEqual(deli.amountToRecord, cents(1851))
        XCTAssertEqual(deli.tax, cents(151), "The change was read as the tax")
        XCTAssertEqual(deli.issues, [])
    }

    func testCashIsOnlyVerifiedByTheItems() {
        // No total is printed, but the cash less the change is one.
        let rows = ["Coffee | 4.00", "Muffin | 3.00", "Cash | 20.00", "Change | 13.00"]
        let items: [ReceiptDraft.LineItem] = [.init(name: "Coffee", quantity: 1, price: cents(400)),
                                              .init(name: "Muffin", quantity: 1, price: cents(300))]
        let draft = ReceiptDraft(items: items, total: cents(2000), source: .appleIntelligence)
            .grounded(in: rows).reconciled()
        XCTAssertEqual(draft.amountToRecord, cents(700))
        XCTAssertTrue(draft.isVerified, "The items add up to the cash less the change")
        let missing = ReceiptDraft(items: [items[0]], total: cents(2000), source: .appleIntelligence)
            .grounded(in: rows).reconciled()
        XCTAssertEqual(missing.amountToRecord, cents(700))
        XCTAssertFalse(missing.isVerified, "An item is missing")

        let onlyCash = ReceiptDraft(total: cents(2000), source: .appleIntelligence)
            .grounded(in: ["Thank you", "Cash | 20.00"]).reconciled()
        XCTAssertEqual(onlyCash.amountToRecord, cents(2000), "Without change it may be exact, so it is filled in")
        XCTAssertFalse(onlyCash.isVerified)
    }

    func testExactCashKeepsTheTotal() {
        let rows = ["Drip Coffee | 3.25", "Blueberry Muffin | 4.50", "Subtotal | 7.75", "Tax | 0.69",
                    "Total | 8.44", "Cash | 8.44", "Change | 0.00"]
        let draft = ReceiptDraft(subtotal: cents(775), tax: cents(69), total: cents(844), source: .appleIntelligence)
            .grounded(in: rows).reconciled()
        XCTAssertEqual(draft.amountToRecord, cents(844))
        XCTAssertTrue(draft.isVerified)
        XCTAssertEqual(totalOnly(rows), 8.44)
    }

    func testTotalPrintedBeforeItsDiscountDoesNotReplaceExactCash() {
        let rows = ["火锅套餐 | 120.60", "合计 | 120.60", "优惠 | -10.00", "现金 | 110.60"]
        let exact = ReceiptDraft(discount: cents(1000), total: cents(11060), source: .appleIntelligence)
            .groundingAmounts(in: rows)
        XCTAssertEqual(exact.total, cents(11060))
        XCTAssertEqual(totalOnly(rows), 110.60)

        // With change, cash less change picks the right one of two totals.
        let due = ReceiptDraft(total: cents(20000), source: .appleIntelligence)
            .groundingAmounts(in: ["合计 | 120.60", "优惠 | -10.00", "应收 | 110.60", "现金 | 200.00", "找零 | 89.40"])
        XCTAssertEqual(due.total, cents(11060))
    }

    func testARealTipOnACashReceiptStays() {
        let rows = ["Ramen | 40.00", "Subtotal | 40.00", "Tax | 3.55", "Tip | 8.00", "Total | 51.55", "Cash | 60.00", "Change | 8.45"]
        let draft = ReceiptDraft(subtotal: cents(4000), tax: cents(355), tip: cents(800), total: cents(5155), source: .appleIntelligence)
            .grounded(in: rows).reconciled()
        XCTAssertEqual(draft.tip, cents(800))
        XCTAssertEqual(draft.amountToRecord, cents(5155))
        XCTAssertTrue(draft.isVerified)
        // Even when the tip happens to equal the change.
        let same = ["Ramen | 40.00", "Tip | 8.00", "Total | 48.00", "Cash | 56.00", "Change | 8.00"]
        XCTAssertEqual(ReceiptDraft(tip: cents(800), source: .appleIntelligence).groundingTip(in: same).tip, cents(800))
    }

    func testMissedCashewItemIsRecovered() {
        let draft = ReceiptDraft(items: [.init(name: "Everything Bagel", quantity: 1, price: cents(425)),
                                         .init(name: "Tomato Soup", quantity: 1, price: cents(625))],
                                 subtotal: cents(1700), tax: cents(151), total: cents(1851), source: .appleIntelligence)
            .grounded(in: deliRows)
        XCTAssertEqual(draft.items.map(\.name), ["Everything Bagel", "Tomato Soup", "Cashew Latte"])
    }

    // MARK: - The total-only reader

    func testTotalOnlyReaderNeverReturnsCash() {
        XCTAssertEqual(totalOnly(chineseRows), 110.60)
        XCTAssertEqual(totalOnly(deliRows), 18.51)
        XCTAssertEqual(totalOnly(["牛肉面 | 110.60", "应收 | 110.60", "实收 | 200.00", "找零 | 89.40"]), 110.60)
        XCTAssertEqual(totalOnly(["牛肉面 | 110.60", "总金额 | 110.60", "收款 | 200.00", "找零 | 89.40"]), 110.60)
        XCTAssertEqual(totalOnly(["SOUP BAR", "62 Vine St", "12/18/2026", "Soup | 18.45", "Sum | 18.45", "Cash Tendered | 20.00", "Change | 1.55"]), 18.45)
        XCTAssertEqual(totalOnly(["Soup | 18.45", "Total | 18.45", "Total Tendered | 20.00", "Change | 1.55"]), 18.45)
        XCTAssertEqual(totalOnly(["牛腩麵 | 110.00", "總計 | 110.00", "現金 | 200.00", "找續 | 90.00"]), 110.00)
        XCTAssertEqual(totalOnly(["牛肉面 | 110.60", "实收 | 110.60"]), 110.60, "On its own it is the total")
    }

    func testTotalOnlyReaderWorksOutTheTotalFromTheCash() {
        XCTAssertEqual(totalOnly(["谢谢惠顾", "应收金额", "现金 | 200.00", "找零 | 89.40"]), 110.60)
        // A label and its amount as separate fragments on one printed row.
        let fragments: [ReceiptAmountParser.Line] = [
            .init(text: "Thank you", boundingBox: CGRect(x: 0.1, y: 0.40, width: 0.3, height: 0.03)),
            .init(text: "Cash", boundingBox: CGRect(x: 0.1, y: 0.30, width: 0.2, height: 0.03)),
            .init(text: "20.00", boundingBox: CGRect(x: 0.7, y: 0.30, width: 0.2, height: 0.03))
        ]
        XCTAssertEqual(ReceiptReader.totalOnly(from: [fragments]), 20.00, "Without change, the cash may be exact")
    }

    // MARK: - Both readers on receipts that could mislead them

    /// Rows, what was spent, and what the model read: its total when it isn't
    /// what was spent, and the other amounts.
    private struct Case {
        var rows: [String]
        var spent: Int64
        var read: Int64?
        var subtotal: Int64?
        var discount: Int64?
        var tax: Int64?
        var tip: Int64?
        /// False when the total-only reader keeps the labeled total, such as
        /// with a separate price for cards.
        var totalOnly: Bool = true
    }

    func testBothReadersOnHardCashReceipts() {
        let cases: [Case] = [
            // A discount between two printed totals.
            Case(rows: ["火锅 | 120.60", "应收 | 120.60", "优惠 | -10.00", "总计 | 110.60", "微信"], spent: 11060, discount: 1000),
            Case(rows: ["火锅 | 120.60", "应收 | 120.60", "优惠 | -10.00", "实收 | 110.60", "微信"], spent: 11060, discount: 1000),
            Case(rows: ["火锅 | 120.60", "合计 | 120.60", "满减 | -10.00", "现金 | 110.60", "找零 | 0.00"], spent: 11060),
            Case(rows: ["火锅 | 120.60", "合计 | 120.60", "优惠 | -10.00", "现金 | 200.00", "找零 | 89.40"], spent: 11060, read: 20000, discount: 1000),
            Case(rows: ["Shirt | 50.00", "Total | 50.00", "Coupon | -5.00", "Cash | 45.00"], spent: 4500),
            // "Received" that includes a charge the receipt prints.
            Case(rows: ["红烧肉 | 100.00", "应收 | 100.00", "服务费 | 10.00", "实收 | 110.00", "微信支付"], spent: 11000, tip: 1000),
            Case(rows: ["红烧肉 | 100.00", "合计 | 100.00", "餐位费 | 6.00", "实收 | 106.00", "支付宝"], spent: 10600, totalOnly: false),
            // The same words the other way around: paid, received, change.
            Case(rows: ["红烧肉 | 110.60", "付款 | 200.00", "实收 | 110.60", "找零 | 89.40"], spent: 11060),
            Case(rows: ["红烧肉 | 110.60", "应付 | 110.60", "实付 | 200.00", "找零 | 89.40"], spent: 11060, read: 20000),
            Case(rows: ["Soup | 18.51", "Total | 18.51", "Amount Paid | 20.00", "Change | 1.49"], spent: 1851, read: 2000),
            // Two labels on one printed line.
            Case(rows: ["红烧肉 | 110.60", "合计: 110.60 | 现金: 200.00", "找零: 89.40"], spent: 11060, read: 20000),
            Case(rows: ["红烧肉 | 110.60", "应收: 110.60 实收: 200.00 找零: 89.40"], spent: 11060, read: 20000),
            // Exact cash with a tip, a deposit, rounding, or no total at all.
            Case(rows: ["Dinner | 50.00", "Subtotal | 50.00", "Tax | 4.00", "Total | 54.00", "Tip | 10.00", "Cash | 64.00"],
                 spent: 6400, subtotal: 5000, tax: 400, tip: 1000),
            Case(rows: ["Dinner | 50.00", "Tax | 4.00", "Total | 54.00", "Cash tip | 10.00", "Cash | 64.00"], spent: 6400, tax: 400, tip: 1000),
            Case(rows: ["Cake | 80.00", "Total | 80.00", "Deposit | 30.00", "Cash | 50.00"], spent: 5000, totalOnly: false),
            Case(rows: ["Coffee | 4.98", "Total | 4.98", "Rounding | 0.02", "Cash | 5.00"], spent: 500),
            Case(rows: ["牛腩麵 | 55.00", "奶茶 | 20.00", "凍檸茶 | 22.00", "現金 | 97.00"], spent: 9700),
            Case(rows: ["Pizza | 8,00", "Birra | 4,00", "Acqua | 1,50", "Pagamento contanti | 13,50"], spent: 1350),
            Case(rows: ["Burger | 20.00", "Subtotal | 20.00", "Tax | 1.78", "Cash | 21.78"], spent: 2178, subtotal: 2000, tax: 178),
            Case(rows: ["牛肉面 | 28.00", "可乐 | 5.00", "蛋糕 | 25.00", "收款金额 | 58.00", "付款方式 | 微信"], spent: 5800),
            Case(rows: ["Shirt | 20.00", "Hat | 10.00", "Belt | 15.00", "Tendered Visa | 45.00"], spent: 4500),
            // A lower price for paying cash: only the model can tell.
            Case(rows: ["Burger | 20.00", "Subtotal | 20.00", "Tax | 1.78", "Total | 22.65", "Cash | 21.78"],
                 spent: 2178, subtotal: 2000, tax: 178, totalOnly: false),
            // Part cash, part something else.
            Case(rows: ["红烧肉 | 100.00", "合计 | 100.00", "现金 | 40.00", "微信 | 60.00"], spent: 10000, read: 4000),
            // Change under its other names.
            Case(rows: ["Pizza | 12,00", "TOTALE EURO | 12,00", "CONTANTI | 20,00", "RESTO | 8,00"], spent: 1200, read: 2000),
            Case(rows: ["Kaffee | 10,50", "SUMME EUR | 10,50", "BAR | 20,00", "Rückgeld | 9,50"], spent: 1050),
            // No cash at all, with labels the cash rules could trip over.
            Case(rows: ["红烧肉 | 68.00", "米饭 | 4.00", "合计: 72.00 优惠: 5.00 实付: 67.00", "微信支付"], spent: 6700, discount: 500),
            Case(rows: ["酸菜鱼 | 94.00", "合计：94.00 | 应付：84.60", "支付宝 | 84.60"], spent: 8460),
            Case(rows: ["酸菜鱼 | 94.00", "应收金额：94.00 | 实收金额：84.00", "支付宝"], spent: 8400),
            Case(rows: ["牛奶 | 12.50", "面包 | 9.90", "合计 | 22.40", "会员优惠总计 | 3.60", "银行卡 | 22.40"], spent: 2240),
            Case(rows: ["牛奶 | 12.50", "合计 | 12.50", "微信支付 | 12.50", "积分总计 | 320.00"], spent: 1250),
            Case(rows: ["宫保鸡丁 | 38.00", "合计 | 38.00", "微信支付 | 38.00", "商家实收 | 33.40"], spent: 3800),
            Case(rows: ["T恤 | 120.00", "總額 | 100.00", "折扣總額 | 20.00", "信用卡 | 100.00"], spent: 10000),
            Case(rows: ["烤鱼 | 100.00", "应收 | 100.00", "服务费10%", "实收 | 110.00", "微信支付"], spent: 11000),
            Case(rows: ["叉燒飯 | 52.00", "凍檸茶 | 8.00", "總計 | 60.00", "八達通 | 60.00", "餘額 | 143.20"], spent: 6000),
            // Cash with the change lost, or with another way to pay.
            Case(rows: ["Soup | 18.51", "Total | 18.51", "Cash | 20.00", "1.49"], spent: 1851, read: 2000),
            Case(rows: ["牛肉面 | 110.60", "合计 | 110.60", "现金 | 200.00", "应找 | 89.40"], spent: 11060, read: 20000),
            Case(rows: ["Menu | 18,00", "TOTAL | 18,00", "ESPECES | 20,00", "MONNAIE | 2,00"], spent: 1800, read: 2000),
            Case(rows: ["火锅 | 100.00", "合计 | 100.00", "云闪付 | 60.00", "现金 | 40.00"], spent: 10000, read: 4000),
            Case(rows: ["Groceries | 100.00", "Total | 100.00", "EBT | 60.00", "Cash | 40.00"], spent: 10000, read: 4000),
            // The last total counts when a discount comes in between.
            Case(rows: ["红烧肉 | 120.60", "总金额 | 120.60", "红包 | -10.00", "应付 | 110.60", "微信"], spent: 11060)
        ]
        for test in cases {
            let name = test.rows.joined(separator: " / ")
            func money(_ minorUnits: Int64?) -> Money? { minorUnits.map(cents) }
            let draft = ReceiptDraft(subtotal: money(test.subtotal), discount: money(test.discount), tax: money(test.tax),
                                     tip: money(test.tip), total: cents(test.read ?? test.spent), source: .appleIntelligence)
                .grounded(in: test.rows).reconciled()
            XCTAssertEqual(draft.total, cents(test.spent), "Model: \(name)")
            if test.totalOnly { XCTAssertEqual(totalOnly(test.rows), cents(test.spent).amount, "Total only: \(name)") }
        }
    }

    func testDiscountsAndFeesThatMentionCashStay() {
        let discount = ReceiptDraft(items: [.init(name: "Burger", quantity: 1, price: cents(2500))], subtotal: cents(2500),
                                    discount: cents(100), tax: cents(214), total: cents(2614), source: .appleIntelligence)
            .grounded(in: ["Burger | 25.00", "Subtotal | 25.00", "Cash Disc | 1.00", "Tax | 2.14", "Total | 26.14"]).reconciled()
        XCTAssertEqual(discount.tax, cents(214))
        XCTAssertEqual(discount.discount, cents(100))
        XCTAssertTrue(discount.isVerified)

        let store = ReceiptDraft(items: [.init(name: "Shirt", quantity: 1, price: cents(5000))], subtotal: cents(5000),
                                 discount: cents(1000), tax: cents(320), total: cents(4320), source: .appleIntelligence)
            .grounded(in: ["Shirt | 50.00", "Subtotal | 50.00", "Kohl's Cash | 10.00", "Tax | 3.20", "Total | 43.20"]).reconciled()
        XCTAssertEqual(store.discount, cents(1000), "Printed without a minus, but the total needs it")
        XCTAssertTrue(store.isVerified)
    }

    func testExactCashIsCheckedAgainstTheItems() {
        let rows = ["牛腩麵 | 55.00", "奶茶 | 20.00", "現金 | 75.00"]
        func draft(_ items: [(String, Int64)]) -> ReceiptDraft {
            ReceiptDraft(items: items.map { .init(name: $0.0, quantity: 1, price: cents($0.1)) }, total: cents(7500), source: .appleIntelligence)
                .grounded(in: rows).reconciled()
        }
        XCTAssertTrue(draft([("牛腩麵", 5500), ("奶茶", 2000)]).isVerified, "The items add up to the cash")
        XCTAssertFalse(draft([("牛腩麵", 5500)]).isVerified)
    }

    /// Every receipt in docs/test-receipts, read the way a phone without
    /// Apple Intelligence reads it.
    func testTotalOnlyReaderOnEveryTestReceipt() async throws {
        let expected: [String: Double] = [
            "01-restaurant-suggested-tip": 42.51, "02-restaurant-tip-charged": 61.26, "03-grocery-long-coupons": 78.02,
            "04-pharmacy-unit-price": 29.35, "05-cafe-tip": 12.90, "06-chinese-hotpot-service": 222.20,
            "07-chinese-supermarket": 83.15, "08-euro-cafe-vat-included": 12.00, "09-ride-fee-tip": 23.18,
            "10-group-dinner-service-charge": 93.89, "11-faded-deli": 22.29, "13-photo-hudson-lantern-bistro": 262.39,
            "14-photo-east-village-noodle-house": 120.69, "15-photo-brooklyn-harbor-grill": 199.25,
            "16-restaurant-tip-after-tax": 44.10, "17-chinese-cash-change": 110.60, "18-deli-cash-change": 18.51,
            "19-cafe-exact-cash": 8.44, "20-noodles-add-ons": 58.87, "21-burgers-two-of-a-dish": 46.31,
            "22-boba-toppings": 21.45, "23-barbecue-quantity-column": 152.08, "24-diner-quantity-after-name": 77.33,
            "25-chinese-add-ons": 67, "26-chinese-takeout-fees": 81, "27-chinese-tea-whole-yuan": 57,
            "28-chinese-pharmacy-name-above": 56.30, "29-grocery-price-below": 24.42, "30-chinese-member-discount": 190.80,
            "31-wrapped-names-per-serving": 201.43
        ]
        for name in expected.keys.sorted() + ["12-not-a-receipt"] {
            let lines = try await ReceiptReader.recognizeText(in: [try testReceipt(name)])
            XCTAssertEqual(ReceiptReader.totalOnly(from: lines), expected[name], name)
        }
    }

    // MARK: - A scan always finishes

    func testAModelThatNeverAnswersFallsBackToTheTotal() async throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("The model reader needs iOS 26") }
        let model = ReceiptModelExtractor(generate: { _, _ in
            // Ignores being cancelled, like a model that won't stop writing.
            await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in }
            return ReceiptDraft(source: .appleIntelligence)
        }, timeLimit: .milliseconds(300))
        // Measured from when the model is asked: reading the photo first can
        // take many seconds on a hosted Mac.
        let asked = OSAllocatedUnfairLock<ContinuousClock.Instant?>(initialState: nil)
        let draft = try await ReceiptReader(modelReading: { rows in
            asked.withLock { $0 = .now }
            return try await model.extract(rows: rows)
        }).read([try testReceipt("18-deli-cash-change")])
        XCTAssertEqual(draft.source, .textRecognition)
        XCTAssertEqual(draft.amountToRecord, cents(1851))
        XCTAssertLessThan(ContinuousClock.now - (try XCTUnwrap(asked.withLock { $0 })), .seconds(15))
    }

    /// The model can end with a cancellation of its own. Only the person
    /// tapping Cancel ends a scan without a result.
    func testTheModelCancellingItselfStillFillsInTheTotal() async throws {
        let draft = try await ReceiptReader(modelReading: { _ in throw CancellationError() })
            .read([try testReceipt("18-deli-cash-change")])
        XCTAssertEqual(draft.source, .textRecognition)
        XCTAssertEqual(draft.amountToRecord, cents(1851))
    }

    func testRunningOutOfTimeOnTheSecondReadKeepsTheFirst() async throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("The model reader needs iOS 26") }
        let model = ReceiptModelExtractor(generate: { _, hint in
            if hint != nil { await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in } }
            return ReceiptDraft(items: [.init(name: "Everything Bagel", quantity: 1, price: Money(minorUnits: 425))],
                                subtotal: Money(minorUnits: 1800), tax: Money(minorUnits: 151),
                                total: Money(minorUnits: 1851), source: .appleIntelligence)
        }, timeLimit: .milliseconds(300))
        let draft = try await model.extract(rows: ["Everything Bagel | 4.25", "Subtotal | 18.00", "Tax | 1.51", "Total | 18.51"])
        XCTAssertGreaterThanOrEqual(draft.issueSeverity, 2, "It did ask for a second read")
        XCTAssertEqual(draft.amountToRecord, cents(1851))
        XCTAssertEqual(draft.source, .appleIntelligence)
    }

    func testCancellingEndsAStuckScanAtOnce() async throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("The model reader needs iOS 26") }
        let started = expectation(description: "The model was asked")
        let model = ReceiptModelExtractor(generate: { _, _ in
            started.fulfill()
            await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in }
            return ReceiptDraft(source: .appleIntelligence)
        }, timeLimit: .seconds(60))
        let page = try testReceipt("18-deli-cash-change")
        let scan = Task { try await ReceiptReader(modelReading: { try await model.extract(rows: $0) }).read([page]) }
        await fulfillment(of: [started], timeout: 30)
        let start = ContinuousClock.now
        scan.cancel()
        do {
            let draft = try await scan.value
            XCTFail("A cancelled scan must not fill anything in: \(draft)")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(2))
    }

    func testLongReceiptsGetMoreTime() throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("The model reader needs iOS 26") }
        XCTAssertEqual(ReceiptModelExtractor.timeLimit(forRowCount: 8), .seconds(20))
        XCTAssertEqual(ReceiptModelExtractor.timeLimit(forRowCount: 55), .seconds(55))
    }

    // MARK: - Dates printed without a year

    func testADateWithoutAYearIsTheMostRecentOne() throws {
        let january = try XCTUnwrap(ReceiptNumberParser.date(from: "2027-01-05"))
        func grounded(_ read: String, _ rows: [String], now: Date) throws -> String {
            let date = try XCTUnwrap(ReceiptNumberParser.date(from: read))
            let result = ReceiptDraft.groundedDate(date, in: rows, now: now)
            let parts = ReceiptNumberParser.calendar.dateComponents([.year, .month, .day], from: result)
            return "\(parts.year!)-\(parts.month!)-\(parts.day!)"
        }
        // A December receipt scanned in January belongs to last year.
        for row in ["12/28 | 7:42 PM", "28/12 19:42", "Dec 28 19:42", "28 December", "12月28日 19:42", "12-28"] {
            XCTAssertEqual(try grounded("2027-12-28", [row, "Total | 18.51"], now: january), "2026-12-28", row)
            XCTAssertEqual(try grounded("2023-12-28", [row, "Total | 18.51"], now: january), "2026-12-28", row)
        }
        XCTAssertEqual(try grounded("2024-01-03", ["01/03", "Total | 9.00"], now: january), "2027-1-3")
        // Tomorrow is allowed for a store in a time zone that is ahead.
        XCTAssertEqual(try grounded("2024-01-06", ["01/06"], now: january), "2027-1-6")
        let morning = january.addingTimeInterval(8 * 3600)
        XCTAssertEqual(try grounded("2024-01-06", ["01/06"], now: morning), "2027-1-6", "At any time of day")
        XCTAssertEqual(try grounded("2024-01-07", ["01/07"], now: morning), "2026-1-7")
        let tomorrow = try XCTUnwrap(ReceiptNumberParser.date(from: "2027-01-06"))
        let dayAfter = try XCTUnwrap(ReceiptNumberParser.date(from: "2027-01-07"))
        let midnight = Calendar.current.startOfDay(for: january)
        XCTAssertEqual(ReceiptDraft(date: tomorrow, source: .appleIntelligence).reconciled(now: midnight).date, tomorrow)
        XCTAssertNil(ReceiptDraft(date: dayAfter, source: .appleIntelligence).reconciled(now: midnight).date)
        XCTAssertEqual(try grounded("2023-02-28", ["Feb 28"], now: january), "2026-2-28")
        XCTAssertEqual(try grounded("2024-02-29", ["Feb 29"], now: january), "2024-2-29")
    }

    func testAPrintedYearIsNeverChanged() throws {
        let now = try XCTUnwrap(ReceiptNumberParser.date(from: "2027-01-05"))
        let april = try XCTUnwrap(ReceiptNumberParser.date(from: "2024-04-26"))
        for row in ["Date: 04/26/2024 | 7:36 PM", "04/26/24", "2024-04-26", "26.04.24", "Apr 26, 2024", "April 26 '24",
                    "26 Apr 24", "2024年4月26日", "24年4月26日", "Apr 26/24", "4/26 '24", "4/26 | 24", "Apr 26 ‘24"] {
            XCTAssertEqual(ReceiptDraft.groundedDate(april, in: [row, "Total | 18.51"], now: now), april, row)
        }
        // The day the model read isn't on the receipt, so nothing is guessed.
        XCTAssertEqual(ReceiptDraft.groundedDate(april, in: ["Soup | 4.26", "Total | 4.26"], now: now), april)
    }

    /// Receipts are read with the Gregorian calendar on every device.
    func testDatesDontDependOnTheDevicesCalendar() throws {
        XCTAssertEqual(ReceiptNumberParser.calendar.identifier, .gregorian)
        let now = try XCTUnwrap(ReceiptNumberParser.date(from: "2027-01-05"))
        let read = try XCTUnwrap(ReceiptNumberParser.date(from: "2024-12-28"))
        XCTAssertEqual(ReceiptDraft.groundedDate(read, in: ["12/28", "Total | 9.00"], now: now), ReceiptNumberParser.date(from: "2026-12-28"))
    }

    /// When the closer look takes too long, the rows are used as recognized.
    func testACloserLookThatTakesTooLongIsSkipped() async throws {
        let pages = try await ReceiptReader.recognize([try testReceipt("23-barbecue-quantity-column")])
        let recognized = pages.flatMap { ReceiptItemTable(lines: $0.lines).rows }
        let skipped = try await ReceiptReader.itemRows(of: pages, within: .zero)
        XCTAssertEqual(skipped, recognized)
        let looked = try await ReceiptReader.itemRows(of: pages, within: .seconds(60))
        XCTAssertEqual(looked.count, recognized.count, "The same rows, with what was missed filled in")
    }

    private func testReceipt(_ name: String) throws -> ReceiptPage {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/test-receipts/\(name).jpg")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), "Missing \(name).jpg")
        return ReceiptPage(image: try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil)), orientation: .up)
    }
}
