import XCTest

/// The two-page screens of an open iPhone Duo, with made-up data. A test can't
/// open the simulated phone, so these are skipped unless it is open already.
final class DuoUITests: XCTestCase {
    private var app: XCUIApplication!
    private let patience: TimeInterval = 30

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    @MainActor
    private func open(tab: String, isChinese: Bool = false, _ extra: [String] = []) throws {
        app.launchArguments = ["-ui-testing", "-seed-demo-data", "-duo-two-pages",
                               "-AppleLanguages", isChinese ? "(zh-Hans)" : "(en)", "-AppleLocale", isChinese ? "zh_CN" : "en_US"] + extra
        app.launch()
        let button = app.buttons[tab].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: patience))
        try XCTSkipUnless(app.windows.firstMatch.frame.width > 900 && app.windows.firstMatch.frame.height < 700, "Needs an iPhone Duo that is open, on its side")
        button.tap()
    }

    @MainActor
    private func picture(_ name: String) {
        Thread.sleep(forTimeInterval: 1)
        // The main screen can be the dark one outside.
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func total(is changed: String, not old: String) {
        let total = app.descendants(matching: .any)["trend-period-total"]
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label != %@", old), object: total)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: patience), .completed, changed)
    }

    /// Nothing to read or tap is on the fold.
    @MainActor
    private func assertNothingOnTheFold(_ step: String) {
        let middle = app.windows.firstMatch.frame.midX
        for element in app.staticTexts.allElementsBoundByIndex + app.buttons.allElementsBoundByIndex where element.exists {
            let frame = element.frame
            guard frame.width > 0, frame.width < 600, frame.minX < middle - 1, frame.maxX > middle + 1 else { continue }
            // Periods that are scrolled out of view end behind the other page.
            XCTAssertFalse(element.isHittable, "\(step): \(element.label) crosses the fold")
        }
    }

    @MainActor
    func testInsightsPagesAnswerEachOther() throws {
        try open(tab: "Insights")
        let window = app.windows.firstMatch.frame
        let glance = app.descendants(matching: .any)["insights-glance"].firstMatch, total = app.descendants(matching: .any)["trend-period-total"]
        XCTAssertTrue(glance.waitForExistence(timeout: patience))
        XCTAssertLessThan(glance.frame.maxX, window.midX)
        let breakdown = app.staticTexts["Spending Breakdown"]
        XCTAssertGreaterThan(breakdown.frame.minX, window.midX)
        XCTAssertLessThan(app.staticTexts["Spending Trend"].frame.minY, window.maxY - 150, "The trend is on the page without scrolling")
        assertNothingOnTheFold("Trends")
        picture("1 Trends")

        // Details opens on the other page.
        app.buttons["Details"].tap()
        let summary = app.staticTexts["insights-summary-text"]
        XCTAssertTrue(summary.waitForExistence(timeout: patience))
        XCTAssertGreaterThan(summary.frame.minX, window.midX)
        assertNothingOnTheFold("Details")
        picture("2 Details")
        app.buttons["Details"].tap()
        XCTAssertTrue(summary.waitForNonExistence(timeout: patience))

        // A category on the right redraws the trend on the left.
        let everything = total.label
        app.staticTexts["Grocery"].firstMatch.tap()
        self.total(is: "The trend shows Grocery alone", not: everything)
        XCTAssertTrue(total.label.hasPrefix("$74.00"), total.label)
        XCTAssertTrue(app.staticTexts["Grocery · This Month"].exists)
        XCTAssertTrue(app.staticTexts["2 transactions"].waitForExistence(timeout: patience), "All of the month's, not the last three days")
        picture("3 Grocery")

        // It stays picked in another period.
        app.buttons["Last Month"].tap()
        XCTAssertTrue(app.staticTexts["Grocery · Last Month"].waitForExistence(timeout: patience))
        picture("4 Grocery last month")

        // The month navigation keeps to one line.
        app.buttons["Choose a custom month"].tap()
        let previous = app.buttons["Previous month"]
        XCTAssertTrue(previous.waitForExistence(timeout: patience))
        previous.tap()
        let back = app.buttons["Back to This Month"]
        XCTAssertTrue(back.waitForExistence(timeout: patience))
        XCTAssertEqual(back.frame.midY, previous.frame.midY, accuracy: 2)
        XCTAssertLessThan(back.frame.maxX, window.midX)
        assertNothingOnTheFold("Another month")
        picture("5 Another month")
        previous.tap(); previous.tap(); previous.tap(); previous.tap(); previous.tap(); previous.tap()
        picture("6 A month without data")
    }

    @MainActor
    func testInsightsActivityShowsTheDayBesideTheCalendar() throws {
        try open(tab: "Insights")
        let window = app.windows.firstMatch.frame
        app.buttons["Activity"].tap()
        XCTAssertTrue(app.staticTexts["Sun"].waitForExistence(timeout: patience))
        XCTAssertLessThan(app.staticTexts["Sat"].frame.maxX, window.midX)
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "36.72")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: patience))
        day.tap()
        let amount = app.staticTexts["$36.72"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        XCTAssertGreaterThan(amount.frame.minX, window.midX)
        assertNothingOnTheFold("Activity")
        picture("7 Activity")
    }

    @MainActor
    func testInsightsInChineseAndWithLargerText() throws {
        try open(tab: "统计", isChinese: true)
        XCTAssertTrue(app.staticTexts["消费趋势"].waitForExistence(timeout: patience))
        assertNothingOnTheFold("Chinese")
        picture("8 Chinese")
        app.buttons["详情"].tap()
        XCTAssertTrue(app.staticTexts["insights-summary-text"].waitForExistence(timeout: patience))
        picture("9 Chinese details")
        app.buttons["动态"].firstMatch.tap()
        picture("10 Chinese activity")
        app.terminate()

        try open(tab: "Insights", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        XCTAssertTrue(app.staticTexts["Spending Trend"].waitForExistence(timeout: patience))
        assertNothingOnTheFold("Larger text")
        picture("11 Larger text")
    }

    // MARK: - Home

    @MainActor
    private func waitForAmount(_ text: String) {
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: app.textFields["expense-amount"].firstMatch)
        XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: patience), .completed, "The amount is \(text)")
    }

    @MainActor
    func testHomePagesAnswerEachOther() throws {
        try open(tab: "Home")
        let window = app.windows.firstMatch.frame
        let title = app.staticTexts["Recent Transactions"]
        XCTAssertTrue(title.waitForExistence(timeout: patience))
        XCTAssertGreaterThan(title.frame.minX, window.midX)
        XCTAssertLessThan(app.segmentedControls["home-chart-picker"].frame.maxX, window.midX)
        assertNothingOnTheFold("Home")
        picture("20 Home")

        // A category, by its name under the ring.
        app.buttons["Grocery"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Grocery · $74.00"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.staticTexts["[Demo] Coffee at Atlas"].exists)
        picture("21 Grocery")
        app.buttons["Show All"].tap()
        XCTAssertTrue(title.waitForExistence(timeout: patience))

        // A day, and one without spending.
        app.buttons["Days"].tap()
        let spent = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "36.72")).firstMatch
        XCTAssertTrue(spent.waitForExistence(timeout: patience))
        spent.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "· $36.72")).firstMatch.waitForExistence(timeout: patience))
        assertNothingOnTheFold("A day")
        picture("22 A day")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND enabled == true", "No expenses")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "· $0.00")).firstMatch.waitForExistence(timeout: patience))
        picture("23 A day without spending")
    }

    /// The form is on the second page, and the first one still works. Nothing
    /// is saved until Save, and then once.
    @MainActor
    func testTheFormAndTheMonthBesideIt() throws {
        try open(tab: "Home")
        let window = app.windows.firstMatch.frame
        app.buttons["Add expense"].firstMatch.tap()
        let amount = app.textFields["expense-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        amount.typeText("12.5")
        let cancel = app.buttons["Cancel"], save = app.buttons["Save"]
        XCTAssertTrue(cancel.isHittable, "The bar stays while the form scrolls")
        XCTAssertGreaterThan(cancel.frame.minX, window.midX)
        XCTAssertLessThan(save.frame.maxY, app.keyboards.element.frame.minY + 1)
        picture("24 New Expense, typing")
        app.buttons["keyboard-dismiss"].tap()
        waitForAmount("12.50")

        // The name under the ring, not the button in the form.
        let transport = app.buttons.matching(NSPredicate(format: "label == 'Transport'")).allElementsBoundByIndex.first { $0.frame.maxX < window.midX }
        try XCTUnwrap(transport).tap()
        XCTAssertTrue(app.staticTexts["$18.60"].waitForExistence(timeout: patience), "The ring shows the form's category")
        picture("25 New Expense, Transport picked beside it")
        // The months would take the form's place.
        app.staticTexts["This Month"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(app.staticTexts["Select Month"].waitForExistence(timeout: 2))
        XCTAssertTrue(cancel.isHittable)
        waitForAmount("12.50")
        XCTAssertFalse(app.staticTexts["-$12.50"].exists, "Picking never saves")
        save.tap()
        XCTAssertTrue(app.staticTexts["-$12.50"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "-$12.50")).count, 1)
        XCTAssertTrue(app.staticTexts["362.21"].waitForExistence(timeout: patience), "349.71 and 12.50")

        // Edit it: the first page shows its category.
        app.staticTexts["-$12.50"].tap()
        XCTAssertTrue(app.navigationBars["Edit Expense"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["$31.10"].waitForExistence(timeout: patience), "Transport is 18.60 and 12.50 now")
        picture("26 Edit Expense")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Recent Transactions"].waitForExistence(timeout: patience))
    }

    @MainActor
    func testANewExpenseStartsOnThePickedDay() throws {
        try open(tab: "Home")
        app.buttons["Days"].tap()
        let day = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "36.72")).firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: patience))
        day.tap()
        app.buttons["Add expense"].firstMatch.tap()
        let amount = app.textFields["expense-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        amount.typeText("3")
        picture("27 New Expense on a picked day")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "· $39.72")).firstMatch.waitForExistence(timeout: patience), "On that day, beside its 36.72")
    }

    @MainActor
    func testMonthsAndLinksOnTheOpenPhone() throws {
        try open(tab: "Home")
        app.buttons["This Month"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Select Month"].waitForExistence(timeout: patience))
        Thread.sleep(forTimeInterval: 1)
        assertNothingOnTheFold("Choosing a month")
        XCTAssertLessThan(app.buttons["Dec"].frame.maxX, app.windows.firstMatch.frame.midX, "On the page of its button")
        picture("28 Choosing a month")
        app.buttons["Jan"].tap()
        XCTAssertTrue(app.buttons["add-first-expense"].waitForExistence(timeout: patience))
        XCTAssertGreaterThan(app.buttons["add-first-expense"].frame.minX, app.windows.firstMatch.frame.midX)
        assertNothingOnTheFold("A month without expenses")
        picture("29 A month without expenses")
        app.buttons["Settings"].firstMatch.tap()

        // As from the widget, Siri, or Control Center.
        XCUIDevice.shared.system.open(URL(string: "dailyspend://add")!)
        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: patience))
        XCTAssertGreaterThan(app.buttons["Cancel"].frame.minX, app.windows.firstMatch.frame.midX)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["New Expense"].waitForNonExistence(timeout: patience))
    }

    @MainActor
    func testHomeInChineseAndWithLargerText() throws {
        try open(tab: "首页", isChinese: true)
        XCTAssertTrue(app.buttons["日期"].waitForExistence(timeout: patience))
        assertNothingOnTheFold("Chinese")
        picture("30 Chinese")
        app.buttons["日期"].tap()
        picture("31 Chinese days")
        app.buttons["添加账单"].firstMatch.tap()
        XCTAssertTrue(app.textFields["expense-amount"].firstMatch.waitForExistence(timeout: patience))
        picture("32 Chinese form")
        app.terminate()

        try open(tab: "Home", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        XCTAssertTrue(app.staticTexts["Recent Transactions"].waitForExistence(timeout: patience))
        assertNothingOnTheFold("Larger text")
        picture("33 Larger text")
    }

    @MainActor
    func testHomeWithTheLargestText() throws {
        try open(tab: "Home", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"])
        XCTAssertTrue(app.staticTexts["Recent Transactions"].waitForExistence(timeout: patience))
        assertNothingOnTheFold("Largest text")
        picture("34 Largest text")
        app.buttons["Days"].tap()
        picture("35 Largest text, days")
    }

    @MainActor
    func testLongMonthsOverBudgetAndDeleting() throws {
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        try open(tab: "Home")
        XCTAssertTrue(app.staticTexts["Recent Transactions"].waitForExistence(timeout: patience))
        picture("36 Dark")

        // More than the budget of 650, then deleted again.
        app.buttons["Add expense"].firstMatch.tap()
        let amount = app.textFields["expense-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        amount.typeText("12345.67")
        let symbol = app.staticTexts.matching(NSPredicate(format: "label == '$'")).allElementsBoundByIndex.last { $0.frame.minX > app.windows.firstMatch.frame.midX }
        XCTAssertLessThanOrEqual(try XCTUnwrap(symbol).frame.maxX, amount.frame.minX + 4, "Its currency stays in sight")
        XCTAssertGreaterThan(app.buttons["Save"].frame.minX, app.windows.firstMatch.frame.midX)
        Thread.sleep(forTimeInterval: 1)
        picture("37 Dark form")
        app.buttons["Save"].tap()
        let row = app.staticTexts["-$12,345.67"]
        XCTAssertTrue(row.waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["12,695.38"].waitForExistence(timeout: patience), "349.71 and 12,345.67")
        assertNothingOnTheFold("Over budget")
        picture("38 Over budget")
        row.swipeLeft()
        XCTAssertTrue(app.buttons["Delete"].waitForExistence(timeout: patience))
        picture("39 Swiped")
        app.buttons["Delete"].tap()
        let question = app.alerts.firstMatch
        XCTAssertTrue(question.waitForExistence(timeout: patience))
        picture("40 Deleting")
        question.buttons["Delete"].tap()
        XCTAssertTrue(row.waitForNonExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["349.71"].waitForExistence(timeout: patience))

        // Six weeks: May 2026 starts on a Friday.
        app.buttons["This Month"].firstMatch.tap()
        XCTAssertTrue(app.buttons["May"].waitForExistence(timeout: patience))
        app.buttons["May"].tap()
        XCTAssertTrue(app.buttons["add-first-expense"].waitForExistence(timeout: patience))
        app.buttons["Days"].tap()
        let days = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "No expenses"))
        XCTAssertTrue(days.element(boundBy: 30).waitForExistence(timeout: patience))
        XCTAssertEqual(days.count, 31)
        XCTAssertLessThan(days.element(boundBy: 30).frame.maxY, app.windows.firstMatch.frame.maxY - 20, "The sixth week is in sight")
        assertNothingOnTheFold("Six weeks")
        picture("41 Six weeks")
    }
}
