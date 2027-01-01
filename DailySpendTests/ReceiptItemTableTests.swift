import CoreGraphics
import ImageIO
import UIKit
import XCTest
@testable import DailySpend

/// Add-ons, quantities, and amounts that are found by where they are printed.
final class ReceiptItemTableTests: XCTestCase {
    private typealias Line = ReceiptAmountParser.Line

    private func cents(_ minorUnits: Int64) -> Money { Money(minorUnits: minorUnits) }

    /// Lines as Vision returns them for a receipt 40 characters wide. Each row
    /// is a list of (column, text); a price ends at the right margin.
    private func lines(_ rows: [[(Int, String)]], price: Int = 36) -> [Line] {
        rows.enumerated().flatMap { index, row in
            row.map { column, text in
                let width = text.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2E7F ? 2 : 1) }
                let start = column < 0 ? price - width : column
                return Line(text: text, boundingBox: CGRect(x: 0.1 + 0.02 * CGFloat(start), y: 0.95 - 0.04 * CGFloat(index),
                                                            width: 0.02 * CGFloat(width), height: 0.02))
            }
        }
    }

    // MARK: - Add-ons

    func testIndentedRowsBelongToTheDishAboveThem() {
        let table = ReceiptItemTable(lines: lines([
            [(10, "LUCKY BOWL NOODLES")],
            [(0, "1 Beef Noodle Soup"), (-1, "15.50")],
            [(4, "Extra Noodles"), (-1, "2.50")],
            [(4, "No Cilantro")],
            [(0, "2 Pork Dumplings"), (-1, "21.90")],
            [(0, "Subtotal"), (-1, "39.90")],
            [(4, "Thank you!")]
        ]))
        XCTAssertEqual(table.rows, ["LUCKY BOWL NOODLES", "1 Beef Noodle Soup | 15.50", "+ Extra Noodles | 2.50", "+ No Cilantro",
                                    "2 Pork Dumplings | 21.90", "Subtotal | 39.90", "Thank you!"],
                       "Only rows between the first dish and the subtotal are add-ons")
        XCTAssertEqual(table.missingQuantities, [])
    }

    func testAddOnsAreFoundWithoutLeadingNumbersAndInChinese() {
        XCTAssertEqual(ReceiptItemTable(lines: lines([
            [(0, "Taro Milk Tea"), (-1, "6.50")],
            [(2, "* Less Ice")],
            [(2, "- Boba"), (-1, "0.75")],
            [(0, "Total"), (-1, "7.25")]
        ])).rows, ["Taro Milk Tea | 6.50", "+ * Less Ice", "- Boba | 0.75", "Total | 7.25"], "A printed dash stays as it is")
        XCTAssertEqual(ReceiptItemTable(lines: lines([
            [(0, "红烧牛肉面"), (18, "2"), (24, "28.00"), (-1, "56.00")],
            [(2, "加卤蛋"), (18, "2"), (24, "3.00"), (-1, "6.00")],
            [(0, "酸辣粉"), (18, "1"), (24, "18.00"), (-1, "18.00")],
            [(0, "合计"), (-1, "80.00")]
        ])).rows, ["红烧牛肉面 | 2 | 28.00 | 56.00", "+ 加卤蛋 | 2 | 3.00 | 6.00", "酸辣粉 | 1 | 18.00 | 18.00", "合计 | 80.00"])
    }

    func testRowsThatExplainAPriceAreNotAddOns() {
        let rows = ReceiptItemTable(lines: lines([
            [(0, "WHOLE MILK"), (-1, "4.29")],
            [(0, "GREEK YOGURT")],
            [(2, "3 @ 1.89"), (-1, "5.67")],
            [(0, "BANANAS")],
            [(2, "1.90 lb @ 0.59/lb"), (-1, "1.12")],
            [(0, "Total"), (-1, "11.08")]
        ])).rows
        XCTAssertFalse(rows.contains { $0.hasPrefix("+") }, "\(rows)")
    }

    func testANameThatWrapsKeepsItsPrice() {
        let rows = ReceiptItemTable(lines: lines([
            [(0, "Caesar Salad"), (-1, "12.00")],
            [(0, "Slow Roasted Half")],
            [(2, "Chicken with Herbs"), (-1, "24.00")],
            [(0, "Total"), (-1, "36.00")]
        ])).rows
        XCTAssertEqual(rows[2], "Chicken with Herbs | 24.00", "The first priced row under a dish without a price is its price")
    }

    // MARK: - Quantities

    func testALostQuantityComesFromTheUnitPrice() {
        XCTAssertEqual(ReceiptItemTable(lines: lines([
            [(0, "豌杂面"), (18, "3"), (24, "18.00"), (-1, "54.00")],
            [(0, "抄手"), (18, "1"), (24, "20.00"), (-1, "20.00")],
            [(0, "冰粉"), (24, "8.00"), (-1, "24.00")],
            [(0, "合计"), (-1, "98.00")]
        ])).rows[2], "冰粉 | 3 | 8.00 | 24.00")
    }

    func testALetterInTheQuantityColumnIsANumber() {
        XCTAssertEqual(ReceiptItemTable(lines: lines([
            [(0, "Beef Noodle"), (20, "2"), (-1, "40.00")],
            [(0, "Wonton Soup"), (20, "1"), (-1, "8.95")],
            [(0, "Egg Tart"), (20, "З"), (-1, "9.75")],
            [(0, "Rice"), (19, "5kg"), (-1, "9.00")],
            [(0, "Total"), (-1, "67.70")]
        ])).rows.dropFirst(2), ["Egg Tart | 3 | 9.75", "Rice | 5kg | 9.00", "Total | 67.70"])
        XCTAssertEqual(ReceiptItemTable(lines: lines([
            [(0, "2 Ramen"), (-1, "30.00")], [(0, "l Gyoza"), (-1, "8.50")], [(0, "3 Karaage"), (-1, "28.50")], [(0, "Total"), (-1, "67.00")]
        ])).rows[1], "1 Gyoza | 8.50")
    }

    func testAPricedRowLevelWithTheNamesIsLeftForThePhoto() throws {
        var table = ReceiptItemTable(lines: lines([
            [(0, "2"), (4, "Tonkotsu Ramen"), (-1, "31.00")],
            [(6, "Extra Chashu"), (-1, "6.00")],
            [(4, "Karaage"), (-1, "28.50")],
            [(0, "1"), (4, "Gyoza"), (-1, "8.50")],
            [(0, "Total"), (-1, "74.00")]
        ]))
        XCTAssertEqual(table.rows[2], "Karaage | 28.50", "It could be a dish whose number was lost, or an add-on")
        let missing = try XCTUnwrap(table.missingQuantities.first { $0.mayBeAddOn })
        XCTAssertEqual(missing.row, 2)
        XCTAssertLessThan(missing.area.maxX, 0.18, "Left of the name")
        var addOn = table
        table.setQuantity(3, for: missing)
        XCTAssertEqual(table.rows[2], "3 | Karaage | 28.50")
        addOn.setAddOn(missing)
        XCTAssertEqual(addOn.rows[2], "+ Karaage | 28.50")
    }

    func testPrintedQuantitiesNeedNoGuessing() {
        func quantity(_ name: String, _ row: String) -> Int? { ReceiptDraft.printedQuantity(of: name, in: row) }
        XCTAssertEqual(quantity("Beef Noodle", "2x Beef Noodle | $40.00"), 2)
        XCTAssertEqual(quantity("Karaage", "3 | Karaage | 28.50"), 3)
        XCTAssertEqual(quantity("Oat Milk Latte", "Oat Milk Latte × 2 | $12.50"), 2)
        XCTAssertEqual(quantity("鱼香肉丝", "鱼香肉丝 | ×1 | 36.00"), 1)
        XCTAssertEqual(quantity("AVOCADO", "AVOCADO | 2 @ 1.29 | 2.58"), 2)
        XCTAssertEqual(quantity("冰粉", "冰粉 | 8.00 | 24.00"), 3)
        XCTAssertEqual(quantity("Drip Coffee", "Drip Coffee | 3 | 9.75"), 3)
        // Numbers that say something else.
        XCTAssertNil(quantity("7 Up", "7 Up | 2.50"))
        XCTAssertNil(quantity("BANANAS", "BANANAS | 4011 | 1.29"))
        XCTAssertNil(quantity("Chicken Bao Buns (2)", "Chicken Bao Buns (2) | 7.50"))
        XCTAssertNil(quantity("Ribeye", "12 oz Ribeye | 38.00"))
        XCTAssertNil(quantity("香蕉", "香蕉 | 2kg | 5.00 | 10.00"))
        XCTAssertNil(quantity("Gyoza", "Gyoza | 8.50"))
    }

    // MARK: - After the model answers

    private func reading(_ items: [(String, Int, Int64)], subtotal: Int64? = nil, total: Int64) -> ReceiptDraft {
        ReceiptDraft(items: items.map { .init(name: $0.0, quantity: $0.1, price: cents($0.2)) },
                     subtotal: subtotal.map(cents), total: cents(total), source: .appleIntelligence)
    }

    private func summary(_ draft: ReceiptDraft) -> [String] { draft.items.map { "\($0.quantity) \($0.name) \($0.price.minorUnits)" } }

    func testAddOnsListedAsDishesJoinTheirDish() {
        let rows = ["1 Beef Noodle Soup | 15.50", "+ Extra Noodles | 2.50", "+ No Cilantro", "2 Pork Dumplings | 21.90",
                    "Subtotal | 39.90", "Tax | 3.54", "Total | 43.44"]
        let draft = reading([("Beef Noodle Soup", 1, 1550), ("Extra Noodles", 1, 250), ("No Cilantro", 1, 2190), ("Pork Dumplings", 2, 2190)],
                            subtotal: 3990, total: 4344).grounded(in: rows)
        XCTAssertEqual(summary(draft), ["1 Beef Noodle Soup 1800", "2 Pork Dumplings 2190"])
    }

    func testAddOnsAlreadyInThePriceAreNotAddedAgain() {
        let rows = ["1 Turkey Club | 16.50", "+ Add Avocado (+1.50)", "2 Lemonade | 9.00", "Total | 25.50"]
        let draft = reading([("Turkey Club", 1, 1650), ("Lemonade", 2, 900)], total: 2550).grounded(in: rows)
        XCTAssertEqual(summary(draft), ["1 Turkey Club 1650", "2 Lemonade 900"], "Without a subtotal, the total decides")
    }

    func testAQuantityThatIsNotPrintedIsNotBelieved() {
        let rows = ["麻婆豆腐 | 1 | 22.00", "西红柿鸡蛋汤 | 60.00", "EGGS LARGE 12CT | 3.89", "Pho Tai", "2 @ 15.95 | 31.90", "合计 | 117.79"]
        let draft = reading([("麻婆豆腐", 1, 2200), ("西红柿鸡蛋汤", 60, 6000), ("EGGS LARGE 12CT", 3, 389), ("Pho Tai", 2, 3190)], total: 11779)
            .grounded(in: rows)
        XCTAssertEqual(draft.items.map(\.quantity), [1, 1, 1, 2])
    }

    func testARowThatOnlyCountsTheDishAboveIsNotADish() {
        let rows = ["Butter 250g | 2,29", "Kaffee 500g | 12,98", "2 Stk x 6,49", "Gouda | 3,99", "SUMME | 19,26"]
        let draft = reading([("Butter 250g", 1, 229), ("Kaffee 500g", 1, 1298), ("2 Stk", 2, 649), ("Gouda", 1, 399)], total: 1926)
            .grounded(in: rows)
        XCTAssertEqual(summary(draft), ["1 Butter 250g 229", "2 Kaffee 500g 1298", "1 Gouda 399"])
        XCTAssertNil(ReceiptDraft.quantityRow("2 Stk x 6,49", explaining: "Gouda | 3,99"), "Only when it is exactly the amount above")
    }

    // MARK: - Tilted photos

    func testPricesOnATiltedPhotoGoBackToTheirNames() {
        // Short names have no measurable baseline, so only the leaning price
        // column shows the tilt.
        let size = CGSize(width: 1000, height: 1400), tilt: CGFloat = 0.032
        let flat = lines([[(0, "雲吞麵"), (-1, "48.00")], [(0, "星洲炒米"), (-1, "58.00")], [(0, "西多士"), (-1, "32.00")],
                          [(0, "乾炒牛河"), (-1, "62.00")], [(0, "總計"), (-1, "200.00")]])
        let tilted = ReceiptSkew.straighten(flat, angle: -tilt, imageSize: size)
        XCTAssertGreaterThan(ReceiptTextLayout.rows(from: tilted).count, 5, "Prices drift onto their own rows")
        let angle = ReceiptSkew.angle(aligning: tilted, from: 0, imageSize: size)
        XCTAssertEqual(angle, tilt, accuracy: 0.006)
        XCTAssertEqual(ReceiptTextLayout.rows(from: ReceiptSkew.straighten(tilted, angle: angle, imageSize: size)),
                       ["雲吞麵 | 48.00", "星洲炒米 | 58.00", "西多士 | 32.00", "乾炒牛河 | 62.00", "總計 | 200.00"])
        XCTAssertEqual(ReceiptSkew.angle(aligning: flat, from: 0, imageSize: size), 0, "A straight photo isn't touched")
    }

    /// Barcodes are printed alone on their rows. They aren't prices, and an
    /// angle that puts one beside each price moves every price to the wrong
    /// name, the total included.
    func testBarcodesDoNotTiltAPhoto() {
        let size = CGSize(width: 755, height: 1033)
        let rows = lines([[(0, "008814494417")], [(2, "PAINT ROLLER KIT"), (-1, "14.49 T")], [(0, "00886994417")], [(2, "LED BULB 60W"), (-1, "6.99 T")],
                          [(0, "008818994417")], [(2, "CLAW HAMMER"), (-1, "18.99 T")], [(1, "SUBTOTAL"), (-1, "40.47")], [(1, "SALES TAX 7.0%"), (-1, "2.83")],
                          [(1, "TOTAL"), (-1, "$43.30")], [(1, "CASH"), (-1, "50.00")], [(1, "CHANGE DUE"), (-1, "6.70")]])
        let angle = ReceiptSkew.angle(aligning: rows, from: 0, imageSize: size)
        XCTAssertTrue(ReceiptTextLayout.rows(from: ReceiptSkew.straighten(rows, angle: angle, imageSize: size)).contains("TOTAL | $43.30"), "Turned by \(angle)")
    }

    // MARK: - Prices without cents

    func testWholePricesGetTheirCents() {
        func rows(_ page: [[(Int, String)]]) -> [String] { ReceiptTextLayout.rows(from: ReceiptTextLayout.addingCents(to: lines(page))) }
        XCTAssertEqual(rows([[(0, "取餐号 118")], [(0, "桂花乌龙"), (18, "x2"), (-1, "¥32")], [(2, "加椰果"), (-1, "·4")], [(0, "满减"), (-1, "-¥8")],
                             [(0, "配送费"), (-1, "¥4.5")], [(0, "合计"), (-1, "¥32.5")]]),
                       ["取餐号 118", "桂花乌龙 | x2 | ¥32.00", "加椰果 | ¥4.00", "满减 | -¥8.00", "配送费 | ¥4.50", "合计 | ¥32.50"])
        // "208元" is often recognized as "2087"; the dishes add up to 208.
        XCTAssertEqual(rows([[(0, "拿铁"), (18, "x1"), (-1, "28")], [(0, "美式"), (18, "x5"), (-1, "110")], [(0, "蛋糕"), (18, "x2"), (-1, "70")], [(0, "合计"), (-1, "2087")]]).last,
                       "合计 | 208.00")
        // A page with any cents, or whose last column isn't prices, stays.
        let withCents = [[(0, "Ramen"), (-1, "15.50")], [(0, "Table"), (-1, "7")], [(0, "Guests"), (-1, "4")], [(0, "Total"), (-1, "15.50")]]
        XCTAssertEqual(rows(withCents), ["Ramen | 15.50", "Table | 7", "Guests | 4", "Total | 15.50"])
        XCTAssertEqual(rows([[(0, "Adults"), (-1, "2")], [(0, "Children"), (-1, "3")], [(0, "Tables"), (-1, "1")], [(0, "Total"), (-1, "9")]]).last, "Total | 9")
    }

    // MARK: - Names above their prices

    func testANameAboveItsPriceRowBecomesOneRow() {
        XCTAssertEqual(ReceiptItemTable(lines: lines([
            [(0, "数量"), (12, "单价"), (24, "金额")],
            [(0, "维生素C片")], [(0, "1"), (12, "15.80"), (24, "15.80")],
            [(0, "创可贴")], [(12, "6.90"), (24, "20.70")],
            [(0, "总金额"), (24, "36.50")]
        ])).rows, ["数量 | 单价 | 金额", "维生素C片 | 1 | 15.80 | 15.80", "创可贴 | 3 | 6.90 | 20.70", "总金额 | 36.50"], "20.70 is 3 times 6.90")
        XCTAssertEqual(ReceiptItemTable(lines: lines([
            [(0, "洗衣液")], [(2, "2 × 39.90"), (-1, "79.80")], [(0, "实付"), (-1, "79.80")]
        ])).rows, ["洗衣液 | 2 × 39.90 | 79.80", "实付 | 79.80"])
        // A dish that begins with a number isn't a price row.
        XCTAssertEqual(ReceiptItemTable(lines: lines([
            [(0, "19-May-26")], [(0, "1x Sparkling Water"), (-1, "$4.50")], [(2, "no ice")], [(0, "2x Bread Pudding"), (-1, "$17.00")], [(0, "Total"), (-1, "$21.50")]
        ])).rows, ["19-May-26", "1x Sparkling Water | $4.50", "+ no ice", "2x Bread Pudding | $17.00", "Total | $21.50"])
        XCTAssertTrue(ReceiptItemTable.describesPrice("2 Stk x 6,49") && ReceiptItemTable.describesPrice("($20.00 ea.)"))
        XCTAssertFalse(ReceiptItemTable.describesPrice("2 Lobster Roll | 57.00") || ReceiptItemTable.describesPrice("AVOCADO | 2 @ 1.29 | 2.58"))
    }

    // MARK: - Lost prices

    func testLostPricesAreLookedForWhereTheOthersArePrinted() {
        func missing(_ page: [[(Int, String)]]) -> [CGFloat] { ReceiptItemTable.missingPrices(in: lines(page)).map { ((0.95 - $0.name.minY) / 0.04).rounded() } }
        XCTAssertEqual(missing([
            [(0, "Table 7")], [(0, "1 Sparkling Water"), (-1, "4.50")], [(0, "1 Chicken Wings"), (-1, "14.2šî")], [(0, "2 Lobster Roll"), (-1, "57.00")],
            [(0, "1 Bread Pudding")], [(0, "Total"), (-1, "84.25")]
        ]), [0, 2, 4], "Row 0 is blank there; only the photo can tell")
        XCTAssertEqual(missing([
            [(0, "Gouda"), (-1, "7,98")], [(0, "2 Stk x 3,99")], [(0, "Butter"), (-1, "2,29")], [(0, "Milch"), (-1, "1,19")], [(0, "SUMME"), (-1, "11,46")]
        ]), [], "The row above has the amount of 2 Stk")
        // Whole prices are lost more often, sometimes all but the total. An
        // amount with three decimals isn't a price.
        XCTAssertEqual(missing([
            [(0, "桂花乌龙"), (18, "x2"), (-1, "てと夫")], [(2, "加椰果")], [(0, "芋泥鲜奶"), (18, "x1"), (-1, "T乙夫")], [(0, "合计"), (-1, "¥57.00")], [(0, "实付"), (-1, "¥57.00")]
        ]), [0, 1, 2])
        XCTAssertEqual(missing([
            [(0, "Gallons"), (-1, "5.782")], [(0, "Fuel Sale"), (-1, "$20.00")], [(0, "TOTAL SALE"), (-1, "$20.00")]
        ]), [])
    }

    // MARK: - What the receipt proves

    func testTheAmountAfterAPrintedDiscountIsDue() {
        let rows = ["娃娃菜 | 1 | 14.00", "鸭血 | 3 | 96.00", "茶位费 | 4 | 16.00", "消费合计 | ¥126.00", "会员折扣 | -¥13.20", "应付金额 | ¥112.80"]
        var draft = reading([("娃娃菜", 1, 1400), ("鸭血", 3, 9600)], total: 12600)
        draft.tax = cents(1600)
        draft.tip = cents(1600)
        let checked = draft.grounded(in: rows).reconciled()
        XCTAssertEqual(checked.total, cents(11280), "126.00 less 13.20 is the 112.80 printed as due")
        XCTAssertEqual(checked.discount, cents(1320))
        XCTAssertEqual(checked.tax, cents(1600), "A charge for tea is a fee")
        XCTAssertNil(checked.tip, "16.00 is printed once, so it can't be the tip too")
        // Savings that are already in the total prove nothing.
        XCTAssertNil(ReceiptCash(rows: ["TOTAL | 50.00", "You saved: discount | 5.00", "Balance due | 50.00"]).due(afterDiscountFrom: cents(5000)))
    }

    func testGallonsAreNotThousands() {
        let rows = ["Regular Unleaded", "Gallons | 13.388", "Price/Gal | $3.459", "Fuel Sale | $46.31", "TOTAL SALE | $46.31"]
        let draft = reading([("Regular Unleaded", 13, 1_338_800)], total: 4631).grounded(in: rows).reconciled()
        XCTAssertEqual(summary(draft), ["1 Regular Unleaded 4631"])
    }

    func testASubtotalThatIsNotPrintedDoesNotShrinkASplit() {
        let rows = ["维生素C片 | 1 | 15.80 | 15.80", "碘伏消毒液 | 2 | 8.50 | 17.00", "总金额 | 32.80"]
        let draft = reading([("维生素C片", 1, 1580), ("碘伏消毒液", 2, 1700)], subtotal: 2430, total: 3280).grounded(in: rows).reconciled()
        XCTAssertNil(draft.subtotal)
        XCTAssertEqual(draft.itemsForSplit().map(\.price.minorUnits), [1580, 850, 850], "Two of a dish become two entries at the printed price")
    }

    func testQuantitiesInBracketsNeedAOne() {
        XCTAssertEqual(ReceiptDraft.quantitiesInBrackets(["Granola Bowl (1) | 11.50", "+ Honey | 1.00", "Cold Brew (2) | 11.00", "Subtotal | 23.50"]), [0: 1, 2: 2])
        XCTAssertEqual(ReceiptDraft.quantitiesInBrackets(["Pork Dumplings (6) | 10.95", "Spicy Wontons (6) | 9.50", "Total | 20.45"]), [:], "Portions")
        XCTAssertEqual(ReceiptDraft.quantitiesInBrackets(["Granola Bowl (1) | 11.50", "Dumplings | 9.00", "Total | 20.50"]), [:])
    }

    /// A price the model garbles costs neither the dish nor its quantity.
    func testADishWithoutAReadablePriceKeepsItsRow() {
        let rows = ["矿泉水 550ml | 2.00 × 3 | 6.00", "抽纸3包 | 2 x 15.90 | 31.80", "应收金额 | 37.80"]
        let draft = reading([("矿泉水 550ml", 3, 0), ("抽纸 3包", 1, 3180), ("件数：4", 1, 0)], total: 3780).grounded(in: rows).reconciled()
        XCTAssertEqual(draft.items.map(\.quantity), [3, 2])
        XCTAssertEqual(draft.items.map(\.price.minorUnits), [600, 3180])
    }

    /// Packing and delivery fees and money off are printed between the dishes
    /// and the total. They count when they lead to it exactly.
    func testFeesAndMoneyOffExplainTheTotal() {
        let rows = ["宫保鸡丁饭 | x2 | 56.00", "酸辣土豆丝 | x1 | 18.00", "打包费 | 4.00", "配送费 | 5.00", "满减优惠 | -12.00", "实付 | 71.00"]
        let dishes: [(String, Int, Int64)] = [("宫保鸡丁饭", 2, 5600), ("酸辣土豆丝", 1, 1800)]
        let draft = reading(dishes, subtotal: 6900, total: 7100).grounded(in: rows).reconciled()
        XCTAssertTrue(draft.isVerified)
        XCTAssertEqual(draft.taxForSplit, cents(900))
        XCTAssertEqual(draft.discountSpreadAcrossItems, cents(1200))
        XCTAssertEqual(draft.itemsForSplit().reduce(.zero) { $0 + $1.price } + cents(900), cents(7100), "The shares add up to what was paid")
        // One cent off proves nothing, and neither does a row that may be a dish.
        for (row, replacement) in [(3, "配送费 | 5.01"), (3, "米饭 | 5.00")] {
            var other = rows
            other[row] = replacement
            XCTAssertNil(reading(dishes, total: 7100).grounded(in: other).tax)
        }
    }

    /// 消费合计 contains 费, the character for a fee, but is a total. And the
    /// model may copy the total into the subtotal.
    func testATotalIsNotAFee() {
        let rows = ["王老吉 | 2份 | ¥16.00", "娃娃菜 | 3份 | ¥42.00", "茶位费 | 4位 | ¥16.00", "消费合计 | ¥74.00", "会员折扣 | -¥12.24", "应付金额 | ¥61.76"]
        let draft = reading([("王老吉", 2, 1600), ("娃娃菜", 3, 4200)], subtotal: 6176, total: 6176).grounded(in: rows).reconciled()
        XCTAssertEqual(draft.tax, cents(1600))
        XCTAssertEqual(draft.discount, cents(1224))
        XCTAssertTrue(draft.isVerified)
    }

    func testAnAmountThatIsAlsoTheTotalIsNotADiscount() {
        var draft = reading([("Regular Unleaded", 1, 5009)], total: 5009)
        draft.discount = cents(5009)
        XCTAssertNil(draft.grounded(in: ["Regular Unleaded", "Gallons | 14.480", "Fuel Sale | $50.09", "TOTAL SALE | $50.09"]).discount)
    }

    func testTwoTaxesAreBothTax() {
        let rows = ["1x Shrimp Scampi | $24.75", "2x Fish Tacos | $31.50", "Sub-Total | $56.25", "GST 5% | $2.81", "PST 7% | $3.94", "AMOUNT DUE | $63.00", "Gratuity", "-11111"]
        var draft = reading([("Shrimp Scampi", 1, 2475), ("Fish Tacos", 2, 3150)], subtotal: 5625, total: 6300)
        draft.tax = cents(281)
        draft.tip = cents(1_111_100)
        let checked = draft.grounded(in: rows).reconciled()
        XCTAssertEqual(checked.tax, cents(675))
        XCTAssertNil(checked.tip, "A scribble isn't a tip")
        XCTAssertTrue(checked.isVerified)
    }

    func testTaxInsideThePricesIsNotAddedToTheTotal() {
        let rows = ["Butter 250g | 2,29 A", "Vollmilch 1L | 1,19 A", "SUMME | 3,48", "Geg. Girocard | 3,48", "Steuer A 7% | 0,23"]
        var draft = reading([("Butter 250g", 1, 229), ("Vollmilch 1L", 1, 119)], subtotal: 348, total: 371)
        draft.tax = cents(23)
        XCTAssertEqual(draft.grounded(in: rows).reconciled().total, cents(348))
        // Only the subtotal is 20.00 here; the total's own row was lost.
        var tavern = reading([("Fish Tacos", 1, 2000)], subtotal: 2000, total: 2178)
        tavern.tax = cents(178)
        XCTAssertEqual(tavern.grounded(in: ["Fish Tacos | 20.00", "Subtotal | 20.00", "Tax | 1.78"]).reconciled().total, cents(2178))
    }

    /// The dishes match two rows here, but neither says what was paid.
    func testTwoRowsThatMatchTheDishesAreNotAPayment() {
        func read(_ rows: [String], total: Int64, tax: Int64) -> ReceiptDraft {
            var draft = reading([(String(rows[0].prefix { $0 != "|" }).trimmingCharacters(in: .whitespaces), 1, total > 4000 ? 4500 : 2000)], total: total)
            draft.tax = cents(tax)
            return draft.grounded(in: rows).reconciled()
        }
        for (first, second) in [("FOOD", "SUBTOTAL"), ("MERCHANDISE", "TAXABLE")] {
            let lost = read(["Fish Tacos | 20.00", "\(first) | 20.00", "\(second) | 20.00", "TAX | 1.78", "TOTAL"], total: 2178, tax: 178)
            XCTAssertEqual(lost.total, cents(2178), first)
            XCTAssertFalse(lost.isVerified, first)
        }
        // The model took the total before tax.
        let early = read(["Burger | 45.00", "FOOD | 45.00", "TOTAL | 45.00", "TAX | 4.00", "GRAND TOTAL | 49.00"], total: 4500, tax: 400)
        XCTAssertFalse(early.isVerified)
    }

    /// Tax printed below the total is inside the prices, so it isn't missing
    /// from the dishes.
    func testAddOnsKeepTheirPriceWhenTaxIsPrintedBelowTheTotal() {
        let rows = ["1 Apfelstrudel | 7,40", "+ mit Sahne | 1,75", "2 Schnitzel | 42,00", "+ extra Sauce | 1,50", "TOTAL TTC | 52,65", "MwSt 7% | 3,44"]
        var draft = reading([("Apfelstrudel", 1, 740), ("Schnitzel", 2, 4200)], total: 5265)
        draft.tax = cents(344)
        let checked = draft.grounded(in: rows).reconciled()
        XCTAssertEqual(checked.items.map(\.price.minorUnits), [915, 4350])
        XCTAssertEqual(checked.total, cents(5265))
        // "No tax" isn't tax below the total.
        var free = reading([("Beef Noodle", 1, 3800), ("Milk Tea", 1, 1900)], subtotal: 5700, total: 5700)
        free.tax = .zero
        XCTAssertNil(free.grounded(in: ["Beef Noodle | 38.00", "Milk Tea | 19.00", "合计 | 57.00", "微信支付 | 57.00"]).subtotal)
    }

    /// The add-on is in the dish's price; what follows still explains the total.
    func testAnAddOnOnTheLastDishDoesNotHideWhatFollows() {
        func read(_ last: String, total: Int64) -> ReceiptDraft {
            reading([("担担面", 1, 1600), ("红油抄手", 2, 3600)], total: total)
                .grounded(in: ["担担面 | x1 | 16.00", "红油抄手 | x2 | 36.00", "+ 加煎蛋 | 3.00", last, "实付 | \(total / 100).00"]).reconciled()
        }
        let reduced = read("满减优惠 | -12.00", total: 4300)
        XCTAssertEqual(reduced.items.map(\.price.minorUnits), [1600, 3900])
        XCTAssertEqual(reduced.discount, cents(1200))
        XCTAssertTrue(reduced.isVerified)
        let delivered = read("配送费 | 5.00", total: 6000)
        XCTAssertEqual(delivered.items.map(\.price.minorUnits), [1600, 3900])
        XCTAssertEqual(delivered.tax, cents(500))
        XCTAssertTrue(delivered.isVerified)
        // An add-on and a discount of the same amount don't cancel out.
        let same = reading([("Ramen", 1, 1500)], total: 1500)
            .grounded(in: ["1 Ramen | 15.00", "+ Extra Egg | 2.00", "Discount | -2.00", "Total | 15.00"]).reconciled()
        XCTAssertEqual(same.items.map(\.price.minorUnits), [1700])
        XCTAssertEqual(same.discount, cents(200))
    }

    /// "22.12" at the start of 22.12.2026 was read as a price, which made the
    /// date a dish and every dish under it an add-on.
    func testADateIsNotAPrice() {
        XCTAssertEqual(ReceiptDraft.amounts(in: "Rechnung 22.12.2026"), [])
        XCTAssertEqual(ReceiptDraft.amounts(in: "22.12.26 18:04"), [])
        XCTAssertEqual(ReceiptDraft.amounts(in: "Summe 1.234,50"), [cents(123450)])
        let rows = ReceiptItemTable(lines: lines([[(0, "Rechnung 22.12.2026")], [(3, "Pils"), (-1, "4,50")], [(3, "Schnitzel"), (-1, "14,90")],
                                                  [(0, "Summe"), (-1, "19,40")]])).rows
        XCTAssertEqual(rows.filter(ReceiptItemTable.isMarkedAddOn), [])
        XCTAssertEqual(summary(reading([("Pils", 1, 450), ("Schnitzel", 1, 1490)], total: 1940).grounded(in: rows)), ["1 Pils 450", "1 Schnitzel 1490"])
    }

    func testFeesWithOtherNamesAreFees() {
        for fee in ["Packaging", "Kitchen Appreciation", "餐盒", "打包盒"] {
            let rows = ReceiptItemTable(lines: lines([[(0, "Pad Thai"), (-1, "14.00")], [(0, "Spring Rolls"), (-1, "7.00")], [(6, fee), (-1, "1.00")],
                                                      [(6, "Total"), (-1, "22.00")]])).rows
            let draft = reading([("Pad Thai", 1, 1400), ("Spring Rolls", 1, 700)], total: 2200).grounded(in: rows).reconciled()
            XCTAssertEqual(draft.items.map(\.price.minorUnits), [1400, 700], fee)
            XCTAssertEqual(draft.tax, cents(100), fee)
        }
        // 储值 is a prepaid balance, but 储值优惠 is money off for having one,
        // and 优惠套餐 is a set meal.
        XCTAssertTrue(ReceiptDraft.isPrepayment("储值卡抵扣 | -50.00"))
        XCTAssertFalse(ReceiptDraft.isPrepayment("储值优惠 | -5.40"))
        XCTAssertFalse(ReceiptDraft.isCharge("优惠套餐 | 38.00"))
        XCTAssertTrue(ReceiptDraft.isCharge("会员优惠 | 5.00"))
    }

    /// "23 Pad Thai" is dish 23, not 23 portions, and then "5" isn't five.
    func testMenuNumbersAreNotQuantities() {
        let rows = ["23 Pad Thai | 14.00", "5 Green Curry | 15.00", "Total | 29.00"]
        XCTAssertEqual(summary(reading([("Pad Thai", 1, 1400), ("Green Curry", 1, 1500)], total: 2900).grounded(in: rows)),
                       ["1 Pad Thai 1400", "1 Green Curry 1500"])
        // Six for 15.00 are 2.50 each, and three may be an offer.
        XCTAssertEqual(summary(reading([("Oysters", 1, 1500), ("Tacos", 1, 1000)], total: 2500).grounded(in: ["6 Oysters | 15.00", "3 Tacos | 10.00", "Total | 25.00"])),
                       ["6 Oysters 1500", "3 Tacos 1000"])
    }

    func testTheModelsQuantityIsKeptWhenTheRowShowsIt() {
        XCTAssertEqual(summary(reading([("Margherita", 1, 950), ("Cola", 2, 600), ("Garlic Bread", 4, 1400)], total: 2950)
            .grounded(in: ["01 Margherita | 9.50", "02 Cola | 6.00", "04 Garlic Bread | 14.00", "Total | 29.50"])),
                       ["1 Margherita 950", "2 Cola 600", "4 Garlic Bread 1400"])
        XCTAssertEqual(summary(reading([("Bagel", 3, 285), ("Coffee", 1, 250)], total: 535)
            .grounded(in: ["Bagel 0.95 | 2.85", "Coffee | 2.50", "Total | 5.35"])), ["3 Bagel 285", "1 Coffee 250"])
    }

    /// Fees and money off belong to the whole bill, however far to the right
    /// they are printed. They were added to the last dish.
    func testFeesSetToTheRightAreNotAddOns() {
        func read(_ page: [[(Int, String)]], _ items: [(String, Int, Int64)], total: Int64) -> ReceiptDraft {
            reading(items, total: total).grounded(in: ReceiptItemTable(lines: lines(page)).rows).reconciled()
        }
        let takeout = read([[(0, "Pad Thai"), (-1, "14.00")], [(0, "Spring Rolls"), (-1, "7.00")], [(8, "Delivery Fee"), (-1, "3.99")],
                            [(8, "Bag Fee"), (-1, "0.10")], [(8, "Total"), (-1, "25.09")]],
                           [("Pad Thai", 1, 1400), ("Spring Rolls", 1, 700)], total: 2509)
        XCTAssertEqual(takeout.items.map(\.price.minorUnits), [1400, 700])
        XCTAssertEqual(takeout.tax, cents(409))
        XCTAssertTrue(takeout.isVerified)

        let noodles = read([[(0, "雲吞麵"), (-1, "48.00")], [(0, "乾炒牛河"), (-1, "62.00")], [(6, "加一服務費"), (-1, "11.00")], [(6, "總計"), (-1, "121.00")]],
                           [("雲吞麵", 1, 4800), ("乾炒牛河", 1, 6200)], total: 12100)
        XCTAssertEqual(noodles.items.map(\.price.minorUnits), [4800, 6200])
        XCTAssertEqual(noodles.tip, cents(1100))

        // "免费" means free, and a bottle deposit belongs to its drink.
        XCTAssertFalse(ReceiptDraft.isCharge("免费加面 | 2.00"))
        XCTAssertFalse(ReceiptDraft.isCharge("Bottle Deposit | 0.10"))
        XCTAssertTrue(ReceiptDraft.isCharge("打包费 | 2.00"))
    }

    /// A coupon under its item is money off, not something added to it.
    func testMoneyOffUnderAnItemStaysMoneyOff() {
        let rows = ReceiptItemTable(lines: lines([
            [(0, "CHEERIOS"), (-1, "4.99")], [(2, "MFR COUPON"), (-1, "-1.00")], [(0, "MILK"), (-1, "3.49")],
            [(0, "SUBTOTAL"), (-1, "7.48")], [(0, "TAX"), (-1, "0.30")], [(0, "TOTAL"), (-1, "7.78")]])).rows
        XCTAssertEqual(rows[1], "MFR COUPON | -1.00")
        var draft = reading([("CHEERIOS", 1, 499), ("MFR COUPON", 1, -100), ("MILK", 1, 349)], subtotal: 748, total: 778)
        draft.tax = cents(30)
        let checked = draft.grounded(in: rows).reconciled()
        XCTAssertEqual(checked.discount, cents(100))
        XCTAssertTrue(checked.isVerified)
    }

    /// The letter of a tax group, or a star, isn't part of a name, and an item
    /// with its own number is never an add-on.
    func testMarksInTheLeftMarginDoNotMakeAddOns() {
        XCTAssertEqual(ReceiptItemTable(lines: lines([
            [(0, "E 96716 ORG SPINACH"), (-1, "4.49")], [(2, "512515 TIDE PODS"), (-1, "22.99 A")], [(2, "649219 PAPER TOWEL"), (-1, "19.99 A")],
            [(2, "SUBTOTAL"), (-1, "47.47")]])).rows.filter(ReceiptItemTable.isMarkedAddOn), [])
        XCTAssertEqual(ReceiptItemTable(lines: lines([
            [(0, "* MILK"), (-1, "3.49")], [(2, "BREAD"), (-1, "2.99")], [(2, "EGGS"), (-1, "4.19")], [(0, "TOTAL"), (-1, "10.67")]])).rows
            .filter(ReceiptItemTable.isMarkedAddOn), [])
    }

    /// Where only "2" and more are printed, a dish without a number is one.
    func testADishWithoutANumberIsNotAnAddOnWhenOnesAreNotPrinted() {
        let page: [[(Int, String)]] = [[(0, "2"), (3, "Ramen"), (-1, "30.00")], [(3, "Gyoza"), (-1, "8.50")], [(3, "Karaage"), (-1, "9.50")],
                                       [(0, "3"), (3, "Beer"), (-1, "18.00")], [(0, "Total"), (-1, "66.00")]]
        XCTAssertFalse(ReceiptItemTable(lines: lines(page)).missingQuantities.contains(where: \.mayBeAddOn))
        XCTAssertEqual(closerLook(printed: page, recognized: page).filter(ReceiptItemTable.isMarkedAddOn), [])
    }

    func testAddOnsCountWhenThereIsMoneyOff() {
        let chinese = ["红油抄手 | x2 | 36.00", "+ 加煎蛋 | 3.00", "担担面 | x1 | 16.00", "满减优惠 | -12.00", "实付 | 43.00"]
        let draft = reading([("红油抄手", 2, 3600), ("担担面", 1, 1600)], total: 4300).grounded(in: chinese).reconciled()
        XCTAssertEqual(draft.items.map(\.price.minorUnits), [3900, 1600])
        XCTAssertEqual(draft.discount, cents(1200))
        XCTAssertTrue(draft.isVerified)
    }

    /// Add-ons are looked for above the first total, whatever it is called.
    func testAddOnsAreFoundAboveATotalInOtherLanguages() {
        for total in ["SUMME EUR", "TOTALE", "NET À PAYER", "Gesamtbetrag", "TOTAL"] {
            let page: [[(Int, String)]] = [[(0, "2 x Milchkaffee"), (-1, "7,60")], [(0, "1 x Apfelkuchen"), (-1, "3,40")],
                                           [(4, "mit Sahne"), (-1, "0,50")], [(0, total), (-1, "11,50")]]
            XCTAssertEqual(closerLook(printed: page, recognized: page)[2], "+ mit Sahne | 0,50", total)
        }
    }

    /// A total that can't be read isn't replaced by another amount that
    /// happens to match the items, and says so.
    func testAnotherAmountDoesNotStandInForALostTotal() {
        for (rows, items, subtotal, tax) in [
            (["DRILL BIT SET | 34.97", "TAXABLE | 34.97", "SALES TAX 8.875% | 3.10", "TOTAL"], [("DRILL BIT SET", 1, Int64(3497))], Int64(3497), Int64(310)),
            (["COFFEE BEANS | 20.00", "SUBTTL | 20.00", "TAX | 1.78", "TOTAL"], [("COFFEE BEANS", 1, 2000)], 2000, 178),
            (["Fish Tacos | 20.00", "Horchata | 4.00", "Subtota1 | 24.00", "Tax | 2.13", "Total"], [("Fish Tacos", 1, 2000), ("Horchata", 1, 400)], 2400, 213),
            (["Poutine | 20.00", "SOUS-TOTAL | 20.00", "TPS | 1.00", "TVQ | 2.00", "TOTAL"], [("Poutine", 1, 2000)], 2000, 300)
        ] {
            var draft = reading(items, subtotal: subtotal, total: subtotal + tax)
            draft.tax = cents(tax)
            let checked = draft.grounded(in: rows).reconciled()
            XCTAssertEqual(checked.total, cents(subtotal + tax), rows[1])
            XCTAssertFalse(checked.isVerified, rows[1])
        }
        // The model chose the first of two totals.
        var burger = reading([("Burger", 1, 4500)], total: 4500)
        burger.tax = cents(400)
        XCTAssertFalse(burger.grounded(in: ["Burger | 45.00", "Total | 45.00", "Tax | 4.00", "Grand Total | 49.00"]).reconciled().isVerified)
        // A tip or money off below a total means it isn't the last word.
        var pizza = reading([("Pizza", 1, 2800)], total: 2800)
        pizza.discount = cents(200)
        XCTAssertFalse(pizza.grounded(in: ["Pizza | 28,00", "TOTALE | 28,00", "Sconto | -2,00", "Contanti | 28,00", "RESTO | 2,00"]).reconciled().isVerified)
    }

    /// Paid before isn't money off.
    func testDepositsAndGiftCardsAreNotDiscounts() {
        for paid in ["Deposit | -1000.00", "Gift Card | -1000.00", "定金 | -1000.00"] {
            let draft = reading([("Oak Table", 1, 125_000)], total: 25_000)
                .grounded(in: ["Oak Table | 1250.00", "Total | 1250.00", paid, "Balance Due | 250.00"]).reconciled()
            XCTAssertNil(draft.discount, paid)
            XCTAssertFalse(draft.isVerified, paid)
        }
    }

    func testSizesAndLineNumbersAreNotQuantities() {
        XCTAssertNil(ReceiptDraft.printedQuantity(of: "Radler", in: "Radler 0,50 l | 3,00"))
        XCTAssertNil(ReceiptDraft.printedQuantity(of: "Pils", in: "Pils 0,50 | 4,50"))
        XCTAssertNil(ReceiptDraft.printedQuantity(of: "面包", in: "02 面包 | 8.00"))
        XCTAssertEqual(ReceiptDraft.printedQuantity(of: "Banana", in: "Banana | 0.50 | 1.50"), 3)
        // 1, 2, 3 may number the lines: the model decides.
        let rows = ["1 牛奶 | 12.50", "2 面包 | 8.00", "3 鸡蛋 | 15.80", "合计 | 36.30"]
        XCTAssertEqual(reading([("牛奶", 1, 1250), ("面包", 1, 800), ("鸡蛋", 1, 1580)], total: 3630).grounded(in: rows).items.map(\.quantity), [1, 1, 1])
        XCTAssertEqual(reading([("牛奶", 1, 1250), ("面包", 2, 800), ("鸡蛋", 3, 1580)], total: 3630).grounded(in: rows).items.map(\.quantity), [1, 2, 3])
    }

    func testAQuantityBelowItsItemIsKept() {
        XCTAssertEqual(reading([("Blue Notebook", 1, 1200), ("Pen", 1, 250)], total: 1450)
            .grounded(in: ["Blue Notebook | 12.00", "Qty: 3 x 4.00", "Pen | 2.50", "Total | 14.50"]).items.map(\.quantity), [3, 1])
        XCTAssertEqual(reading([("Crew Socks", 3, 1200), ("Belt", 1, 2000)], total: 3200)
            .grounded(in: ["Crew Socks | 12.00", "Qty 3", "Belt | 20.00", "Total | 32.00"]).items.map(\.quantity), [3, 1])
    }

    /// "38.00" read as 3800 is corrected from its row, not dropped.
    func testAPriceWithoutItsPointIsCorrected() {
        let draft = reading([("宫保鸡丁", 1, 380_000), ("米饭", 1, 400)], total: 4200)
            .grounded(in: ["宫保鸡丁 | 38.00", "米饭 | 4.00", "合计 | 42.00"]).reconciled()
        XCTAssertEqual(draft.items.map(\.price.minorUnits), [3800, 400])
        XCTAssertTrue(draft.isVerified)
    }

    // MARK: - A closer look at the photo

    /// Draws a receipt where `lines(_:)` places its text.
    private func page(_ rows: [[(Int, String)]], price: Int = 36) -> ReceiptPage {
        let size = CGSize(width: 1000, height: 1200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            let font = UIFont.monospacedSystemFont(ofSize: 33, weight: .regular)
            for line in lines(rows, price: price) {
                (line.text as NSString).draw(at: CGPoint(x: line.boundingBox.minX * size.width, y: (1 - line.boundingBox.minY) * size.height - font.ascender),
                                             withAttributes: [.font: font, .foregroundColor: UIColor(white: 0.15, alpha: 1)])
            }
        }
        return ReceiptPage(image: image.cgImage!, orientation: .up)
    }

    private func closerLook(printed: [[(Int, String)]], recognized: [[(Int, String)]], rereadingAmounts: Bool = false) -> [String] {
        ReceiptSecondLook.rows(for: lines(recognized), page: page(printed), angle: 0, rereadingAmounts: rereadingAmounts)
    }

    func testALostQuantityIsReadFromThePhoto() {
        let printed = [[(0, "2"), (4, "Short Rib"), (-1, "78.00")], [(0, "1"), (4, "Bibimbap"), (-1, "15.00")], [(6, "Add Egg"), (-1, "2.00")],
                       [(0, "4"), (4, "Barley Tea"), (-1, "10.00")], [(0, "Total"), (-1, "105.00")]]
        var recognized = printed
        recognized[1].removeFirst()
        recognized[3].removeFirst()
        XCTAssertEqual(closerLook(printed: printed, recognized: recognized),
                       ["2 | Short Rib | 78.00", "1 | Bibimbap | 15.00", "+ Add Egg | 2.00", "4 | Barley Tea | 10.00", "Total | 105.00"])
    }

    func testALostPriceIsReadFromThePhoto() {
        let printed = [[(0, "Table 7")], [(0, "1 Sparkling Water"), (-1, "4.50")], [(0, "1 Chicken Wings"), (-1, "14.25")], [(3, "no onion")],
                       [(0, "2 Lobster Roll"), (-1, "57.00")], [(0, "Total"), (-1, "75.75")]]
        var recognized = printed
        recognized[2] = [(0, "1 Chicken Wings")]
        recognized[4][1].1 = "57 00"
        XCTAssertEqual(closerLook(printed: printed, recognized: recognized),
                       ["Table 7", "1 Sparkling Water | 4.50", "1 Chicken Wings | 14.25", "+ no onion", "2 Lobster Roll | 57.00", "Total | 75.75"])
    }

    /// When the numbers don't add up, each amount is read again.
    func testAMisreadAmountIsReadAgain() {
        let printed = [[(0, "Pad Kee Mao"), (-1, "29.00")], [(0, "Sticky Rice"), (-1, "9.00")], [(0, "Total"), (-1, "38.00")]]
        var recognized = printed
        recognized[1][1].1 = "1.00"
        XCTAssertEqual(closerLook(printed: printed, recognized: recognized)[1], "Sticky Rice | 1.00", "Not without a reason")
        XCTAssertEqual(closerLook(printed: printed, recognized: recognized, rereadingAmounts: true),
                       ["Pad Kee Mao | 29.00", "Sticky Rice | 9.00", "Total | 38.00"])
    }

    func testAReadingThatDoesNotAddUpLooksAgain() async throws {
        guard #available(iOS 26.0, *) else { throw XCTSkip("The model reader needs iOS 26") }
        let first = ["Pad Kee Mao | 29.00", "Sticky Rice | 1.00", "Subtotal | 38.00", "Tax | 2.00", "Total | 40.00"]
        let closer = first.map { $0.replacingOccurrences(of: "| 1.00", with: "| 9.00") }
        func extractor(_ closerRows: [String]) -> ReceiptModelExtractor {
            ReceiptModelExtractor(generate: { rows, hint in
                XCTAssertEqual(hint != nil, closerRows == first && rows == first && hint != nil)
                var draft = ReceiptDraft(items: [.init(name: "Pad Kee Mao", quantity: 1, price: Money(minorUnits: 2900)),
                                                 .init(name: "Sticky Rice", quantity: 1, price: rows == closer ? Money(minorUnits: 900) : Money(minorUnits: 100))],
                                         subtotal: Money(minorUnits: 3800), total: Money(minorUnits: 4000), source: .appleIntelligence)
                draft.tax = Money(minorUnits: 200)
                return draft
            }, lookAgain: { closerRows })
        }
        let better = try await extractor(closer).extract(rows: first)
        XCTAssertEqual(better.items.map(\.price.minorUnits), [2900, 900])
        XCTAssertTrue(better.isVerified)
        let same = try await extractor(first).extract(rows: first)
        XCTAssertEqual(same.items.map(\.price.minorUnits), [2900, 100], "The photo said the same, so the first reading stands")
        XCTAssertFalse(same.isVerified)
    }

    // MARK: - The receipts in docs/test-receipts

    /// Everything but the model: what it's given to read must already have each
    /// quantity beside its dish and each add-on marked.
    func testRowsOfTheTestReceipts() async throws {
        let expected: [String: [String]] = [
            "20-noodles-add-ons": ["1 Beef Noodle Soup | 15.50", "+ Extra Noodles | 2.50", "+ Soft Egg | 2.00", "+ No Cilantro", "2 Pork Dumplings | 21.90"],
            "21-burgers-two-of-a-dish": ["2x Cheeseburger | $25.98", "+ Add Bacon | $3.00", "+ No Onion", "1x Curly Fries | $4.95", "3x Root Beer | $8.85"],
            "23-barbecue-quantity-column": ["2 | Short Rib | 78.00", "1 | Bibimbap | 15.00", "+ Add Egg | 2.00", "1 | Kimchi Pancake | 13.00", "4 | Barley Tea | 10.00"],
            "24-diner-quantity-after-name": ["Eggs Benedict | 2 | 33.00", "French Toast | 1 | 13.75", "Drip Coffee | 3 | 9.75", "Hash Browns | 1 | 4.75"],
            "25-chinese-add-ons": ["红油抄手 | 2 | 36.00", "+ 不要辣", "担担面 | 1 | 16.00", "+ 加煎蛋 | 3.00", "冰豆浆 | 3 | 12.00"],
            "31-wrapped-names-per-serving": ["Signature Pickled Cabbage Fish | 1 | 58.00", "Stir-Fried Cauliflower with Smoked Pork | 1 | 17.00",
                                             "A Bowl of Steamed Jasmine Rice | 4 | 8.00", "Harbor Lager | 3 | 18.00", "Wok-Seared Black Pepper Beef | 1 | 26.00"]
        ]
        for (name, rows) in expected.sorted(by: { $0.key < $1.key }) {
            let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("docs/test-receipts/\(name).jpg")
            let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil), name)
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil), name)
            let read = try await ReceiptReader.itemRows(of: ReceiptReader.recognize([ReceiptPage(image: image, orientation: .up)]))
            // iOS 27.3 reads "Ada Bacon". One letter of a name may be wrong, but no
            // digit, and nothing about where things are.
            func isRead(_ row: String) -> Bool {
                read.contains { other in
                    let wrong = zip(row, other).filter { $0 != $1 }
                    return row.count == other.count && wrong.count <= 1 && wrong.allSatisfy { $0.isLetter && $1.isLetter }
                }
            }
            let missing = rows.filter { !isRead($0) }
            XCTAssertTrue(missing.isEmpty, "\(name): \(missing) not in \(read)")
        }
    }
}
