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
        app.launchArguments = ["-ui-testing", "-seed-demo-data",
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

    // MARK: - Scanning

    private func receipt(_ name: String) -> String {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/test-receipts/\(name).jpg").path
    }

    /// The fixed sample, with the photo it was made up from.
    private var sample: [String] { ["-ui-test-receipt", "-ui-test-receipt-files", receipt("01-restaurant-suggested-tip")] }

    @MainActor
    private func tap(atX x: CGFloat, y: CGFloat) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)).tap()
    }

    @MainActor
    private var result: XCUIElement { app.descendants(matching: .any)["receipt-draft-banner"].firstMatch }

    @MainActor
    private func waitForResult(_ words: String, _ message: String = "") {
        let wait = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label CONTAINS %@", words), object: result)
        XCTAssertEqual(XCTWaiter.wait(for: [wait], timeout: patience), .completed, "\(words) \(message)")
    }

    /// The photo is on one page and the form on the other. The page checks the
    /// amount as it is typed, and is the month again when the form is done.
    @MainActor
    func testTheReceiptBesideTheForm() throws {
        try open(tab: "Home", sample)
        let middle = app.windows.firstMatch.frame.midX
        app.buttons["home-scan-receipt"].firstMatch.tap()
        waitForResult("Amounts check out")
        waitForAmount("42.51")
        let photo = app.images["receipt-photo"].firstMatch
        XCTAssertTrue(photo.exists)
        XCTAssertLessThan(photo.frame.maxX, middle)
        XCTAssertLessThan(result.frame.maxX, middle)
        XCTAssertGreaterThan(app.textFields["expense-amount"].firstMatch.frame.minX, middle)
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "receipt-draft-banner").count, 1, "On one page only")
        XCTAssertGreaterThan(app.textFields["quick-entry-field"].firstMatch.frame.minY, app.textFields["expense-amount"].firstMatch.frame.maxY, "The amount comes first")
        assertNothingOnTheFold("A receipt")
        picture("80 A receipt beside the form")

        let amount = app.textFields["expense-amount"].firstMatch
        amount.tap()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "15")
        waitForResult("Check 1 thing before saving")
        waitForResult("The receipt comes to $42.51, but the form has $42.15.")
        picture("81 Another amount, typing")
        app.buttons["keyboard-dismiss"].firstMatch.tap()
        picture("82 Another amount")
        amount.tap()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "51")
        waitForResult("Amounts check out", "The receipt's own amount again")
        app.buttons["keyboard-dismiss"].firstMatch.tap()

        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["-$42.51"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "-$42.51")).count, 1)
        XCTAssertFalse(photo.exists)
        XCTAssertTrue(app.segmentedControls["home-chart-picker"].waitForExistence(timeout: patience), "The month is back")

        // A form without a scan has the month beside it, not the last receipt.
        app.buttons["Add expense"].firstMatch.tap()
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        XCTAssertFalse(photo.exists)
        XCTAssertLessThan(app.textFields["quick-entry-field"].firstMatch.frame.minY, amount.frame.minY, "Quick Add comes first, as always")
    }

    @MainActor
    func testClosingTheResultAndCancelling() throws {
        try open(tab: "Home", sample)
        app.buttons["home-scan-receipt"].firstMatch.tap()
        waitForResult("Amounts check out")
        let photo = app.images["receipt-photo"].firstMatch
        app.buttons["Dismiss"].firstMatch.tap()
        XCTAssertTrue(app.segmentedControls["home-chart-picker"].waitForExistence(timeout: patience), "The month is back beside the form")
        XCTAssertFalse(photo.exists)
        XCTAssertFalse(result.exists)
        waitForAmount("42.51")
        picture("83 The result closed")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["Recent Transactions"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.staticTexts["-$42.51"].exists, "Nothing is saved")
    }

    /// While a receipt is read, its page is the only one that can be used.
    @MainActor
    func testReadingOnAPage() throws {
        let photo = receipt("01-restaurant-suggested-tip")
        try open(tab: "Home", ["-ui-test-receipt", "-ui-test-receipt-slow", "-ui-test-receipt-files", "\(photo),\(photo)"])
        let middle = app.windows.firstMatch.frame.midX
        let scan = app.buttons["home-scan-receipt"].firstMatch
        scan.tap()
        let stop = app.buttons["receipt-reading-cancel"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: patience))
        XCTAssertLessThan(stop.frame.maxX, middle)
        XCTAssertTrue(app.images["receipt-photo"].firstMatch.exists)
        XCTAssertFalse(scan.isEnabled)
        XCTAssertFalse(app.buttons["Add expense"].firstMatch.isEnabled)
        XCTAssertFalse(app.staticTexts["[Demo] Coffee at Atlas"].isEnabled, "The list waits")
        tap(atX: 0.65, y: 0.2)
        XCTAssertFalse(app.navigationBars["Edit Expense"].exists, "An expense that waits opens nothing")
        stop.tap()
        XCTAssertTrue(app.segmentedControls["home-chart-picker"].waitForExistence(timeout: patience))
        XCTAssertTrue(scan.isEnabled)
        Thread.sleep(forTimeInterval: 7)
        XCTAssertFalse(app.textFields["expense-amount"].exists, "A cancelled scan opens nothing")
        XCTAssertFalse(app.navigationBars["Edit Expense"].exists)

        scan.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: patience))
        picture("84 Reading")
        assertNothingOnTheFold("Reading")
        waitForResult("Amounts check out")
    }

    /// The same from the form, whose own words are kept.
    @MainActor
    func testScanningFromTheForm() throws {
        let photo = receipt("01-restaurant-suggested-tip")
        try open(tab: "Home", ["-ui-test-receipt", "-ui-test-receipt-slow", "-ui-test-receipt-files", "\(photo),\(photo)"])
        let middle = app.windows.firstMatch.frame.midX
        app.buttons["Add expense"].firstMatch.tap()
        let amount = app.textFields["expense-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        amount.typeText("7")
        app.buttons["keyboard-dismiss"].firstMatch.tap()
        app.buttons["scan-receipt"].firstMatch.tap()
        let stop = app.buttons["receipt-reading-cancel"].firstMatch
        XCTAssertTrue(stop.waitForExistence(timeout: patience))
        XCTAssertLessThan(stop.frame.maxX, middle)
        XCTAssertFalse(app.buttons["Save"].isEnabled, "The form waits")
        XCTAssertTrue(app.navigationBars["New Expense"].buttons["Cancel"].isEnabled, "It can still be closed")
        tap(atX: 0.7, y: 0.6)
        picture("85 Reading from the form")
        stop.tap()
        XCTAssertTrue(app.segmentedControls["home-chart-picker"].waitForExistence(timeout: patience))
        waitForAmount("7.00")
        XCTAssertTrue(app.buttons["Save"].isHittable)
        app.buttons["scan-receipt"].firstMatch.tap()
        waitForResult("Amounts check out")
        waitForAmount("42.51")
        picture("86 A receipt read from the form")
    }

    /// Real readings: an old receipt, one in another language and currency,
    /// and a photo that is no receipt.
    @MainActor
    func testReceiptsWithSomethingToCheck() throws {
        try open(tab: "Home", ["-ui-test-receipt-files", [receipt("13-photo-hudson-lantern-bistro"), receipt("12-not-a-receipt")].joined(separator: ",")])
        app.buttons["home-scan-receipt"].firstMatch.tap()
        waitForResult("before saving")
        waitForAmount("262.39")
        assertNothingOnTheFold("An old receipt")
        picture("87 An old receipt")
        app.navigationBars["New Expense"].buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["New Expense"].waitForNonExistence(timeout: patience))
        app.buttons["home-scan-receipt"].firstMatch.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: patience))
        picture("88 No receipt")
        alert.buttons["OK"].tap()
        XCTAssertTrue(app.segmentedControls["home-chart-picker"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.images["receipt-photo"].firstMatch.exists)
        app.terminate()

        try open(tab: "首页", isChinese: true, ["-ui-test-receipt-files", receipt("26-chinese-takeout-fees")])
        app.buttons["home-scan-receipt"].firstMatch.tap()
        waitForAmount("81.00")
        XCTAssertTrue(result.waitForExistence(timeout: patience))
        assertNothingOnTheFold("Chinese receipt")
        picture("89 Chinese receipt")
        app.terminate()

        try open(tab: "Home", sample + ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        app.buttons["home-scan-receipt"].firstMatch.tap()
        waitForResult("Amounts check out")
        assertNothingOnTheFold("Larger text")
        picture("90 Larger text")
    }

    @MainActor
    func testReadingInSplitBill() throws {
        let photo = receipt("01-restaurant-suggested-tip")
        try open(tab: "Split Bill", ["-ui-test-receipt", "-ui-test-receipt-slow", "-ui-test-receipt-files", "\(photo),\(photo)"])
        let middle = app.windows.firstMatch.frame.midX
        let stop = app.buttons["receipt-reading-cancel"].firstMatch
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: patience))
        XCTAssertLessThan(stop.frame.maxX, middle, "On the same side as from Home")
        XCTAssertFalse(app.segmentedControls["split-mode-picker"].firstMatch.exists, "The header waits under it")
        XCTAssertFalse(app.buttons["Add person"].firstMatch.isEnabled, "The bill waits")
        assertNothingOnTheFold("Reading in Quick Split")
        picture("91 Reading in Quick Split")
        stop.tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: patience))
        app.buttons["By Item"].firstMatch.tap()
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: patience))
        XCTAssertLessThan(stop.frame.maxX, middle)
        picture("92 Reading in By Item")
        XCTAssertTrue(app.buttons.matching(identifier: "split-row-item").firstMatch.waitForExistence(timeout: patience))
        XCTAssertFalse(app.images["receipt-photo"].firstMatch.exists)
    }

    // MARK: - Split Bill

    @MainActor
    private func addPerson(_ name: String) {
        app.buttons["split-add-person"].firstMatch.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: patience))
        alert.textFields.firstMatch.typeText(name)
        alert.buttons["Save"].tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: patience))
    }

    @MainActor
    private func addItem(_ name: String, _ price: String) {
        let field = app.textFields["split-item-name"].firstMatch
        field.tap()
        field.typeText(name)
        app.textFields["split-item-price"].firstMatch.tap()
        app.textFields["split-item-price"].firstMatch.typeText(price)
        app.buttons["split-add-item"].firstMatch.tap()
    }

    @MainActor
    func testQuickSplitOnTwoPages() throws {
        try open(tab: "Split Bill", ["-ui-test-receipt"])
        let middle = app.windows.firstMatch.frame.midX
        let bill = app.textFields["total-bill-amount"].firstMatch
        XCTAssertTrue(bill.waitForExistence(timeout: patience))
        XCTAssertLessThan(bill.frame.maxX, middle)
        XCTAssertGreaterThan(app.buttons["Record My Share"].frame.minX, middle)
        assertNothingOnTheFold("Quick Split")
        bill.tap()
        bill.typeText("86")
        picture("50 Quick Split, typing")
        app.buttons["keyboard-dismiss"].firstMatch.tap()
        app.buttons["Add person"].firstMatch.tap()
        app.buttons["Add person"].firstMatch.tap()
        app.buttons["18%"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["$25.37"].waitForExistence(timeout: patience), "86.00 and 15.48, among 4")
        picture("51 Quick Split")
        app.buttons["Record My Share"].tap()
        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: patience))
        XCTAssertGreaterThan(app.buttons["Cancel"].frame.minX, middle)
        waitForAmount("25.37")
        picture("52 Record My Share")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["New Expense"].waitForNonExistence(timeout: patience))
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["receipt-ai-disclaimer"].waitForExistence(timeout: patience))
        picture("53 Quick Split after a scan")
        assertNothingOnTheFold("Quick Split after a scan")
    }

    @MainActor
    func testByItemOnTwoPages() throws {
        try open(tab: "Split Bill")
        app.buttons["By Item"].firstMatch.tap()
        let middle = app.windows.firstMatch.frame.midX
        XCTAssertTrue(app.buttons["split-row-people"].waitForExistence(timeout: patience))
        XCTAssertGreaterThan(app.buttons["split-add-person"].frame.minX, middle)
        ["Alex", "Sam", "Kim"].forEach(addPerson)
        picture("54 People")
        addItem("Spicy Beef Noodles", "16.50")
        picture("55 Typing items")
        [("Dumplings", "18"), ("Scallion Pancake", "7.50"), ("Jasmine Tea", "4.50"), ("Mango Pudding", "6")].forEach { addItem($0.0, $0.1) }
        app.buttons["keyboard-dismiss"].firstMatch.tap()
        assertNothingOnTheFold("Items")

        // The first item, then on with Next.
        app.buttons.matching(identifier: "split-row-item").firstMatch.tap()
        XCTAssertTrue(app.staticTexts["$16.50 · Everyone · ~$4.13 each"].waitForExistence(timeout: patience))
        app.buttons["item-select-all"].tap()
        XCTAssertFalse(app.buttons["split-next"].isEnabled, "Someone has to share it")
        picture("56 Nobody yet")
        app.buttons["share-chip-Me"].tap()
        app.buttons["split-next"].tap()
        app.buttons["split-next"].tap()
        XCTAssertTrue(app.staticTexts["Scallion Pancake"].firstMatch.waitForExistence(timeout: patience))
        app.buttons["share-chip-Me"].tap()
        app.buttons["share-chip-Kim"].tap()
        picture("57 An item")
        app.buttons["split-next"].tap()
        app.buttons["split-next"].tap()
        XCTAssertEqual(app.buttons["split-next"].label, "Tip & Total")
        app.buttons["split-next"].tap()
        XCTAssertTrue(app.staticTexts["Each Person Pays"].waitForExistence(timeout: patience))
        picture("58 Tip and total")
        assertNothingOnTheFold("Tip and total")
        XCTAssertTrue(app.buttons["Share split receipt"].isEnabled)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Me, '")).firstMatch.tap()
        picture("59 One person")
        app.buttons["Record as Expense"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: patience))
        XCTAssertGreaterThan(app.buttons["Cancel"].frame.minX, middle)
        picture("60 Record as Expense")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["New Expense"].waitForNonExistence(timeout: patience))

        // Delete one: the next takes its place.
        app.buttons.matching(identifier: "split-row-item").element(boundBy: 1).tap()
        app.buttons["Delete item"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["$7.50 · Alex & Sam · $3.75 each"].firstMatch.waitForExistence(timeout: patience))
        XCTAssertEqual(app.buttons.matching(identifier: "split-row-item").count, 4)
    }

    @MainActor
    func testAScannedBillOnTwoPages() throws {
        try open(tab: "Split Bill", ["-ui-test-receipt"])
        app.buttons["By Item"].firstMatch.tap()
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(app.buttons["split-row-scan"].waitForExistence(timeout: patience))
        XCTAssertGreaterThan(app.staticTexts["receipt-ai-disclaimer"].frame.minX, app.windows.firstMatch.frame.midX)
        assertNothingOnTheFold("A scanned bill")
        picture("61 A scanned bill")
        app.buttons["split-next"].tap()
        picture("62 Its first item")
        app.buttons["split-row-total"].tap()
        XCTAssertTrue(app.staticTexts["Each Person Pays"].waitForExistence(timeout: patience))
        picture("63 Its total")
        // Again: replace or add.
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Add to Items"].waitForExistence(timeout: patience))
        picture("64 Replace or add")
        app.buttons["Add to Items"].tap()
        XCTAssertTrue(app.buttons["split-row-scan"].waitForExistence(timeout: patience))
        picture("65 Both bills")
        app.buttons["Dismiss"].firstMatch.tap()
        XCTAssertTrue(app.buttons["split-row-scan"].waitForNonExistence(timeout: patience))
        picture("66 Scan dismissed")
    }

    @MainActor
    func testSharingPrintsTheReceipt() throws {
        try open(tab: "Split Bill", ["-ui-test-receipt"])
        app.buttons["By Item"].firstMatch.tap()
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(app.buttons["split-row-total"].waitForExistence(timeout: patience))
        app.buttons["split-row-total"].tap()
        app.buttons["Share split receipt"].tap()
        let receipt = app.descendants(matching: .any)["printed-receipt"].firstMatch
        XCTAssertTrue(receipt.waitForExistence(timeout: patience))
        XCTAssertLessThan(receipt.frame.midX, app.windows.firstMatch.frame.midX)
        let close = app.buttons["header.closeButton"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: patience), "iOS's share sheet")
        picture("67 Sharing the receipt")
        close.tap()
        XCTAssertTrue(receipt.waitForNonExistence(timeout: patience), "The bill is back")
        XCTAssertTrue(app.buttons["split-row-total"].isHittable)
    }

    @MainActor
    func testSplitBillInOtherLanguagesSizesAndGroups() throws {
        try open(tab: "分账", isChinese: true, ["-ui-test-receipt"])
        app.buttons["按项分账"].firstMatch.tap()
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(app.buttons["split-row-scan"].waitForExistence(timeout: patience))
        assertNothingOnTheFold("Chinese")
        picture("80 Chinese, scanned")
        app.buttons["split-next"].tap()
        picture("81 Chinese, an item")
        app.buttons["split-row-total"].tap()
        picture("82 Chinese, total")
        app.terminate()

        try open(tab: "Split Bill", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL", "-ui-test-receipt"])
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["receipt-ai-disclaimer"].waitForExistence(timeout: patience))
        picture("83 Larger text, Quick Split")
        app.buttons["By Item"].firstMatch.tap()
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(app.buttons["split-row-scan"].waitForExistence(timeout: patience))
        app.buttons["split-next"].tap()
        assertNothingOnTheFold("Larger text")
        picture("84 Larger text, an item")
        app.terminate()

        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        try open(tab: "Split Bill", ["-ui-test-receipt"])
        app.buttons["By Item"].firstMatch.tap()
        ["Alexandra Montgomery-Smith", "Sam", "Kim", "Lee", "Noor", "Ada", "Tom"].forEach(addPerson)
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(app.buttons["split-next"].waitForExistence(timeout: patience))
        app.buttons["split-next"].tap()
        picture("85 Dark, eight people")
        app.buttons["split-row-total"].tap()
        picture("86 Dark, total")
    }

    // MARK: - Settings, the tour, and App Lock

    /// All of Settings is there at once, and what opens from it is beside it.
    @MainActor
    func testSettingsOnTwoPages() throws {
        try open(tab: "Settings")
        let middle = app.windows.firstMatch.frame.midX
        let limits = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Category Limits'")).firstMatch
        XCTAssertTrue(limits.waitForExistence(timeout: patience))
        for first in [app.buttons["refresh-icloud-status"], limits, app.switches["Require Device Authentication"]] {
            XCTAssertTrue(first.isHittable, first.label)
            XCTAssertLessThan(first.frame.maxX, middle)
        }
        let second = ["create-json-backup", "restore-json-backup", "whats-new-replay", "about-dailyspend"].map { app.buttons[$0] }
        for button in second {
            XCTAssertTrue(button.isHittable, button.label)
            XCTAssertGreaterThan(button.frame.minX, middle)
        }
        XCTAssertGreaterThan(app.descendants(matching: .any)["receipt-intelligence-status"].firstMatch.frame.minX, middle)
        assertNothingOnTheFold("Settings")
        picture("90 Settings")

        // The limits, beside the whole budget.
        limits.tap()
        XCTAssertTrue(app.navigationBars["Category Budgets"].waitForExistence(timeout: patience))
        XCTAssertGreaterThan(app.staticTexts["Utilities"].firstMatch.frame.minX, middle)
        picture("91 Category limits")
        let field = app.cells.containing(.staticText, identifier: "Transport").textFields.firstMatch
        field.tap()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        XCTAssertTrue(field.isHittable)
        picture("92 Typing a limit")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Category Budgets"].waitForNonExistence(timeout: patience))

        // About, and what opens from it, with the list beside them.
        app.buttons["about-dailyspend"].tap()
        XCTAssertTrue(app.staticTexts["Private spending. Fair splitting."].waitForExistence(timeout: patience))
        XCTAssertGreaterThan(app.staticTexts["Everyday spending, made clear"].frame.minX, middle)
        XCTAssertTrue(limits.isHittable)
        assertNothingOnTheFold("About")
        picture("93 About")
        let policy = app.buttons["privacy-policy"]
        for _ in 0..<5 where !policy.isHittable { app.collectionViews.element(boundBy: 1).swipeUp() }
        policy.tap()
        XCTAssertTrue(app.staticTexts["Your Data"].waitForExistence(timeout: patience))
        XCTAssertGreaterThan(app.staticTexts["Your Data"].frame.minX, middle)
        picture("94 Privacy policy")
        // It is still open after a look at another tab.
        app.buttons["Home"].firstMatch.tap()
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Your Data"].waitForExistence(timeout: patience))
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(policy.waitForExistence(timeout: patience))
        app.buttons["BackButton"].firstMatch.tap()
        XCTAssertTrue(app.buttons["create-json-backup"].waitForExistence(timeout: patience))

        // As everywhere else, the tab's own button leads back to the list.
        app.buttons["about-dailyspend"].tap()
        XCTAssertTrue(policy.waitForExistence(timeout: patience) || app.staticTexts["Private spending. Fair splitting."].exists)
        app.buttons["Settings"].firstMatch.tap()
        XCTAssertTrue(app.buttons["create-json-backup"].waitForExistence(timeout: patience))
    }

    @MainActor
    func testTypingInSettingsOnTwoPages() throws {
        // The daily report brings a row for its time.
        try open(tab: "Settings", ["-dailyNotify", "YES"])
        XCTAssertTrue(app.staticTexts["Notification Time"].waitForExistence(timeout: patience))
        assertNothingOnTheFold("The time of the report")
        let middle = app.windows.firstMatch.frame.midX
        let threshold = app.textFields["alert-threshold"].firstMatch
        XCTAssertTrue(threshold.waitForExistence(timeout: patience))
        threshold.tap()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        XCTAssertTrue(threshold.isHittable)
        picture("95 Typing in Settings")
        app.buttons["keyboard-dismiss"].firstMatch.tap()
        XCTAssertTrue(app.keyboards.element.waitForNonExistence(timeout: patience))

        // The backup's passphrase has the second page.
        app.buttons["create-json-backup"].tap()
        XCTAssertTrue(app.navigationBars["Encrypt Backup"].waitForExistence(timeout: patience))
        let first = app.secureTextFields.element(boundBy: 0), again = app.secureTextFields.element(boundBy: 1), encrypt = app.buttons["Encrypt"].firstMatch
        XCTAssertGreaterThan(first.frame.minX, middle)
        XCTAssertFalse(encrypt.isEnabled)
        picture("96 Passphrase")
        first.tap()
        first.typeText("correct horse")
        again.tap()
        again.typeText("correct horsf")
        XCTAssertFalse(encrypt.isEnabled, "They differ")
        picture("97 Typing a passphrase")
        again.typeText(XCUIKeyboardKey.delete.rawValue + "e")
        XCTAssertTrue(encrypt.isEnabled)
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(first.waitForNonExistence(timeout: patience))
        XCTAssertTrue(app.buttons["create-json-backup"].isHittable)
    }

    @MainActor
    func testSettingsInOtherLanguagesAndSizes() throws {
        try open(tab: "设置", isChinese: true)
        XCTAssertTrue(app.buttons["create-json-backup"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["about-dailyspend"].isHittable)
        assertNothingOnTheFold("Chinese")
        picture("98 Chinese")
        // The short name leaves the middle of the row empty.
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '分类预算'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["分类预算"].waitForExistence(timeout: patience))
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["分类预算"].waitForNonExistence(timeout: patience))
        app.buttons["about-dailyspend"].tap()
        XCTAssertTrue(app.staticTexts["私密记账，公平分账"].waitForExistence(timeout: patience))
        picture("99 Chinese, About")

        try open(tab: "Settings", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.buttons["create-json-backup"].waitForExistence(timeout: patience))
        assertNothingOnTheFold("Largest text")
        picture("100 Largest text")
        let about = app.buttons["about-dailyspend"]
        for _ in 0..<12 where !about.isHittable { app.collectionViews.element(boundBy: 1).swipeUp() }
        XCTAssertTrue(about.isHittable)
        picture("101 Largest text, the end")
    }

    @MainActor
    func testReplacingOnTwoPagesNeedsASafetyBackup() throws {
        try open(tab: "Settings")
        try RestoreSteps(app: app, patience: patience).check()
    }

    /// Large text has the room of a page for the words, and dark mode the same
    /// picture.
    @MainActor
    func testTheTourInOtherLooks() throws {
        try open(tab: "Home")
        let middle = app.windows.firstMatch.frame.midX
        app.launchArguments += ["-show-whats-new", "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        let next = app.buttons["whats-new-continue"]
        XCTAssertTrue(app.buttons["whats-new-back-up"].waitForExistence(timeout: patience))
        Thread.sleep(forTimeInterval: 2.6)
        XCTAssertGreaterThan(app.buttons["whats-new-back-up"].frame.minX, middle)
        picture("114 Tour, largest text")
        app.buttons["whats-new-not-now"].tap()
        XCTAssertTrue(app.staticTexts["Scan a receipt"].waitForExistence(timeout: patience))
        XCTAssertTrue(next.isHittable)
        Thread.sleep(forTimeInterval: 3)
        picture("115 Tour, largest text, a feature")
        app.launchArguments = Array(app.launchArguments.dropLast(2))
        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        app.launch()
        XCTAssertTrue(app.buttons["whats-new-back-up"].waitForExistence(timeout: patience))
        Thread.sleep(forTimeInterval: 2.6)
        picture("116 Tour, dark")
        app.buttons["whats-new-skip"].tap()
        app.buttons["Settings"].firstMatch.tap()
        let limits = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Category Limits'")).firstMatch
        XCTAssertTrue(limits.waitForExistence(timeout: patience))
        picture("117 Settings, dark")
        limits.tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: patience))
        picture("118 Category limits, dark")
    }

    /// Nothing of either page is left when DailySpend is locked.
    @MainActor
    func testAppLockHidesBothPages() throws {
        try open(tab: "Settings", ["-isAppLockEnabled", "NO"])
        XCTAssertTrue(app.buttons["create-json-backup"].waitForExistence(timeout: patience))
        app.launchArguments = app.launchArguments.dropLast() + ["YES"]
        app.launch()
        // iOS decides how it asks, and may cover our own words. What must not
        // be there is the same either way.
        Thread.sleep(forTimeInterval: 4)
        XCTAssertEqual(app.state, .runningForeground)
        for hidden in ["Add expense", "Export expenses"] { XCTAssertFalse(app.buttons[hidden].exists, hidden) }
        XCTAssertFalse(app.staticTexts["Recent Transactions"].exists)
        picture("109 Locked")
    }

    /// The picture on one page, the words and the buttons on the other.
    @MainActor
    func testTheTourOnTwoPages() throws {
        try open(tab: "Home")
        let middle = app.windows.firstMatch.frame.midX
        app.launchArguments += ["-show-whats-new"]
        app.launch()
        let backUp = app.buttons["whats-new-back-up"], next = app.buttons["whats-new-continue"], title = app.staticTexts.matching(identifier: "whats-new-title").firstMatch
        XCTAssertTrue(backUp.waitForExistence(timeout: patience))
        XCTAssertGreaterThan(backUp.frame.minX, middle)
        XCTAssertGreaterThan(title.frame.minX, middle)
        XCTAssertTrue(app.buttons["whats-new-skip"].isHittable)
        assertNothingOnTheFold("The backup")
        Thread.sleep(forTimeInterval: 2.6)
        picture("102 Tour, backup")
        backUp.tap()
        XCTAssertTrue(app.navigationBars["Encrypt Backup"].waitForExistence(timeout: patience))
        XCTAssertGreaterThan(app.secureTextFields.firstMatch.frame.minX, middle)
        picture("103 Tour, passphrase")
        app.buttons["Cancel"].firstMatch.tap()
        app.buttons["whats-new-not-now"].tap()
        for (page, words) in ["Scan a receipt", "Split a bill from the receipt", "Add in plain words", "Siri, Shortcuts, and Controls", "Your month at a glance", "Made for iPhone Duo"].enumerated() {
            XCTAssertTrue(app.staticTexts[words].waitForExistence(timeout: patience))
            Thread.sleep(forTimeInterval: 3)
            assertNothingOnTheFold(words)
            picture("\(104 + page) \(words)")
            next.tap()
        }
        XCTAssertTrue(app.buttons["home-scan-receipt"].firstMatch.waitForExistence(timeout: patience))
        XCTAssertFalse(app.otherElements["whats-new"].exists)
    }

    // MARK: - Split Bill on a table

    // MARK: - The outer screen

    /// The phone is closed. These also run with the suite on a closed Duo.
    @MainActor
    private func openClosed(isChinese: Bool = false, _ extra: [String] = []) throws {
        app.launchArguments = ["-ui-testing", "-seed-demo-data",
                               "-AppleLanguages", isChinese ? "(zh-Hans)" : "(en)", "-AppleLocale", isChinese ? "zh_CN" : "en_US"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["home-scan-receipt"].firstMatch.waitForExistence(timeout: patience))
        let window = app.windows.firstMatch.frame
        try XCTSkipUnless(window.width > 440 && window.width < 500 && window.height < 700, "Needs a closed iPhone Duo")
    }

    /// Nothing is under the column of buttons, whose left edge the cards keep.
    @MainActor
    private var column: CGFloat { app.windows.firstMatch.frame.maxX - 84 }

    /// While an amount is typed it has the whole screen, in the middle, with
    /// Save. Everything else is there again once the keypad is gone.
    @MainActor
    func testNewExpenseOnTheOuterScreen() throws {
        try openClosed()
        let middle = app.windows.firstMatch.frame.midX
        let add = app.buttons["Add expense"].firstMatch, amount = app.textFields["expense-amount"].firstMatch
        let save = app.buttons["Save"], scan = app.buttons["scan-receipt"].firstMatch, quickAdd = app.textViews["quick-entry-field"].firstMatch
        add.tap()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["keyboard-dismiss"].waitForExistence(timeout: patience))
        XCTAssertTrue(amount.isHittable)
        XCTAssertTrue(scan.isHittable)
        XCTAssertLessThan(scan.frame.maxY, save.frame.minY, "The whole amount is above Save")
        XCTAssertLessThanOrEqual(save.frame.maxY, app.keyboards.element.frame.minY + 1)
        XCTAssertEqual(scan.frame.midX, middle, accuracy: 2)
        XCTAssertEqual(save.frame.midX, middle, accuracy: 2)
        XCTAssertFalse(app.buttons["Grocery"].firstMatch.isHittable, "The amount is alone")
        picture("100 Outer screen, New Expense")

        // Nothing typed: the form starts at its top, with Quick Add.
        app.buttons["keyboard-dismiss"].tap()
        XCTAssertTrue(app.staticTexts["Quick Add"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["Quick Add"].isHittable)
        picture("101 Outer screen, keypad away")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(amount.waitForNonExistence(timeout: patience))

        add.tap()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        amount.typeText("12.5")
        picture("102 Outer screen, typing")
        app.buttons["keyboard-dismiss"].tap()
        waitForAmount("12.50")
        let transport = app.buttons["Transport"].firstMatch
        XCTAssertTrue(transport.isHittable, "The categories follow the amount")
        XCTAssertLessThanOrEqual(transport.frame.maxX, column)
        transport.tap()
        picture("103 Outer screen, a category")
        XCTAssertFalse(app.staticTexts["-$12.50"].exists, "Nothing is saved before Save")
        save.tap()
        XCTAssertTrue(app.staticTexts["-$12.50"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "-$12.50")).count, 1)
        XCTAssertFalse(quickAdd.exists)
    }

    @MainActor
    func testLongAmountsAndEditingOnTheOuterScreen() throws {
        try openClosed()
        let amount = app.textFields["expense-amount"].firstMatch
        app.buttons["Add expense"].firstMatch.tap()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        amount.typeText("123456.78")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertLessThanOrEqual(amount.frame.maxX, column, "Clear of the column")
        XCTAssertGreaterThan(amount.frame.minX, 40, "Its currency has room as well")
        picture("104 Outer screen, a long amount")
        // Dragging the form puts the keypad away, too.
        let start = app.staticTexts["Amount"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: 160)))
        XCTAssertTrue(app.keyboards.element.waitForNonExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["Quick Add"].waitForExistence(timeout: patience), "Pulled down, the form shows its top")
        picture("104 Outer screen, pulled down")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(amount.waitForNonExistence(timeout: patience))

        app.staticTexts["[Demo] Coffee at Atlas"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Edit Expense"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["Grocery"].firstMatch.isHittable)
        picture("105 Outer screen, Edit Expense")
        amount.tap()
        XCTAssertTrue(app.buttons["keyboard-dismiss"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.buttons["Grocery"].firstMatch.isHittable)
        XCTAssertLessThan(amount.frame.maxY, app.buttons["Save"].frame.minY)
        picture("106 Outer screen, editing the amount")
        app.buttons["keyboard-dismiss"].tap()
        XCTAssertTrue(app.buttons["Grocery"].firstMatch.waitForExistence(timeout: patience))
        app.swipeUp()
        app.swipeUp()
        XCTAssertTrue(app.buttons["Delete"].firstMatch.isHittable, "The end of the form is in reach")
        app.buttons["Cancel"].tap()
    }

    /// The result, the amount, and the first categories fit without scrolling.
    @MainActor
    func testAScanOnTheOuterScreen() throws {
        try openClosed(sample + ["-quickAddUsed", "YES"])
        let amount = app.textFields["expense-amount"].firstMatch
        app.buttons["home-scan-receipt"].firstMatch.tap()
        waitForResult("Amounts check out")
        waitForAmount("42.51")
        XCTAssertGreaterThan(amount.frame.minY, result.frame.maxY, "The amount is under what the scan says")
        XCTAssertTrue(amount.isHittable)
        XCTAssertTrue(app.buttons["Food"].firstMatch.isHittable)
        XCTAssertFalse(app.images["receipt-photo"].exists, "Its photo is for the open phone")
        picture("107 Outer screen, a scan")
        amount.tap()
        XCTAssertTrue(app.buttons["keyboard-dismiss"].waitForExistence(timeout: patience))
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 2) + "15")
        app.buttons["keyboard-dismiss"].tap()
        waitForResult("The receipt comes to $42.51, but the form has $42.15.")
        picture("108 Outer screen, another amount")
        app.buttons["Dismiss"].firstMatch.tap()
        XCTAssertTrue(result.waitForNonExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["Quick Add"].waitForExistence(timeout: patience))
    }

    @MainActor
    func testTheOuterScreenInOtherLanguagesAndSizes() throws {
        try openClosed(isChinese: true, ["-ui-test-receipt"])
        picture("109 Outer screen, Chinese Home")
        app.buttons["添加账单"].firstMatch.tap()
        XCTAssertTrue(app.buttons["keyboard-dismiss"].waitForExistence(timeout: patience))
        app.textFields["expense-amount"].firstMatch.typeText("36")
        XCTAssertLessThan(app.buttons["scan-receipt"].firstMatch.frame.maxY, app.buttons["保存"].frame.minY)
        picture("110 Outer screen, Chinese")
        app.buttons["取消"].tap()
        XCTAssertTrue(app.buttons["取消"].waitForNonExistence(timeout: patience))
        app.buttons["home-scan-receipt"].firstMatch.tap()
        XCTAssertTrue(result.waitForExistence(timeout: patience))
        picture("111 Outer screen, Chinese scan")
        app.terminate()

        XCUIDevice.shared.appearance = .dark
        defer { XCUIDevice.shared.appearance = .light }
        try openClosed(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        app.buttons["Add expense"].firstMatch.tap()
        XCTAssertTrue(app.buttons["keyboard-dismiss"].waitForExistence(timeout: patience))
        app.textFields["expense-amount"].firstMatch.typeText("4.5")
        XCTAssertLessThan(app.buttons["scan-receipt"].firstMatch.frame.maxY, app.buttons["Save"].frame.minY)
        picture("112 Outer screen, larger text")
        app.buttons["keyboard-dismiss"].tap()
        picture("113 Outer screen, larger text, keypad away")
    }

    /// Settings is the list it always was. Its forms have the whole screen, and
    /// their buttons stay in sight.
    @MainActor
    func testSettingsOnTheOuterScreen() throws {
        try openClosed()
        app.buttons["Settings"].firstMatch.tap()
        let limits = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Category Limits'")).firstMatch, backup = app.buttons["create-json-backup"], about = app.buttons["about-dailyspend"]
        XCTAssertTrue(limits.waitForExistence(timeout: patience))
        picture("110 Closed, Settings")
        limits.tap()
        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: patience))
        picture("111 Closed, category limits")
        app.collectionViews.element(boundBy: app.collectionViews.count - 1).swipeUp()
        XCTAssertTrue(done.isHittable)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: patience))
        for _ in 0..<6 where !backup.isHittable { app.collectionViews.firstMatch.swipeUp() }
        backup.tap()
        let first = app.secureTextFields.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: patience))
        first.tap()
        first.typeText("correct horse")
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.isHittable)
        picture("112 Closed, passphrase")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(first.waitForNonExistence(timeout: patience))
        for _ in 0..<6 where !about.isHittable { app.collectionViews.firstMatch.swipeUp() }
        about.tap()
        XCTAssertTrue(app.staticTexts["Private spending. Fair splitting."].waitForExistence(timeout: patience))
        picture("113 Closed, About")
    }

    @MainActor
    func testReplacingOnTheOuterScreenNeedsASafetyBackup() throws {
        try openClosed()
        try RestoreSteps(app: app, patience: patience).check()
    }

    /// The phone stands like a small laptop: upright, and partly open.
    @MainActor
    private func openPropped(_ extra: [String] = []) throws {
        app.launchArguments = ["-ui-testing", "-seed-demo-data", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"] + extra
        app.launch()
        let tab = app.buttons["Split Bill"].firstMatch
        XCTAssertTrue(tab.waitForExistence(timeout: patience))
        let window = app.windows.firstMatch.frame
        try XCTSkipUnless(window.width > 600 && window.height > 900, "Needs an iPhone Duo that stands on a table")
        tab.tap()
        try XCTSkipUnless(app.buttons["split-standard-view"].waitForExistence(timeout: 5), "Needs an iPhone Duo that stands on a table")
    }

    /// No control or text lies on the fold, which runs across the middle here.
    @MainActor
    private func assertNothingOnTheHinge(_ place: String) {
        let middle = app.windows.firstMatch.frame.midY
        let strip = (middle - 20)...(middle + 20)
        for query in [app.buttons, app.staticTexts, app.textFields] {
            for element in query.allElementsBoundByIndex where element.isHittable {
                let frame = element.frame
                // A list may end at the fold, with its last row cut off there.
                XCTAssertFalse(strip.contains(frame.midY) || strip.contains(frame.minY), "\(place): \(element.label) at \(frame)")
            }
        }
    }

    @MainActor
    func testQuickSplitOnATable() throws {
        try openPropped(["-ui-test-receipt"])
        let middle = app.windows.firstMatch.frame.midY
        let bill = app.textFields["total-bill-amount"].firstMatch
        XCTAssertGreaterThan(bill.frame.minY, middle, "Under the hand")
        bill.tap()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        bill.typeText("86")
        // The keyboard takes the lower half, so the bill moves up.
        let isUp = expectation(for: NSPredicate { _, _ in bill.frame.maxY < middle }, evaluatedWith: nil)
        wait(for: [isUp], timeout: patience)
        XCTAssertTrue(bill.isHittable)
        picture("70 Table, typing")
        app.buttons["keyboard-dismiss"].firstMatch.tap()
        app.buttons["Add person"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["$32.97"].waitForExistence(timeout: patience), "86.00 and 12.90, among 3")
        XCTAssertLessThan(app.staticTexts["$32.97"].frame.maxY, middle, "Facing everyone")
        assertNothingOnTheHinge("Quick Split")
        picture("71 Table, Quick Split")
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["receipt-ai-disclaimer"].waitForExistence(timeout: patience))
        picture("72 Table, Quick Split after a scan")
    }

    /// The receipt faces everyone, and the way out is beside it.
    @MainActor
    func testReadingOnATable() throws {
        let photo = receipt("01-restaurant-suggested-tip")
        try openPropped(["-ui-test-receipt", "-ui-test-receipt-slow", "-ui-test-receipt-files", "\(photo),\(photo)"])
        let middle = app.windows.firstMatch.frame.midY
        let stop = app.buttons["receipt-reading-cancel"].firstMatch
        app.buttons["scan-receipt"].firstMatch.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: patience))
        XCTAssertLessThan(stop.frame.maxY, middle - 20)
        assertNothingOnTheHinge("Reading in Quick Split")
        picture("77 Table, reading")
        stop.tap()
        XCTAssertTrue(stop.waitForNonExistence(timeout: patience))
        app.buttons["Home"].firstMatch.tap()
        app.buttons["home-scan-receipt"].firstMatch.tap()
        XCTAssertTrue(stop.waitForExistence(timeout: patience))
        XCTAssertLessThan(stop.frame.maxY, middle - 20)
        picture("78 Table, reading from Home")
        XCTAssertTrue(app.staticTexts["receipt-ai-disclaimer"].waitForExistence(timeout: patience))
        picture("79 Table, the form")
    }

    @MainActor
    func testByItemOnATable() throws {
        try openPropped()
        app.buttons["By Item"].firstMatch.tap()
        let middle = app.windows.firstMatch.frame.midY
        XCTAssertGreaterThan(app.buttons["split-add-person"].frame.minY, middle)
        ["Alex", "Sam", "Kim"].forEach(addPerson)
        addItem("Spicy Beef Noodles", "16.50")
        picture("73 Table, typing items")
        [("Dumplings", "18"), ("Scallion Pancake", "7.50")].forEach { addItem($0.0, $0.1) }
        app.buttons["keyboard-dismiss"].firstMatch.tap()
        app.buttons.matching(identifier: "split-row-item").element(boundBy: 2).tap()
        app.buttons["share-chip-Me"].tap()
        XCTAssertTrue(app.staticTexts["$7.50 · 3 people · $2.50 each"].firstMatch.waitForExistence(timeout: patience))
        assertNothingOnTheHinge("An item")
        picture("74 Table, an item")
        XCTAssertFalse(app.buttons["split-row-total"].exists, "Next leads there from the last item")
        app.buttons["split-next"].tap()
        XCTAssertTrue(app.staticTexts["Each Person Pays"].waitForExistence(timeout: patience))
        XCTAssertLessThan(app.staticTexts["Each Person Pays"].frame.maxY, middle, "Facing everyone")
        assertNothingOnTheHinge("Tip and total")
        picture("75 Table, tip and total")
        let total = app.staticTexts["$48.30"]
        XCTAssertTrue(total.firstMatch.exists, "42.00 and 15%")

        // The usual layout has the same bill, and leads back.
        app.buttons["split-standard-view"].tap()
        XCTAssertTrue(app.staticTexts["Tap names to choose who shares each item. One name makes it personal."].waitForExistence(timeout: patience))
        picture("76 Standard view")
        XCTAssertTrue(total.firstMatch.waitForExistence(timeout: patience))
        app.buttons["split-standard-view"].tap()
        XCTAssertTrue(app.buttons["split-row-items"].waitForExistence(timeout: patience))
        app.buttons["split-row-items"].tap()
        XCTAssertEqual(app.buttons.matching(identifier: "split-row-item").count, 3)
    }

    /// Settings is one list there, as on every iPhone. The tour's picture faces
    /// the person, and its buttons are under the hand.
    @MainActor
    func testSettingsAndTheTourOnATable() throws {
        try openPropped()
        let middle = app.windows.firstMatch.frame.midY
        app.buttons["Settings"].firstMatch.tap()
        let limits = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Category Limits'")).firstMatch
        XCTAssertTrue(limits.waitForExistence(timeout: patience))
        XCTAssertEqual(app.collectionViews.count, 1)
        XCTAssertTrue(app.buttons["create-json-backup"].waitForExistence(timeout: patience))
        picture("119 Table, Settings")
        limits.tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: patience))
        picture("120 Table, category limits")
        app.buttons["Done"].firstMatch.tap()

        app.launchArguments += ["-show-whats-new"]
        app.launch()
        let backUp = app.buttons["whats-new-back-up"], next = app.buttons["whats-new-continue"]
        XCTAssertTrue(backUp.waitForExistence(timeout: patience))
        XCTAssertGreaterThan(app.buttons["whats-new-skip"].frame.minY, middle)
        assertNothingOnTheHinge("The tour")
        Thread.sleep(forTimeInterval: 2.6)
        picture("121 Table, the tour")
        app.buttons["whats-new-not-now"].tap()
        XCTAssertTrue(app.staticTexts["Scan a receipt"].waitForExistence(timeout: patience))
        XCTAssertTrue(next.isHittable)
        // Until its last card is in place, it waits lower, where nobody sees it.
        Thread.sleep(forTimeInterval: 6)
        assertNothingOnTheHinge("A feature")
        picture("122 Table, a feature")
    }
}
