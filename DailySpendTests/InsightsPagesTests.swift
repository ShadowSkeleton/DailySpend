import XCTest
@testable import DailySpend

/// What the two Insights pages of iPhone Duo count on: a category's days add
/// up to the category, over the same dates as everything.
@MainActor
final class InsightsPagesTests: XCTestCase {
    private let calendar = Calendar.current

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func expense(_ amount: Double, _ category: String, _ date: Date) -> Expense {
        Expense(amount: amount, category: category, note: "", date: date)
    }

    func testACategorysDaysAddUpToTheCategory() {
        let all = [expense(21.49, "Food", day(2026, 12, 4)), expense(31.85, "Grocery", day(2026, 12, 12)), expense(0.1, "Food", day(2026, 12, 12)),
                   expense(42.15, "Grocery", day(2026, 12, 21)), expense(4.8, "Food", day(2026, 12, 22)), expense(0.2, "Food", day(2026, 12, 22, hour: 23))]
        for granularity in [Calendar.Component.day, .month] {
            let whole = SpendingTrendChart.points(for: all, granularity: granularity)
            var sum = Money.zero
            for category in ["Food", "Grocery"] {
                let points = SpendingTrendChart.points(for: all, category: category, granularity: granularity)
                XCTAssertEqual(points.map(\.date), whole.map(\.date), "The same dates as everything")
                let total = points.reduce(Money.zero) { $0 + Money($1.amount) }
                XCTAssertEqual(total, all.filter { $0.category == category }.reduce(Money.zero) { $0 + $1.money }, category)
                sum = sum + total
            }
            XCTAssertEqual(sum, whole.reduce(Money.zero) { $0 + Money($1.amount) })
        }
        XCTAssertEqual(SpendingTrendChart.points(for: all, category: "Grocery", granularity: .day).filter { $0.amount > 0 }.map(\.date),
                       [calendar.startOfDay(for: day(2026, 12, 12)), calendar.startOfDay(for: day(2026, 12, 21))])
        XCTAssertEqual(SpendingTrendChart.points(for: all, granularity: .day).count, 19, "Days without spending count too")
        XCTAssertTrue(SpendingTrendChart.points(for: [], category: "Food", granularity: .day).isEmpty)
    }

    func testPeriodsHoldTheRightDates() {
        let now = day(2026, 3, 31)
        func holds(_ range: InsightTimeRange, _ date: Date) -> Bool { range.contains(date, now: now) }
        XCTAssertTrue(holds(.thisMonth, day(2026, 3, 1, hour: 0)))
        XCTAssertFalse(holds(.thisMonth, day(2026, 2, 28, hour: 23)))
        XCTAssertTrue(holds(.lastMonth, day(2026, 2, 1)), "A month back from the 31st is February")
        XCTAssertFalse(holds(.lastMonth, day(2026, 3, 1)))
        XCTAssertTrue(holds(.last3Months, day(2025, 12, 31, hour: 13)))
        XCTAssertFalse(holds(.last3Months, day(2025, 12, 30)))
        XCTAssertFalse(holds(.last3Months, day(2026, 4, 1)), "Not yet")
        XCTAssertTrue(holds(.thisYear, day(2026, 12, 31)))
        XCTAssertFalse(holds(.thisYear, day(2025, 12, 31)))
        XCTAssertTrue(holds(.customMonth(day(2024, 2, 1)), day(2024, 2, 29)))
        XCTAssertTrue(holds(.allTime, day(1999, 1, 1)))
    }

    func testCalendarRows() {
        XCTAssertEqual(calendar.weekRows(in: day(2026, 12, 23)), 5)
        XCTAssertEqual(calendar.weekRows(in: day(2026, 8, 1)), 6, "Starts on a Saturday")
        XCTAssertEqual(calendar.weekRows(in: day(2026, 2, 1)), 4, "28 days from a Sunday")
    }

    /// Going back to Trends starts over, as it did when Trends kept its own
    /// choice; folding the phone does not.
    func testComingBackToTrendsStartsWithThisMonth() {
        var choice = InsightsChoice()
        choice.trends.timeRange = .thisYear
        choice.trends.categoryName = "Food"
        choice.tab = .trends
        XCTAssertEqual(choice.trends.timeRange, .thisYear, "It was open already")
        choice.tab = .activity
        XCTAssertEqual(choice.trends.timeRange, .thisYear, "Nothing changes while it slides away")
        choice.tab = .trends
        XCTAssertEqual(choice.trends.timeRange, .thisMonth)
        XCTAssertNil(choice.trends.categoryName)
    }

    func testACategoryStaysPickedWhileThePeriodHasIt() {
        var trends = TrendsChoice()
        trends[in: ["Food", "Grocery"]] = "Grocery"
        XCTAssertEqual(trends[in: ["Food", "Grocery"]], "Grocery")
        XCTAssertNil(trends[in: ["Food"]], "Nothing of it in this period")
        XCTAssertEqual(trends[in: ["Grocery"]], "Grocery", "Back again")
        trends[in: ["Grocery"]] = nil
        XCTAssertNil(trends.categoryName)
    }

    /// A redraw must recognize its points, or the whole line is replaced.
    func testTrendPointsKeepTheirIdentity() {
        let all = [expense(5, "Food", day(2026, 12, 4)), expense(7, "Grocery", day(2026, 12, 9))]
        let first = SpendingTrendChart.points(for: all, granularity: .day), again = SpendingTrendChart.points(for: all, category: "Food", granularity: .day)
        XCTAssertEqual(first.map(\.id), again.map(\.id))
        XCTAssertEqual(Set(first.map(\.id)).count, first.count)
    }
}
