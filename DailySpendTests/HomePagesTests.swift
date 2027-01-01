import SwiftUI
import XCTest
@testable import DailySpend

/// Home on two pages: what is picked, and the form beside it.
@MainActor
final class HomePagesTests: XCTestCase {
    private let calendar = Calendar.current

    private func day(_ day: Int, hour: Int = 12, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func expense(_ amount: Double, _ category: String, _ date: Date) -> Expense {
        Expense(amount: amount, category: category, note: "", date: date)
    }

    private lazy var month = [expense(4.8, "Food", day(22)), expense(42.15, "Grocery", day(21, hour: 0)), expense(18.6, "Transport", day(21, hour: 23, minute: 59)),
                              expense(0.1, "Food", day(12)), expense(31.85, "Grocery", day(12)), expense(0.2, "Food", day(1, hour: 0))]

    private func total(_ expenses: [Expense]) -> Money { expenses.reduce(.zero) { $0 + $1.money } }

    func testPickingADayOrACategory() {
        var choice = HomeChoice()
        XCTAssertEqual(choice.expenses(in: month).map(\.id), month.map(\.id))
        choice.category = "Grocery"
        XCTAssertEqual(choice.expenses(in: month).map(\.money.minorUnits), [4215, 3185])
        choice.chart = .days
        XCTAssertTrue(choice.isEmpty, "Categories and days are picked one at a time")
        choice.day = day(21)
        XCTAssertEqual(choice.expenses(in: month).map(\.money.minorUnits), [4215, 1860], "From midnight to midnight")
        choice.day = day(2)
        XCTAssertTrue(choice.expenses(in: month).isEmpty)
        choice.chart = .days
        XCTAssertFalse(choice.isEmpty, "Still the same chart")
    }

    func testDaysAndCategoriesAddUpToTheMonth() {
        var byDay = HomeChoice(), byCategory = HomeChoice()
        byDay.chart = .days
        let days = (1...31).map { number -> Money in byDay.day = day(number); return total(byDay.expenses(in: month)) }
        let categories = Expense.categories.map { category -> Money in byCategory.category = category.name; return total(byCategory.expenses(in: month)) }
        XCTAssertEqual(days.reduce(.zero, +), total(month))
        XCTAssertEqual(categories.reduce(.zero, +), total(month))
        XCTAssertEqual(CategoryRing.stats(of: month).reduce(Money.zero) { $0 + Money($1.total) }, total(month))
    }

    func testAnotherDayKeepsTheTime() {
        XCTAssertEqual(day(23, hour: 18, minute: 45).moved(toDayOf: day(4, hour: 0)), day(4, hour: 18, minute: 45))
        XCTAssertEqual(day(4, hour: 7).moved(toDayOf: day(4)), day(4, hour: 7))
    }

    // MARK: - The form and the page beside it

    private struct Form: View {
        let form: ExpenseFormLink
        let prefilledDate: Date?
        let log: Log
        @State private var category = "Food"
        @State private var date = Date()
        var body: some View {
            let _ = log.redraws += 1
            Color.clear
                .onAppear { if let prefilledDate { date = prefilledDate } }
                .onChange(of: category, initial: true) { log.category = $1 }
                .onChange(of: date, initial: true) { log.date = $1 }
                .modifier(ExpenseFormFollower(form: form, category: $category, date: $date))
        }
    }

    private final class Log {
        nonisolated deinit { }
        var redraws = 0
        var category = ""
        var date = Date.distantPast
    }

    /// A form that opens on another day than today once kept the page and
    /// itself correcting each other forever, and the app stood still.
    func testAFormThatOpensOnAnotherDaySettles() async throws {
        let form = ExpenseFormLink(), log = Log()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Form(form: form, prefilledDate: day(20, hour: 9), log: log))
        window.isHidden = false
        defer { window.isHidden = true }
        func settle() async throws { try await Task.sleep(for: .milliseconds(200)) }
        try await settle()
        XCTAssertEqual(form.day, day(20, hour: 9))
        XCTAssertEqual(form.category, "Food")

        form.pick(day: day(4, hour: 0))
        try await settle()
        XCTAssertEqual(log.date, day(4, hour: 9), "The day changes, the time stays")
        XCTAssertEqual(form.day, day(4, hour: 9))
        XCTAssertEqual(log.category, "Food", "And nothing else")

        form.pickedCategory = "Grocery"
        try await settle()
        XCTAssertEqual(log.category, "Grocery")
        XCTAssertEqual(form.category, "Grocery")
        form.pickedCategory = nil
        try await settle()
        XCTAssertEqual(form.category, "Grocery", "A form always has a category")
        XCTAssertLessThan(log.redraws, 20)
    }

    /// Amounts that fit look as they always did. Longer ones get smaller, and
    /// never as wide as the card.
    func testALongAmountStaysOnTheCard() {
        for (room, symbol) in [(CGFloat(310), "$"), (303, "¥"), (400, "€"), (354, "US$")] {
            for digits in ["", "0", "4.80", "222.20", "1234"] {
                XCTAssertEqual(ExpenseAmountField.size(of: digits, symbol: symbol, in: room), 64, "\(symbol)\(digits) in \(room)")
            }
            var last: CGFloat = 64
            for digits in ["12345.67", "123456.78", "1234567.89", "123456789.99"] {
                let size = ExpenseAmountField.size(of: digits, symbol: symbol, in: room)
                XCTAssertLessThanOrEqual(size, last)
                XCTAssertGreaterThanOrEqual(size, 24, "\(symbol)\(digits) can still be read")
                last = size
            }
            XCTAssertLessThan(last, 64)
        }
        // The longest that fits an iPhone 17e, 390 points wide.
        XCTAssertEqual(ExpenseAmountField.size(of: "1,234.00", symbol: "$", in: 310), 64)
        XCTAssertEqual(ExpenseAmountField.size(of: "123456789.99", symbol: "$", in: nil), 64, "Before the card's width is known")
    }
}
