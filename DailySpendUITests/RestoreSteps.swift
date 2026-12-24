import XCTest

/// Replacing everything waits for a saved copy of what is there now. Closing
/// any step before that changes nothing. The same steps run on every iPhone,
/// and on an open and a closed iPhone Duo.
@MainActor
struct RestoreSteps {
    let app: XCUIApplication
    let patience: TimeInterval
    private let phrase = "correct horse battery"
    /// Files can keep saving for more than half a minute on a busy Mac.
    private let filesPatience: TimeInterval = 150

    /// Needs the demo data.
    func check() throws {
        // Files opens in a process of its own, which can take minutes there.
        try XCTSkipIf(ProcessInfo.processInfo.environment["SIMULATOR_HOST_HOME"]?.hasPrefix("/Users/runner") == true, "Too slow on a hosted Mac")
        assertTotal("349.71", "The demo month")
        openSettings("create-json-backup")
        type(2, then: "Encrypt")
        saveFile()
        XCTAssertTrue(app.alerts["Backup Saved"].waitForExistence(timeout: filesPatience))
        app.alerts.buttons.firstMatch.tap()

        // Something the backup doesn't have.
        app.open(URL(string: "dailyspend://add")!)
        let amount = app.textFields["expense-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        amount.tap()
        amount.typeText("100")
        app.buttons["Save"].firstMatch.tap()
        assertTotal("449.71", "With the new expense")

        // 1. No passphrase for the safety backup, so nothing is replaced.
        chooseBackup()
        app.alerts.buttons["Replace Current Data"].tap()
        XCTAssertTrue(app.navigationBars["Protect Safety Backup"].waitForExistence(timeout: patience))
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertFalse(app.alerts["Replace Current Data?"].waitForExistence(timeout: 2))
        assertTotal("449.71", "Nothing was replaced without a passphrase")

        // 2. The safety backup isn't saved, so nothing is replaced.
        chooseBackup()
        app.alerts.buttons["Replace Current Data"].tap()
        type(2, then: "Encrypt")
        XCTAssertTrue(app.buttons["Save"].firstMatch.waitForExistence(timeout: patience))
        // Files has no close button inside a folder, but it can be swiped away.
        // The app's own frame doesn't turn with an open iPhone Duo.
        let screen = app.windows.firstMatch
        let top = screen.frame.width > 600 ? CGVector(dx: 0.35, dy: 0.054) : CGVector(dx: 0.45, dy: 0.1)
        screen.coordinate(withNormalizedOffset: top)
            .press(forDuration: 0.05, thenDragTo: screen.coordinate(withNormalizedOffset: CGVector(dx: top.dx, dy: 0.95)))
        XCTAssertTrue(app.buttons["Save"].firstMatch.waitForNonExistence(timeout: patience))
        XCTAssertFalse(app.alerts["Replace Current Data?"].waitForExistence(timeout: 2))
        if app.alerts.firstMatch.exists { app.alerts.buttons.firstMatch.tap() }
        assertTotal("449.71", "Nothing was replaced without the file")

        // 3. It is saved. Even then, the last question can still be declined.
        chooseBackup()
        app.alerts.buttons["Replace Current Data"].tap()
        type(2, then: "Encrypt")
        saveFile()
        XCTAssertTrue(app.alerts["Replace Current Data?"].waitForExistence(timeout: filesPatience))
        app.alerts.buttons["Cancel"].tap()
        assertTotal("449.71", "Declined")

        // 4. Saved and confirmed.
        chooseBackup()
        app.alerts.buttons["Replace Current Data"].tap()
        type(2, then: "Encrypt")
        saveFile()
        XCTAssertTrue(app.alerts["Replace Current Data?"].waitForExistence(timeout: filesPatience))
        app.alerts.buttons["Replace Data"].tap()
        XCTAssertTrue(app.alerts["Success"].waitForExistence(timeout: patience))
        app.alerts.buttons.firstMatch.tap()
        assertTotal("349.71", "As it was in the backup")
    }

    private func openTab(_ name: String) {
        let button = app.buttons[name].firstMatch
        XCTAssertTrue(button.waitForExistence(timeout: patience))
        button.tap()
    }

    private func openSettings(_ button: String) {
        openTab("Settings")
        let action = app.buttons[button]
        XCTAssertTrue(app.collectionViews.firstMatch.waitForExistence(timeout: patience))
        for _ in 0..<6 where !action.isHittable { app.collectionViews.firstMatch.swipeUp() }
        action.tap()
    }

    private func type(_ fields: Int, then button: String) {
        for index in 0..<fields {
            let field = app.secureTextFields.element(boundBy: index)
            XCTAssertTrue(field.waitForExistence(timeout: patience))
            field.tap()
            field.typeText(phrase)
        }
        app.buttons[button].firstMatch.tap()
    }

    private func saveFile() {
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: patience), "Files")
        // Files can show Save before it is ready for it. On the outer screen of
        // iPhone Duo it also moves Save while it opens, and puts its X there.
        for _ in 0..<5 {
            var place = CGRect.null
            for _ in 0..<20 where save.exists && save.frame != place {
                place = save.frame
                Thread.sleep(forTimeInterval: 0.6)
            }
            save.tap()
            if save.waitForNonExistence(timeout: 5) { return }
        }
        XCTFail("Files didn't save")
    }

    /// Two pages say "$349.71" in one piece, too.
    private func assertTotal(_ total: String, _ message: String) {
        openTab("Home")
        XCTAssertTrue(app.staticTexts[total].firstMatch.waitForExistence(timeout: patience), message)
    }

    private func chooseBackup() {
        openSettings("restore-json-backup")
        let file = app.cells.matching(NSPredicate(format: "label CONTAINS 'DailySpend_Encrypted_Backup'")).firstMatch
        XCTAssertTrue(file.waitForExistence(timeout: patience), "The file just saved")
        file.tap()
        type(1, then: "Unlock")
        XCTAssertTrue(app.alerts["Confirm Restore?"].waitForExistence(timeout: patience))
    }
}
