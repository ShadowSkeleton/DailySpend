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
}
