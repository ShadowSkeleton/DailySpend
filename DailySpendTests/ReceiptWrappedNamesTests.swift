import XCTest
@testable import DailySpend

/// Receipts that print a dish's name over several lines, with "1/Serving"
/// between the name and the price.
final class ReceiptWrappedNamesTests: XCTestCase {
    private typealias Line = ReceiptAmountParser.Line

    private let printed = [
        ["Dishes", "Qty", "Total"],
        ["Sesame Cold Noodles", "1/Serving", "9.50"], ["麻酱凉面"],
        ["A Bowl of Steamed Brow", "4/Serving", "10.00"], ["n Rice"], ["一碗糙米饭"],
        ["Stir-Fried Cauliflower", "1/Serving", "17.00"], ["with Smoked Pork"], ["熏肉炒花菜"],
        ["Pickled Cabbage Fish (C", "1/Mild", "58.00"], ["arp Fillet"], ["酸菜鱼"],
        ["Plum Soda", "1/Bottle", "6.00"], ["青梅气泡水"],
        ["Subtotal", "", "100.50"], ["Tax", "", "8.92"], ["Total", "", "109.42"]
    ]
    private let dishes = ["Sesame Cold Noodles | 1 | 9.50", "A Bowl of Steamed Brown Rice | 4 | 10.00", "Stir-Fried Cauliflower with Smoked Pork | 1 | 17.00",
                          "Pickled Cabbage Fish (Carp Fillet) | 1 | 58.00", "Plum Soda | 1 | 6.00"]

    /// Lines as Vision returns them. `slide` moves the names against the
    /// prices, in lines, as on a bent or tilted page.
    private func lines(_ rows: [[String]], slide: CGFloat = 0) -> [Line] {
        var y: CGFloat = 0.95
        return rows.flatMap { row -> [Line] in
            // A little more space above each dish.
            y -= row.count > 1 ? 0.026 : 0.02
            return row.enumerated().compactMap { column, text in
                guard !text.isEmpty else { return nil }
                let width = CGFloat(text.unicodeScalars.reduce(0) { $0 + ($1.value > 0x2E7F ? 2 : 1) }) * 0.018
                let x: CGFloat = [0.08, 0.55, 0.92 - width][column]
                return Line(text: text, boundingBox: CGRect(x: x, y: y + (column == 0 ? slide * 0.02 : 0), width: width, height: 0.016))
            }
        }
    }

    private func rows(_ lines: [Line]) -> [String] { ReceiptItemTable(lines: ReceiptWrappedNames.joined(lines)).rows }

    func testEachDishIsOneRowWithItsOwnPrice() {
        XCTAssertEqual(Array(rows(lines(printed)).dropFirst().prefix(5)), dishes)
    }

    /// The price used to land beside the line above or below its dish.
    func testABentPageGivesTheSameDishes() {
        for slide in [-1.1, -0.6, -0.3, 0.3, 0.6, 1.1] {
            let found = rows(lines(printed, slide: slide)).filter { $0.hasSuffix(".00") || $0.hasSuffix(".50") }.filter { !$0.contains("100.50") }
            XCTAssertEqual(found, dishes, "Names moved by \(slide) lines")
        }
    }

    func testAQuantityThatWasNotRecognizedLeavesItsDishInPlace() {
        var some = printed
        some[6][1] = ""
        XCTAssertEqual(Array(rows(lines(some)).dropFirst().prefix(5)).map { $0.replacingOccurrences(of: " | 1 |", with: " |") },
                       dishes.map { $0.replacingOccurrences(of: " | 1 |", with: " |") })
    }

    func testTwoColumnsReadAsOneAreSeparated() {
        var some = printed
        some[1] = ["Sesame Cold Noodles 1/Serving", "", "9.50"]
        some[12] = ["Plum Soda", "1/Bottle 6.00"]
        XCTAssertEqual(Array(rows(lines(some)).dropFirst().prefix(5)), dishes)
    }

    func testALostFirstWordDoesNotMakeAnAddOn() {
        var some = lines(printed)
        let index = some.firstIndex { $0.text == "Plum Soda" }!, box = some[index].boundingBox
        some[index] = Line(text: "• Soda", boundingBox: CGRect(x: box.minX + 0.12, y: box.minY, width: box.width - 0.12, height: box.height))
        XCTAssertTrue(rows(some).contains("Soda | 1 | 6.00"), "\(rows(some))")
    }

    /// "No Cilantro" would have fit beside the name, so it wasn't wrapped.
    func testANoteStaysANote() {
        var some = printed
        some.insert(["No Cilantro"], at: 2)
        let found = rows(lines(some))
        XCTAssertTrue(found.contains(dishes[0]), "\(found)")
        XCTAssertTrue(found.contains("+ No Cilantro"), "\(found)")
    }

    func testOtherReceiptsStayAsTheyWereRecognized() {
        let others = [
            [["2 Ramen", "", "31.00"], ["1 Gyoza", "", "8.00"], ["Total", "", "39.00"]],
            [["Short Rib", "2", "78.00"], ["Add Egg", "", "2.00"], ["Total", "", "80.00"]],
            [["Ground Beef", "1/2 lb", "7.00"], ["Milk", "", "3.00"], ["Total", "", "10.00"]],
            // One such quantity says nothing about the page.
            [["Lager", "1/Bottle", "6.00"], ["Fries", "", "5.00"], ["Total", "", "11.00"]]
        ]
        for rows in others { XCTAssertEqual(ReceiptWrappedNames.joined(lines(rows)), lines(rows)) }
        XCTAssertEqual(ReceiptWrappedNames.joined([]), [])
    }

    /// A wrong name beside a right price would still add up.
    func testADoubtLeavesTheRowsAlone() {
        let some = lines(printed).filter { !["Sesame Cold Noodles", "麻酱凉面", "A Bowl of Steamed Brow", "n Rice", "一碗糙米饭", "Stir-Fried Cauliflower", "with Smoked Pork",
                                             "熏肉炒花菜", "Pickled Cabbage Fish (C", "arp Fillet"].contains($0.text) }
        XCTAssertEqual(ReceiptWrappedNames.joined(some), some)
    }
}
