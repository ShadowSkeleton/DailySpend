import ImageIO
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

    // MARK: - Which rows are cash

    func testCashRowsNeedWholeWords() {
        XCTAssertEqual(ReceiptDraft.cashRows(in: deliRows), [7, 8], "Cashew Latte isn't cash")
        XCTAssertEqual(ReceiptDraft.cashRows(in: chineseRows), [6, 7])
        XCTAssertEqual(ReceiptDraft.cashRows(in: ["No returns or exchanges 5.00", "Cashmere Scarf 80.00", "Cashier 12.00"]), [])
        XCTAssertEqual(ReceiptDraft.cashRows(in: ["Espèces 20,00 €", "Rendu 3,50 €", "RÜCKGELD 1,20", "Bargeld 10,00",
                                                  "Efectivo 50,00", "Contanti 20,00", "CASH: $20.00", "Amount Tendered 20.00"]),
                       Set(0..<8))
        XCTAssertEqual(ReceiptDraft.cashRows(in: ["現金 200.00", "找續 90.00", "收款 200.00", "找回 12.00"]), Set(0..<4))
    }

    func testRowsThatNameTheTotalAreNotCash() {
        XCTAssertEqual(ReceiptDraft.cashRows(in: ["Total (Cash) 18.51", "Cash Total 18.51", "现金合计 110.60", "Cash Discount -1.00"]), [])
        XCTAssertEqual(ReceiptDraft.cashRows(in: ["Total Tendered 20.00", "Total Change 1.49"]), [0, 1])
        XCTAssertEqual(ReceiptDraft.cashRows(in: ["Oil Change 45.00", "Total 45.00", "Cash 50.00", "Change 5.00"]), [2, 3],
                       "A service that was bought, not change given back")
    }

    func testReceivedIsCashOnlyWhenItIsMoreThanTheAmountDue() {
        XCTAssertEqual(ReceiptDraft.cashRows(in: ["应收 110.60", "实收 200.00", "找零 89.40"]), [1, 2])
        XCTAssertEqual(ReceiptDraft.cashRows(in: ["应收 110.60", "实收 110.60"]), [])
        XCTAssertEqual(ReceiptDraft.cashRows(in: ["应收金额", "实收 200.00", "找零 89.40"]), [1, 2], "The amount due wasn't recognized")
        XCTAssertEqual(ReceiptDraft.cashRows(in: ["现金 200.00", "找零 89.40", "实收 110.60"]), [0, 1], "Here it is what was kept")
    }

    func testAmountsOnTheRowBelowTheirCashLabel() {
        XCTAssertEqual(ReceiptDraft.cashRows(in: ["Total | 18.51", "Cash", "20.00", "Change", "1.49"]), [1, 2, 3, 4])
        // Labels first and amounts later: the first amount is the total.
        XCTAssertFalse(ReceiptDraft.cashRows(in: ["Total", "Cash", "Change", "18.51", "20.00", "1.49"]).contains(3))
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

    func testCashAloneNeverVerifiesATotal() {
        // No total is printed, so nothing on the receipt confirms the cash.
        let rows = ["Coffee | 4.00", "Muffin | 3.00", "Cash | 20.00", "Change | 13.00"]
        let items: [ReceiptDraft.LineItem] = [.init(name: "Coffee", quantity: 1, price: cents(400)),
                                              .init(name: "Muffin", quantity: 1, price: cents(300))]
        let draft = ReceiptDraft(items: items, total: cents(2000), source: .appleIntelligence)
            .grounded(in: rows).reconciled()
        XCTAssertEqual(draft.amountToRecord, cents(700), "Worked out from the items instead")
        XCTAssertFalse(draft.isVerified)

        let onlyCash = ReceiptDraft(total: cents(2000), source: .appleIntelligence)
            .grounded(in: ["Thank you", "Cash | 20.00"]).reconciled()
        XCTAssertNil(onlyCash.amountToRecord)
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
        XCTAssertFalse(exact.isVerified)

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

    func testTotalOnlyReaderReturnsNothingWhenOnlyCashIsLeft() {
        XCTAssertNil(totalOnly(["谢谢惠顾", "应收金额", "现金 | 200.00", "找零 | 89.40"]))
        // A label and its amount as separate fragments on one printed row.
        let fragments: [ReceiptAmountParser.Line] = [
            .init(text: "Thank you", boundingBox: CGRect(x: 0.1, y: 0.40, width: 0.3, height: 0.03)),
            .init(text: "Cash", boundingBox: CGRect(x: 0.1, y: 0.30, width: 0.2, height: 0.03)),
            .init(text: "20.00", boundingBox: CGRect(x: 0.7, y: 0.30, width: 0.2, height: 0.03))
        ]
        XCTAssertNil(ReceiptReader.totalOnly(from: [fragments]))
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
            "19-cafe-exact-cash": 8.44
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
        let start = ContinuousClock.now
        let draft = try await ReceiptReader(modelReading: { try await model.extract(rows: $0) })
            .read([try testReceipt("18-deli-cash-change")])
        XCTAssertEqual(draft.source, .textRecognition)
        XCTAssertEqual(draft.amountToRecord, cents(1851))
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(15))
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
            let parts = Calendar.current.dateComponents([.year, .month, .day], from: result)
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
        XCTAssertEqual(try grounded("2023-02-28", ["Feb 28"], now: january), "2026-2-28")
        XCTAssertEqual(try grounded("2024-02-29", ["Feb 29"], now: january), "2024-2-29")
    }

    func testAPrintedYearIsNeverChanged() throws {
        let now = try XCTUnwrap(ReceiptNumberParser.date(from: "2027-01-05"))
        let april = try XCTUnwrap(ReceiptNumberParser.date(from: "2024-04-26"))
        for row in ["Date: 04/26/2024 | 7:36 PM", "04/26/24", "2024-04-26", "26.04.24", "Apr 26, 2024", "April 26 '24",
                    "26 Apr 24", "2024年4月26日", "24年4月26日"] {
            XCTAssertEqual(ReceiptDraft.groundedDate(april, in: [row, "Total | 18.51"], now: now), april, row)
        }
        // The day the model read isn't on the receipt, so nothing is guessed.
        XCTAssertEqual(ReceiptDraft.groundedDate(april, in: ["Soup | 4.26", "Total | 4.26"], now: now), april)
    }

    private func testReceipt(_ name: String) throws -> ReceiptPage {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/test-receipts/\(name).jpg")
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), "Missing \(name).jpg")
        return ReceiptPage(image: try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil)), orientation: .up)
    }
}
