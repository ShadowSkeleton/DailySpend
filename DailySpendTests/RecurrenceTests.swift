import SwiftData
import SwiftUI
import XCTest
@testable import DailySpend

/// Expenses that repeat: never twice, never missed, and an edit never adds
/// anything to the past.
@MainActor
final class RecurrenceTests: XCTestCase {
    private let home = NSTimeZone.default

    override func tearDown() async throws { NSTimeZone.default = home }

    private func travel(to zone: String) { NSTimeZone.default = TimeZone(identifier: zone)! }

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 10, minute: Int = 0) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// The same numbers in every run.
    private struct Dice: RandomNumberGenerator {
        var state: UInt64 = 2_026
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    /// What the app adds until `now`, as it does when it opens.
    private func catchUp(_ expense: Expense, until now: Date) -> [Date] {
        var made: [Date] = []
        while made.count < 2_000, let next = RecurrenceEngine.nextDueDate(initialDate: expense.date, lastProcessed: expense.lastProcessedDate,
                                                                         frequency: expense.safeFrequency, now: now) {
            expense.lastProcessedDate = next
            made.append(next)
        }
        return made
    }

    private func expense(_ date: Date, _ frequency: RecurrenceFrequency) -> Expense {
        Expense(amount: 2_000, category: "Housing", note: "Rent", date: date, frequency: frequency)
    }

    // MARK: - Editing

    /// Moving the day of a rent paid since January made all its months again.
    func testAnotherDayMakesNoMonthTwiceAndMissesNone() {
        travel(to: "America/New_York")
        let start = day(2026, 1, 15)
        for (today, moved, expected) in [
            (day(2026, 12, 24), day(2026, 1, 16), day(2027, 1, 16)),
            (day(2026, 12, 24), day(2026, 1, 28), day(2027, 1, 28)),
            // The next one is due already: December has none yet.
            (day(2026, 12, 10), day(2026, 1, 5), day(2026, 12, 5)),
            (day(2026, 12, 10), day(2026, 1, 20), day(2026, 12, 20)),
            (day(2026, 12, 24), day(2025, 10, 15), day(2027, 1, 15)),
            (day(2026, 12, 24), day(2026, 3, 31), day(2027, 1, 31)),
            // It begins anew on a day after all of them.
            (day(2026, 12, 24), day(2026, 12, 20), day(2027, 1, 20)),
            (day(2026, 12, 24), day(2027, 2, 1), day(2027, 3, 1))
        ] {
            let rent = expense(start, .monthly)
            _ = catchUp(rent, until: today)
            rent.reschedule(to: moved, frequency: .monthly, now: today)
            let made = catchUp(rent, until: today)
            XCTAssertEqual(made, expected <= today ? [expected] : [], "\(moved)")
            XCTAssertEqual((made + catchUp(rent, until: day(2027, 3, 31))).first, expected, "\(moved)")
        }
    }

    func testAnotherDayOfTheWeekOrYear() {
        travel(to: "Asia/Shanghai")
        let today = day(2026, 12, 24)
        for (start, frequency, moved, expected) in [
            // Mondays, last on December 21, become Wednesdays or Sundays.
            (day(2026, 11, 2), RecurrenceFrequency.weekly, day(2026, 11, 4), day(2026, 12, 30)),
            (day(2026, 11, 2), .weekly, day(2026, 11, 1), day(2026, 12, 27)),
            (day(2024, 3, 1), .yearly, day(2024, 2, 1), day(2027, 2, 1)),
            (day(2020, 12, 23), .yearly, day(2021, 1, 5), day(2028, 1, 5)),
            (day(2026, 12, 1), .daily, day(2026, 12, 3), day(2026, 12, 25)),
        ] {
            let entry = expense(start, frequency)
            _ = catchUp(entry, until: today)
            entry.reschedule(to: moved, frequency: frequency, now: today)
            XCTAssertEqual(catchUp(entry, until: today), [], "\(frequency) \(moved)")
            XCTAssertEqual(catchUp(entry, until: day(2028, 12, 31)).first, expected, "\(frequency) \(moved)")
        }
    }

    func testAnotherRhythmGoesOnFromNow() {
        travel(to: "America/New_York")
        let today = day(2026, 12, 24)
        let entry = expense(day(2026, 1, 15), .monthly)
        XCTAssertEqual(catchUp(entry, until: today).count, 11)
        entry.reschedule(to: entry.date, frequency: .weekly, now: today)
        XCTAssertEqual(catchUp(entry, until: today), [])
        XCTAssertEqual(catchUp(entry, until: day(2026, 12, 31)), [day(2026, 12, 31)])

        // Turned off for a while, and on again.
        entry.reschedule(to: entry.date, frequency: .none, now: day(2027, 1, 1))
        XCTAssertEqual(catchUp(entry, until: day(2027, 6, 20)), [])
        entry.reschedule(to: entry.date, frequency: .monthly, now: day(2027, 6, 20))
        XCTAssertEqual(catchUp(entry, until: day(2027, 6, 20)), [])
        XCTAssertEqual(catchUp(entry, until: day(2027, 7, 20)), [day(2027, 7, 15)])
    }

    /// As before: one that never repeated catches up from its day on.
    func testTheFirstTimeItRepeatsItCatchesUp() {
        let today = day(2026, 12, 24)
        let entry = expense(day(2026, 9, 15), .none)
        XCTAssertEqual(catchUp(entry, until: today), [])
        entry.reschedule(to: entry.date, frequency: .monthly, now: today)
        XCTAssertEqual(catchUp(entry, until: today), [day(2026, 10, 15), day(2026, 11, 15), day(2026, 12, 15)])
        let last = entry.lastProcessedDate
        entry.reschedule(to: entry.date.addingTimeInterval(60), frequency: .monthly, now: today)
        XCTAssertEqual(entry.lastProcessedDate, last, "The same day is no change")
    }

    /// Any edit, at any time: a month never gets a second entry, and none is
    /// left out afterwards.
    func testRandomEditsKeepOneEntryAMonth() {
        travel(to: "America/New_York")
        let calendar = Calendar.current
        var dice = Dice()
        for round in 0..<600 {
            let start = day(2025, .random(in: 1...12, using: &dice), .random(in: 1...31, using: &dice))
            let rent = expense(start, .monthly)
            var months = [calendar.startOfMonth(for: start)]
            var today = start
            for _ in 0..<6 {
                today = calendar.date(byAdding: .day, value: .random(in: 0...90, using: &dice), to: today)!
                months += catchUp(rent, until: today).map(calendar.startOfMonth(for:))
                let first = calendar.dateInterval(of: .month, for: start)!.start
                let days = calendar.range(of: .day, in: .month, for: start)!.count
                rent.reschedule(to: calendar.date(byAdding: .day, value: .random(in: 0..<days, using: &dice), to: first)!, frequency: .monthly, now: today)
            }
            today = calendar.date(byAdding: .day, value: 70, to: today)!
            months += catchUp(rent, until: today).map(calendar.startOfMonth(for:))
            // The first edits can still move a start that nothing followed yet.
            XCTAssertEqual(Set(months).count, months.count, "Round \(round): a month twice")
            let span = calendar.dateComponents([.month], from: months[0], to: months.max()!).month! + 1
            XCTAssertEqual(months.count, span, "Round \(round): a month left out")
        }
    }

    // MARK: - Time

    /// Paid in New York and opened in Shanghai, June had two rents.
    func testATripAddsNoMonth() {
        for (start, last, trip) in [("America/New_York", (2026, 6), "Asia/Shanghai"), ("Asia/Shanghai", (2026, 12), "America/New_York"),
                                    ("Australia/Sydney", (2026, 11), "Asia/Shanghai")] {
            travel(to: start)
            let rent = expense(day(2026, start == "America/New_York" ? 1 : 7, 15), .monthly)
            let today = day(last.0, last.1, 20)
            XCTAssertFalse(catchUp(rent, until: today).isEmpty)
            travel(to: trip)
            XCTAssertEqual(catchUp(rent, until: today), [], "\(start) to \(trip)")
            XCTAssertEqual(catchUp(rent, until: today.addingTimeInterval(31 * 86_400)).count, 1, "The next month still comes")
        }
    }

    func testRandomTripsKeepTheMonths() {
        let zones = ["America/New_York", "Asia/Shanghai", "Australia/Sydney", "Europe/London", "Pacific/Auckland", "America/Los_Angeles", "Pacific/Honolulu"]
        var dice = Dice()
        for round in 0..<800 {
            travel(to: zones.randomElement(using: &dice)!)
            let rent = expense(day(2023, .random(in: 1...12, using: &dice), .random(in: 1...31, using: &dice), hour: .random(in: 0...23, using: &dice)), .monthly)
            let now = rent.date.addingTimeInterval(1_000 * 86_400)
            var dates = [rent.date]
            while dates.count < 60, let next = RecurrenceEngine.nextDueDate(initialDate: rent.date, lastProcessed: rent.lastProcessedDate, frequency: .monthly, now: now) {
                rent.lastProcessedDate = next
                dates.append(next)
                if Int.random(in: 0..<3, using: &dice) == 0 { travel(to: zones.randomElement(using: &dice)!) }
            }
            for (one, other) in zip(dates, dates.dropFirst()) {
                XCTAssertTrue((25.0...36.0).contains(other.timeIntervalSince(one) / 86_400), "Round \(round): \(one), \(other)")
            }
            XCTAssertLessThan(now.timeIntervalSince(dates.last!), 37 * 86_400, "Round \(round) stops")
        }
    }

    func testEveryRhythmInOnePlace() {
        var dice = Dice()
        for zone in ["America/New_York", "Asia/Shanghai", "America/Santiago", "Australia/Lord_Howe", "Asia/Kathmandu"] {
            travel(to: zone)
            for _ in 0..<40 {
                let start = day(2024, .random(in: 1...12, using: &dice), .random(in: 1...31, using: &dice), hour: .random(in: 0...23, using: &dice))
                let now = start.addingTimeInterval(900 * 86_400)
                for (frequency, gap) in [(RecurrenceFrequency.daily, 1...1), (.weekly, 7...7), (.monthly, 28...31), (.yearly, 365...366)] {
                    let dates = [start] + catchUp(expense(start, frequency), until: now)
                    for (one, other) in zip(dates, dates.dropFirst()) {
                        // Whole days, whatever the clocks do.
                        let days = Int((other.timeIntervalSince(one) / 86_400).rounded())
                        XCTAssertTrue(gap.contains(days), "\(zone) \(frequency): \(one), \(other)")
                    }
                    XCTAssertLessThan(now.timeIntervalSince(dates.last!), Double(gap.upperBound + 1) * 86_400, "\(zone) \(frequency) stops")
                }
            }
        }
    }

    // MARK: - The app itself, with a store on disk

    func testTheAppAddsNothingAfterAnEditOrASecondStart() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("recurrence-\(UUID().uuidString).store")
        defer { for end in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: file.path + end) } }
        func open() throws -> ModelContainer {
            try ModelContainer(for: Expense.self, CategoryBudget.self, configurations: ModelConfiguration(url: file, cloudKitDatabase: .none))
        }
        /// The view that adds what is due when the app opens.
        func start(_ container: ModelContainer) throws -> Int {
            let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.rootViewController = UIHostingController(rootView: RecurrenceHandler().modelContainer(container))
            window.isHidden = false
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            window.isHidden = true
            window.rootViewController = nil
            return try ModelContext(container).fetchCount(FetchDescriptor<Expense>())
        }

        let begin = Calendar.current.date(byAdding: .day, value: -200, to: Date())!
        var container = try open()
        container.mainContext.insert(expense(begin, .monthly))
        try container.mainContext.save()
        let first = try start(container)
        XCTAssertGreaterThanOrEqual(first, 7)

        container = try open()
        XCTAssertEqual(try start(container), first, "A second start")
        let rent = try XCTUnwrap(container.mainContext.fetch(FetchDescriptor<Expense>(predicate: #Predicate { !$0.isRecurringChild })).first)
        rent.reschedule(to: Calendar.current.date(byAdding: .day, value: 1, to: rent.date)!, frequency: .monthly)
        try container.mainContext.save()
        XCTAssertEqual(try start(container), first, "Another day")
    }

    // MARK: - Around it

    /// Startup reads only what has no cents yet.
    func testOldRecordsStillGetTheirCents() throws {
        let container = try ModelContainer(for: Expense.self, CategoryBudget.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none))
        let context = ModelContext(container)
        for index in 0..<20 {
            let entry = Expense(amount: 10 + Double(index) / 100, category: "Food", note: "\(index)")
            if index.isMultiple(of: 5) { entry.amountMinorUnits = nil }
            context.insert(entry)
        }
        let limit = CategoryBudget(category: "Food", amount: 19.99)
        limit.amountMinorUnits = nil
        context.insert(limit)
        try context.save()
        XCTAssertEqual(try MoneyStoreMigration.backfillMissingMinorUnits(in: context), .init(migratedExpenses: 4, migratedCategoryBudgets: 1))
        XCTAssertEqual(try MoneyStoreMigration.backfillMissingMinorUnits(in: context), .unchanged)
        for entry in try context.fetch(FetchDescriptor<Expense>()) { XCTAssertEqual(entry.amountMinorUnits, Money(entry.amount).minorUnits) }
        XCTAssertEqual(limit.amountMinorUnits, 1_999)
    }

    /// More than New Expense takes would later stop every backup.
    func testSiriTakesNoMoreThanTheForm() {
        XCTAssertEqual(ExpenseIntentStore.money(from: 4.5), Money(minorUnits: 450))
        XCTAssertEqual(ExpenseIntentStore.money(from: 1_000_000_000_000), Money(minorUnits: ExpenseInputValidator.maximumInputMinorUnits))
        XCTAssertNil(ExpenseIntentStore.money(from: 1_000_000_000_001))
        XCTAssertNil(ExpenseIntentStore.money(from: 0))
        XCTAssertNil(ExpenseIntentStore.money(from: -3))
    }
}
