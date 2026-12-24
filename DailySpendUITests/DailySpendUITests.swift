import XCTest

final class DailySpendUITests: XCTestCase {
    private var app: XCUIApplication!

    /// How long to wait for something that should appear. The wait ends as soon
    /// as it does, so a long limit costs nothing; hosted CI simulators can take
    /// seconds for each look at the screen. Waits for something that should
    /// *not* appear always last to the end, so they have short limits.
    private let patience: TimeInterval = 30

    private func navigationButton(named label: String) -> XCUIElement {
        // iPad presents SwiftUI's adaptive tab bar across the top, where its
        // destinations are exposed as ordinary buttons instead of a tab bar.
        let button = app.buttons[label].firstMatch
        let compactTabButton = app.tabBars.buttons[label]
        return button.waitForExistence(timeout: patience) && compactTabButton.exists ? compactTabButton : button
    }

    /// An iPhone Duo that is closed. It has one tour page of its own, and while
    /// an amount is typed, the amount has the screen to itself.
    private var isClosedDuo: Bool {
        app.windows.firstMatch.frame.size == CGSize(width: 466, height: 678)
    }

    /// The whole form of New Expense. A closed iPhone Duo shows it once the
    /// keypad is away; everywhere else it is there from the start.
    private func showWholeForm() {
        guard isClosedDuo else { return }
        let dismiss = app.buttons["keyboard-dismiss"]
        XCTAssertTrue(dismiss.waitForExistence(timeout: patience))
        dismiss.tap()
        XCTAssertTrue(app.keyboards.element.waitForNonExistence(timeout: patience))
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        // Keep UI automation deterministic and entirely separate from real data.
        app.launchArguments = ["-ui-testing", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
    }

    @MainActor
    func testNewUserSeesFastExpenseAndSplitActions() throws {
        XCTAssertTrue(app.buttons["add-first-expense"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["start-split-bill"].exists)
    }

    @MainActor
    func testWidgetQuickAddOpensOnceFromAnotherTabAndColdLaunch() throws {
        navigationButton(named: "Settings").tap()
        XCUIDevice.shared.system.open(URL(string: "dailyspend://add")!)
        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: patience))
        XCUIDevice.shared.system.open(URL(string: "dailyspend://add")!)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["DailySpend"].waitForExistence(timeout: patience))
        app.terminate()
        app.open(URL(string: "dailyspend://add")!)
        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: patience))
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.navigationBars["New Expense"].exists)
    }

    @MainActor
    func testWidgetDashboardReturnsToHomeOnFirstOpen() throws {
        navigationButton(named: "Insights").tap()
        XCUIDevice.shared.system.open(URL(string: "dailyspend://home")!)
        XCTAssertTrue(app.navigationBars["DailySpend"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.navigationBars["New Expense"].exists)
    }

    @MainActor
    func testWidgetQuickAddDoesNotExposeContentBeforeAuthentication() throws {
        app.terminate()
        app.launchArguments += ["-isAppLockEnabled", "YES"]
        app.launch()
        app.open(URL(string: "dailyspend://add")!)
        // The system passcode/biometric prompt can cover our lock title. Assert
        // the security boundary, not which authentication UI iOS chooses.
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Quick Add Authentication Gate"
        attachment.lifetime = .keepAlways
        add(attachment)
        add(XCTAttachment(string: app.debugDescription))
        XCTAssertEqual(app.state, .runningForeground)
        XCTAssertFalse(app.navigationBars["New Expense"].exists)
        XCTAssertFalse(app.buttons["add-first-expense"].exists)
    }

    @MainActor
    func testSplitBillOffersQuickAndItemMethods() throws {
        let splitBillTab = navigationButton(named: "Split Bill")
        XCTAssertTrue(splitBillTab.waitForExistence(timeout: patience))
        splitBillTab.tap()

        let splitModePicker = app.segmentedControls["split-mode-picker"]
        XCTAssertTrue(splitModePicker.waitForExistence(timeout: patience))
        XCTAssertTrue(splitModePicker.buttons["Quick Split"].exists)
        XCTAssertTrue(splitModePicker.buttons["By Item"].exists)

        let currency = app.staticTexts["total-bill-currency"]
        let amount = app.textFields["total-bill-amount"]
        XCTAssertTrue(currency.waitForExistence(timeout: patience))
        XCTAssertTrue(amount.exists)
        XCTAssertLessThanOrEqual(amount.frame.minX - currency.frame.maxX, 8)

        // Return the content scroll view to its visual starting point before
        // capturing the journey evidence; this also catches clipped controls.
        let content = app.scrollViews.firstMatch
        content.swipeDown()
        content.swipeDown()

        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Split Bill"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testItemizedSplitKeepsEveryTipChoiceReachable() throws {
        let splitBillTab = navigationButton(named: "Split Bill")
        XCTAssertTrue(splitBillTab.waitForExistence(timeout: patience))
        splitBillTab.tap()

        let splitModePicker = app.segmentedControls["split-mode-picker"]
        XCTAssertTrue(splitModePicker.waitForExistence(timeout: patience))
        splitModePicker.buttons["By Item"].tap()

        let noTip = app.buttons["tip-none"]
        let customTip = app.buttons["tip-custom"]
        for _ in 0..<4 where !customTip.isHittable || !noTip.isHittable {
            app.scrollViews.firstMatch.swipeUp()
        }

        XCTAssertTrue(noTip.isHittable)
        XCTAssertTrue(customTip.isHittable)

        // Custom holds both a percentage and a fixed amount.
        customTip.tap()
        let customType = app.segmentedControls["custom-tip-type"]
        XCTAssertTrue(customType.waitForExistence(timeout: patience))
        XCTAssertTrue(customType.buttons["%"].exists)
        XCTAssertTrue(customType.buttons["$"].exists)
    }

    /// A typed item is added when the person moves on, without the + button,
    /// and "Select All" is a plain action rather than another highlighted chip.
    @MainActor
    func testItemIsAddedWithoutTappingPlus() throws {
        let splitBillTab = navigationButton(named: "Split Bill")
        XCTAssertTrue(splitBillTab.waitForExistence(timeout: patience))
        splitBillTab.tap()
        app.segmentedControls["split-mode-picker"].buttons["By Item"].tap()

        app.buttons["split-add-person"].tap()
        let nameField = app.alerts.textFields.firstMatch
        XCTAssertTrue(nameField.waitForExistence(timeout: patience))
        nameField.typeText("Alex")
        app.alerts.buttons["Save"].tap()

        let itemName = app.textFields["split-item-name"]
        XCTAssertTrue(itemName.waitForExistence(timeout: patience))
        itemName.tap()
        itemName.typeText("Pizza")
        let price = app.textFields["split-item-price"]
        price.tap()
        price.typeText("20")
        // Leave the row without tapping +.
        app.staticTexts["People"].firstMatch.tap()

        XCTAssertTrue(app.staticTexts["Pizza"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["$20.00 · Everyone · $10.00 each"].exists)
        XCTAssertEqual(itemName.value as? String ?? "", "Item name", "The add row is cleared for the next item")

        let selectAll = app.buttons["item-select-all"]
        XCTAssertEqual(selectAll.label, "Clear")
        selectAll.tap()
        XCTAssertTrue(app.staticTexts["$20.00 · Choose who shares this"].waitForExistence(timeout: patience))
        XCTAssertEqual(selectAll.label, "Select All")
        app.buttons["share-chip-Alex"].tap()
        XCTAssertTrue(app.staticTexts["$20.00 · Alex only"].waitForExistence(timeout: patience))
        attachScreenshot(named: "Item added without plus")
    }

    /// The Scan Receipt control opens the app through this link and starts a
    /// scan; the person still reviews before anything is saved.
    @MainActor
    func testScanLinkOpensTheScannerForReview() throws {
        app.terminate()
        app.launchArguments += ["-ui-test-receipt"]
        app.launch()
        XCTAssertTrue(app.buttons["Add expense"].waitForExistence(timeout: patience))
        navigationButton(named: "Settings").tap()

        app.open(URL(string: "dailyspend://scan")!)
        XCTAssertTrue(app.descendants(matching: .any)["receipt-draft-banner"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.textFields["expense-amount"].value as? String, "42.51")
        app.buttons["Cancel"].tap()
        XCTAssertFalse(app.staticTexts["-$42.51"].waitForExistence(timeout: 2), "Nothing is saved without Save")
    }

    /// Someone in the middle of an expense asks Control Center for a scan. It
    /// starts when their form is closed, and not some time later by itself.
    @MainActor
    func testAScanAskedForDuringAFormStartsAfterIt() throws {
        app.terminate()
        app.launchArguments += ["-ui-test-receipt"]
        app.launch()
        app.buttons["Add expense"].tap()
        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: patience))
        XCUIDevice.shared.system.open(URL(string: "dailyspend://scan")!)
        XCTAssertFalse(app.descendants(matching: .any)["receipt-draft-banner"].waitForExistence(timeout: 2), "The open form stays")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["receipt-draft-banner"].waitForExistence(timeout: patience))
    }

    /// With Settings > Number Format set to 1.234,56, a scan fills in a total
    /// that Quick Split can read back.
    @MainActor
    func testQuickSplitTakesAScanWithAnotherNumberFormat() throws {
        app.terminate()
        app.launchArguments += ["-ui-test-receipt", "-AppleICUNumberSymbols", "{0 = \",\"; 1 = \".\"; 10 = \",\"; 17 = \".\";}"]
        app.launch()
        navigationButton(named: "Split Bill").tap()
        let scan = app.buttons["scan-receipt"].firstMatch
        XCTAssertTrue(scan.waitForExistence(timeout: patience))
        scan.tap()
        if app.buttons["Choose from Photos"].waitForExistence(timeout: 1) { app.buttons["Choose from Photos"].tap() }
        let total = app.textFields["total-bill-amount"]
        let filled = expectation(for: NSPredicate(format: "value == %@", "42,51"), evaluatedWith: total)
        wait(for: [filled], timeout: patience)
        XCTAssertTrue(app.buttons["Record My Share"].isEnabled)
    }

    /// Typing in a split puts the hide-keyboard button in the navigation bar,
    /// as New Expense does; nothing floats over the keyboard.
    @MainActor
    func testSplitKeyboardIsPutAwayFromTheNavigationBar() throws {
        let splitBillTab = navigationButton(named: "Split Bill")
        XCTAssertTrue(splitBillTab.waitForExistence(timeout: patience))
        splitBillTab.tap()
        app.segmentedControls["split-mode-picker"].buttons["By Item"].tap()

        let itemName = app.textFields["split-item-name"]
        XCTAssertTrue(itemName.waitForExistence(timeout: patience))
        itemName.tap()
        itemName.typeText("Fries")
        let price = app.textFields["split-item-price"]
        price.tap()
        price.typeText("6")

        let hideKeyboard = app.buttons["keyboard-dismiss"]
        XCTAssertTrue(hideKeyboard.waitForExistence(timeout: patience))
        // iPhone Duo keeps the bar's buttons in a column at the side.
        XCTAssertLessThan(hideKeyboard.frame.maxY, app.windows.firstMatch.frame.midY, "In the bar at the top, not over the keyboard")
        XCTAssertFalse(app.buttons["Start a new split"].exists, "The reset button steps aside while typing")
        XCTAssertFalse(app.buttons["split-next-item"].exists)
        attachScreenshot(named: "Split keyboard with navigation bar button")

        hideKeyboard.tap()
        XCTAssertFalse(app.keyboards.element.waitForExistence(timeout: 2))
        XCTAssertTrue(app.staticTexts["Fries"].waitForExistence(timeout: patience), "Putting the keyboard away adds the typed item")
        XCTAssertTrue(app.buttons["Start a new split"].waitForExistence(timeout: patience))
    }

    /// Plain words fill New Expense with this person's share; nothing saves
    /// until they tap Save.
    @MainActor
    func testQuickAddFillsNewExpenseFromWords() throws {
        let add = app.buttons["Add expense"]
        XCTAssertTrue(add.waitForExistence(timeout: patience))
        add.tap()
        showWholeForm()
        let words = app.textViews["quick-entry-field"].exists ? app.textViews["quick-entry-field"] : app.textFields["quick-entry-field"]
        XCTAssertTrue(words.waitForExistence(timeout: patience))
        words.tap()
        words.typeText("lunch with Alex 36, split 3")
        app.buttons["quick-entry-submit"].tap()

        // The rules fill the amount at once; only the category waits for the model.
        let amount = app.textFields["expense-amount"]
        let filled = expectation(for: NSPredicate(format: "value == %@", "12.00"), evaluatedWith: amount)
        wait(for: [filled], timeout: patience)
        XCTAssertTrue(app.descendants(matching: .any)["quick-entry-summary"].exists)
        let note = app.descendants(matching: .any)["expense-note"]
        // A short title first, like a scanned receipt's store name, then the words.
        let noteText = note.value as? String ?? ""
        let title = noteText.components(separatedBy: "\n").first ?? ""
        XCTAssertFalse(title.isEmpty)
        XCTAssertLessThan(title.count, "lunch with Alex 36, split 3".count, noteText)
        XCTAssertTrue(noteText.contains("lunch with Alex 36, split 3"), noteText)
        XCTAssertTrue(app.buttons["Save"].isEnabled)
        sleep(1)
        attachScreenshot(named: "Quick add filled in")

        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["DailySpend"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.staticTexts["-$12.00"].exists, "Nothing is saved without tapping Save")
    }

    /// First-time people see what Quick Add is for, with examples to try.
    @MainActor
    func testQuickAddExamplesShowFirstTimeUsers() throws {
        app.terminate()
        app.launchArguments += ["-quickAddUsed", "NO"]
        app.launch()
        app.buttons["Add expense"].tap()
        showWholeForm()
        XCTAssertTrue(app.staticTexts["Quick Add"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["Type or say what you spent in your own words, and the form below fills itself in."].exists)
        let example = app.buttons["quick-example-1"]
        XCTAssertTrue(example.exists)
        XCTAssertEqual(example.label, "Lunch 36, split 3")
        sleep(1)
        attachScreenshot(named: "Quick Add for first-time users")
        example.tap()
        let filled = expectation(for: NSPredicate(format: "value == %@", "12.00"),
                                 evaluatedWith: app.textFields["expense-amount"])
        wait(for: [filled], timeout: patience)
    }

    @MainActor
    func testHomeScanFillsANewExpenseForReview() throws {
        app.terminate()
        app.launchArguments += ["-ui-test-receipt"]
        app.launch()

        let scan = app.buttons["home-scan-receipt"]
        XCTAssertTrue(scan.waitForExistence(timeout: patience))
        scan.tap()
        if app.buttons["Choose from Photos"].waitForExistence(timeout: 1) {
            app.buttons["Choose from Photos"].tap()
        }

        XCTAssertTrue(app.descendants(matching: .any)["receipt-draft-banner"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.textFields["expense-amount"].value as? String, "42.51")
        XCTAssertTrue(app.descendants(matching: .any)["receipt-draft-banner"].label.contains("scan the whole receipt again"),
                      "The banner tells people they can rescan")

        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Scanned receipt review"
        attachment.lifetime = .keepAlways
        add(attachment)

        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["DailySpend"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["-$42.51"].waitForExistence(timeout: patience))
    }

    /// Receipts paid in cash, read from their images with whichever reader this
    /// simulator has: the amount is what was due, never the cash handed over.
    @MainActor
    func testCashReceiptsFillTheAmountDue() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("docs/test-receipts")
        let receipts = [("17-chinese-cash-change", "110.60"), ("18-deli-cash-change", "18.51")]
        app.terminate()
        app.launchArguments += ["-ui-test-receipt-files",
                                receipts.map { folder.appendingPathComponent("\($0.0).jpg").path }.joined(separator: ",")]
        app.launch()

        for (name, amount) in receipts {
            let scan = app.buttons["home-scan-receipt"]
            XCTAssertTrue(scan.waitForExistence(timeout: patience))
            scan.tap()
            if app.buttons["Choose from Photos"].waitForExistence(timeout: 1) {
                app.buttons["Choose from Photos"].tap()
            }
            XCTAssertTrue(app.descendants(matching: .any)["receipt-draft-banner"].waitForExistence(timeout: 60), name)
            XCTAssertEqual(app.textFields["expense-amount"].value as? String, amount, name)

            // The form is still sliding up when the amount first appears.
            let settled = expectation(for: NSPredicate(format: "hittable == true"), evaluatedWith: app.buttons["Save"])
            wait(for: [settled], timeout: patience)
            Thread.sleep(forTimeInterval: 1)
            let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
            attachment.name = "Cash receipt \(name)"
            attachment.lifetime = .keepAlways
            add(attachment)

            app.buttons["Save"].tap()
            XCTAssertTrue(app.staticTexts["-$\(amount)"].waitForExistence(timeout: patience), name)
        }
    }

    @MainActor
    func testScannedReceiptFillsBothSplitModes() throws {
        app.terminate()
        app.launchArguments += ["-ui-test-receipt"]
        app.launch()

        let splitBillTab = navigationButton(named: "Split Bill")
        XCTAssertTrue(splitBillTab.waitForExistence(timeout: patience))
        splitBillTab.tap()

        // Quick Split takes the bill total.
        let quickScan = app.buttons["scan-receipt"].firstMatch
        XCTAssertTrue(quickScan.waitForExistence(timeout: patience))
        quickScan.tap()
        XCTAssertEqual(app.textFields["total-bill-amount"].value as? String, "42.51")

        // By Item takes every line, tax included.
        app.segmentedControls["split-mode-picker"].buttons["By Item"].tap()
        let itemScan = app.buttons["scan-receipt"].firstMatch
        XCTAssertTrue(itemScan.waitForExistence(timeout: patience))
        itemScan.tap()
        XCTAssertTrue(app.staticTexts["Spicy Beef Noodles"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", "Dumplings")).count, 2, "Two dumplings become two assignable lines")

        let noTip = app.buttons["tip-none"]
        for _ in 0..<5 where !noTip.isHittable { app.scrollViews.firstMatch.swipeUp() }
        noTip.tap()
        XCTAssertTrue(app.staticTexts["$42.51"].waitForExistence(timeout: patience))

        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Scanned itemized split"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Add-ons join their dish and two of a dish become two lines, read by the
    /// real on-device model. Skipped where Apple Intelligence isn't available.
    @MainActor
    func testByItemScansAddOnsAndQuantities() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("docs/test-receipts")
        struct Receipt { let file: String, dishes: [(name: String, lines: Int)], addOns: [String], total: String }
        let receipts = [
            Receipt(file: "20-noodles-add-ons", dishes: [("Beef Noodle Soup", 1), ("Pork Dumplings", 2), ("Iced Lemon Tea", 1)],
                    addOns: ["Extra Noodles", "Soft Egg", "No Cilantro", "Spicy"], total: "$58.87"),
            Receipt(file: "26-chinese-takeout-fees", dishes: [("宫保鸡丁饭", 2), ("酸辣土豆丝", 1), ("可乐", 2)],
                    addOns: ["打包费", "满减优惠"], total: "$81.00")
        ]
        for receipt in receipts {
            app.terminate()
            app.launchArguments.removeAll { $0 == "-ui-test-receipt-files" || $0.hasSuffix(".jpg") }
            app.launchArguments += ["-ui-test-receipt-files", folder.appendingPathComponent("\(receipt.file).jpg").path]
            app.launch()
            let splitBillTab = navigationButton(named: "Split Bill")
            XCTAssertTrue(splitBillTab.waitForExistence(timeout: patience))
            splitBillTab.tap()
            app.segmentedControls["split-mode-picker"].buttons["By Item"].tap()
            let scan = app.buttons["scan-receipt"].firstMatch
            XCTAssertTrue(scan.waitForExistence(timeout: patience))
            scan.tap()
            if app.buttons["Choose from Photos"].waitForExistence(timeout: 1) { app.buttons["Choose from Photos"].tap() }
            guard app.descendants(matching: .any)["receipt-draft-banner"].waitForExistence(timeout: 60) else {
                throw XCTSkip("Apple Intelligence isn't available on this simulator.")
            }
            if app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Only the total was read.")).firstMatch.exists {
                throw XCTSkip("The on-device model couldn't run on this simulator.")
            }
            Thread.sleep(forTimeInterval: 1)
            attachScreenshot(named: "\(receipt.file) scanned")
            for dish in receipt.dishes {
                XCTAssertEqual(app.staticTexts.matching(NSPredicate(format: "label == %@", dish.name)).count, dish.lines, "\(receipt.file): \(dish.name)")
            }
            for addOn in receipt.addOns {
                XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", addOn)).firstMatch.exists, "\(addOn) isn't a dish")
            }
            let grandTotal = app.staticTexts[receipt.total].firstMatch
            for _ in 0..<6 where !grandTotal.isHittable { app.scrollViews.firstMatch.swipeUp() }
            XCTAssertTrue(grandTotal.exists, "\(receipt.file): \(receipt.total)")
            attachScreenshot(named: "\(receipt.file) total")
        }
    }

    /// Part C of the 2.0 manual plan, read by the real on-device model from
    /// the test receipt images. Skipped where Apple Intelligence isn't available.
    @MainActor
    func testQuickSplitScansRealReceipts() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("docs/test-receipts")
        let files = ["01-restaurant-suggested-tip", "16-restaurant-tip-after-tax",
                     "02-restaurant-tip-charged", "03-grocery-long-coupons"]
            .map { folder.appendingPathComponent("\($0).jpg").path }
        app.terminate()
        app.launchArguments += ["-ui-test-receipt-files", files.joined(separator: ",")]
        app.launch()

        let splitBillTab = navigationButton(named: "Split Bill")
        XCTAssertTrue(splitBillTab.waitForExistence(timeout: patience))
        splitBillTab.tap()
        let total = app.textFields["total-bill-amount"]
        let banner = app.descendants(matching: .any)["receipt-draft-banner"]
        let totalOnlyNote = NSPredicate(format: "label BEGINSWITH %@", "Only the total was read.")

        func scan(expectingTotal expected: String) throws {
            let scan = app.buttons["scan-receipt"].firstMatch
            for _ in 0..<4 where !scan.isHittable { app.scrollViews.firstMatch.swipeDown() }
            scan.tap()
            if app.buttons["Choose from Photos"].waitForExistence(timeout: 1) {
                app.buttons["Choose from Photos"].tap()
            }
            let filled = NSPredicate(format: "value == %@", expected)
            let read = expectation(for: filled, evaluatedWith: total)
            if XCTWaiter().wait(for: [read], timeout: 60) != .completed {
                if app.alerts.firstMatch.exists || app.staticTexts.matching(totalOnlyNote).firstMatch.exists {
                    throw XCTSkip("Apple Intelligence isn't available on this simulator.")
                }
                XCTFail("Expected a total of \(expected), got \(total.value as? String ?? "nothing")")
            }
            XCTAssertTrue(banner.waitForExistence(timeout: patience))
            // The total alone is right, but the checks below need the model's
            // reading of tips and items.
            if app.staticTexts.matching(totalOnlyNote).firstMatch.exists {
                throw XCTSkip("The on-device model couldn't run on this simulator; the total was read without it.")
            }
        }

        // C01: the bill leaves the tip blank, so nothing is chosen for the payer.
        try scan(expectingTotal: "42.51")
        let hint = app.descendants(matching: .any)["tip-undecided-hint"]
        for _ in 0..<4 where !hint.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(hint.exists)
        XCTAssertTrue(app.staticTexts["Not chosen"].exists)
        XCTAssertTrue(app.staticTexts["Before tip"].exists)
        XCTAssertTrue(app.staticTexts["$21.26"].exists, "$42.51 between 2 before the tip")
        // The receipt's tip guide becomes the choices: 18% and 20% with its amounts.
        XCTAssertFalse(app.buttons["10%"].exists)
        app.buttons["18%, $7.02"].tap()
        XCTAssertTrue(app.staticTexts["$7.02"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["20%, $7.80"].exists)
        XCTAssertTrue(app.staticTexts["From the receipt’s tip guide"].exists)
        XCTAssertFalse(hint.exists)
        attachScreenshot(named: "C01 tip chosen after scan")

        // C01a: this restaurant figures its tip guide on the total after tax;
        // the choices are its own, so the split matches the slip exactly.
        try scan(expectingTotal: "44.10")
        let eighteen = app.buttons["18%, $7.94"]
        for _ in 0..<4 where !eighteen.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(app.buttons["15%, $6.62"].exists)
        XCTAssertTrue(app.buttons["20%, $8.82"].exists)
        eighteen.tap()
        XCTAssertTrue(app.staticTexts["$7.94"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["$26.02"].exists, "($44.10 + $7.94) between 2")
        attachScreenshot(named: "C01a tip guide after tax")

        // C02: the charged tip becomes a fixed tip and isn't counted twice.
        try scan(expectingTotal: "52.26")
        let fixedTip = app.textFields["Fixed tip amount"]
        for _ in 0..<4 where !fixedTip.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(fixedTip.exists)
        XCTAssertTrue(app.staticTexts["$30.63"].exists, "($52.26 + $9.00) between 2")
        attachScreenshot(named: "C02 charged tip")

        // C03: a grocery receipt sets the tip to None.
        try scan(expectingTotal: "78.02")
        for _ in 0..<4 where !app.staticTexts["$39.01"].isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(app.staticTexts["$39.01"].exists, "$78.02 between 2 with no tip")
        XCTAssertFalse(app.staticTexts["Before tip"].exists)
        attachScreenshot(named: "C03 grocery without tip")

        // C04: recording my share carries the share, category, and store.
        app.buttons["Record My Share"].tap()
        let amount = app.textFields["expense-amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        XCTAssertEqual(amount.value as? String, "39.01")
        if app.keyboards.element.exists { showWholeForm() }
        XCTAssertTrue(app.staticTexts["Grocery"].exists || app.buttons["Grocery"].exists)
        let note = app.descendants(matching: .any)["expense-note"]
        XCTAssertTrue((note.value as? String ?? "").hasPrefix("Green Basket Market"))
        attachScreenshot(named: "C04 record my share")
        app.buttons["Cancel"].tap()

        // C05: Clear Form empties the total, the banner, and the tip.
        let reset = app.buttons["Start a new split"]
        XCTAssertTrue(reset.waitForExistence(timeout: patience))
        reset.tap()
        app.alerts.buttons["Clear Form"].tap()
        XCTAssertTrue(banner.waitForNonExistence(timeout: patience))
        XCTAssertEqual(total.value as? String ?? "", "0", "The empty field shows its placeholder")
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testSettingsExposesICloudAndPrivateBackupActions() throws {
        let settingsTab = navigationButton(named: "Settings")
        XCTAssertTrue(settingsTab.waitForExistence(timeout: patience))
        settingsTab.tap()

        XCTAssertTrue(app.buttons["refresh-icloud-status"].waitForExistence(timeout: patience))
        // On a short screen, such as the one outside of iPhone Duo, the backup
        // is a little further down.
        if app.windows.firstMatch.frame.height < 700, !app.buttons["create-json-backup"].exists {
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(app.buttons["create-json-backup"].exists)

        // Privacy settings are intentionally placed before backup controls.
        // Scroll like a person would, then assert the restore action is still
        // discoverable and reachable rather than assuming it fits above the
        // fold on every supported phone size.
        app.collectionViews.firstMatch.swipeUp()
        XCTAssertTrue(app.buttons["restore-json-backup"].waitForExistence(timeout: patience))

        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Settings Data Safety"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testReplacingNeedsASafetyBackup() throws {
        app.terminate()
        app.launchArguments += ["-seed-demo-data"]
        app.launch()
        try RestoreSteps(app: app, patience: patience).check()
    }

    /// iOS dims the tab bar while a form is open. On iOS 26 its icons stayed
    /// gray afterwards when Settings had its navigation inside itself.
    @MainActor
    func testTabIconsAreDarkAgainAfterAForm() throws {
        // Category limits need the budget. As arguments, nothing is stored.
        app.terminate()
        app.launchArguments += ["-isBudgetEnabled", "YES", "-budgetAmount", "650"]
        app.launch()
        navigationButton(named: "Settings").tap()
        let limits = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Category Limits'")).firstMatch
        let home = app.tabBars.buttons["Home"], done = app.buttons["Done"].firstMatch
        XCTAssertTrue(limits.waitForExistence(timeout: patience))
        try XCTSkipUnless(home.exists, "Needs a tab bar at the bottom")
        Thread.sleep(forTimeInterval: 1.5)
        let before = try darkest(in: home.frame)
        limits.tap()
        XCTAssertTrue(done.waitForExistence(timeout: patience))
        Thread.sleep(forTimeInterval: 1)
        done.tap()
        XCTAssertTrue(done.waitForNonExistence(timeout: patience))
        Thread.sleep(forTimeInterval: 2.5)
        XCTAssertEqual(try darkest(in: home.frame), before, accuracy: 25)
    }

    /// The darkest point of the icon in the upper part of a tab, from 0 to 255.
    @MainActor
    private func darkest(in tab: CGRect) throws -> Int {
        let screen = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage), scale = CGFloat(screen.width) / app.frame.width
        let icon = try XCTUnwrap(screen.cropping(to: CGRect(x: tab.minX * scale, y: tab.minY * scale, width: tab.width * scale, height: tab.height * scale * 0.62)))
        var pixels = [UInt8](repeating: 0, count: icon.width * icon.height)
        let context = CGContext(data: &pixels, width: icon.width, height: icon.height, bitsPerComponent: 8, bytesPerRow: icon.width,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
        try XCTUnwrap(context).draw(icon, in: CGRect(x: 0, y: 0, width: icon.width, height: icon.height))
        return Int(pixels.min() ?? 0)
    }

    @MainActor
    func testAboutDailySpendOpensOnFirstTap() throws {
        let settingsTab = navigationButton(named: "Settings")
        XCTAssertTrue(settingsTab.waitForExistence(timeout: patience))
        settingsTab.tap()

        let about = app.buttons["about-dailyspend"]
        for _ in 0..<4 where !about.exists {
            app.collectionViews.firstMatch.swipeUp()
        }
        XCTAssertTrue(about.waitForExistence(timeout: patience))

        about.tap()
        XCTAssertTrue(app.navigationBars["About DailySpend"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["DailySpend"].exists)

        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "About DailySpend"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    func testDebugDemoDataMakesDashboardAndInsightsTestable() throws {
        // The sample-data path is Debug-only, opt-in, and requires an empty
        // store. UI tests run in memory, so this cannot touch a person's data.
        app.terminate()
        app.launchArguments = ["-ui-testing", "-seed-demo-data", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()

        XCTAssertTrue(app.staticTexts["Recent Transactions"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.buttons["Export expenses"].exists)

        let homeAttachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        homeAttachment.name = "Sample Dashboard"
        homeAttachment.lifetime = .keepAlways
        add(homeAttachment)

        let insightsTab = navigationButton(named: "Insights")
        XCTAssertTrue(insightsTab.waitForExistence(timeout: patience))
        insightsTab.tap()
        XCTAssertTrue(app.navigationBars["Insights"].waitForExistence(timeout: patience))

        // A quick look at this month on top: a big more-or-less number and one short line.
        XCTAssertTrue(app.descendants(matching: .any)["insights-glance"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.descendants(matching: .any)["insights-first-month"].exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' So Far'")).firstMatch.exists)
        let headline = app.staticTexts["insights-headline"]
        XCTAssertTrue(headline.label.hasSuffix(" more") || headline.label.hasSuffix(" less"), headline.label)
        XCTAssertTrue(app.staticTexts["than this time last month"].exists)
        XCTAssertTrue(app.descendants(matching: .any)["insights-quick-line"].label.hasPrefix("You’ve spent"))
        XCTAssertFalse(app.staticTexts["insights-summary-text"].exists, "The long summary waits under Details")
        XCTAssertTrue(app.descendants(matching: .any)["trend-period-total"].exists, "The graph shows the period's total and change")
        sleep(3)

        let insightsAttachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        insightsAttachment.name = "Sample Insights"
        insightsAttachment.lifetime = .keepAlways
        add(insightsAttachment)

        app.buttons["Details"].tap()
        XCTAssertTrue(app.staticTexts["insights-summary-text"].waitForExistence(timeout: patience))
        sleep(1)
        attachScreenshot(named: "Sample Insights, details")
        app.buttons["Details"].tap()
        // The buttons below move up while the details fold away.
        XCTAssertTrue(app.staticTexts["insights-summary-text"].waitForNonExistence(timeout: patience))
        sleep(1)

        // The period buttons drive the graph; the glance stays on this month.
        let total = app.descendants(matching: .any)["trend-period-total"], thisMonthTotal = total.label
        app.buttons["Last Month"].tap()
        let changed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == true AND label != %@", thisMonthTotal), object: total)
        XCTAssertEqual(XCTWaiter.wait(for: [changed], timeout: patience), .completed, "Last month shows its own total, not \(thisMonthTotal)")
        XCTAssertTrue(headline.label.hasSuffix(" more") || headline.label.hasSuffix(" less"))
        sleep(1)
        attachScreenshot(named: "Sample Insights, last month")
    }

    /// Someone in their first month sees this month's spending, not a
    /// comparison with nothing.
    @MainActor
    func testInsightsWelcomesAFirstMonth() throws {
        let add = app.buttons["Add expense"]
        XCTAssertTrue(add.waitForExistence(timeout: patience))
        add.tap()
        showWholeForm()
        let words = app.textViews["quick-entry-field"].exists ? app.textViews["quick-entry-field"] : app.textFields["quick-entry-field"]
        XCTAssertTrue(words.waitForExistence(timeout: patience))
        words.tap()
        words.typeText("Lunch at KFC 25")
        app.buttons["quick-entry-submit"].tap()
        let amount = app.textFields["expense-amount"]
        wait(for: [expectation(for: NSPredicate(format: "value == %@", "25.00"), evaluatedWith: amount)], timeout: patience)
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts["-$25.00"].waitForExistence(timeout: patience))

        navigationButton(named: "Insights").tap()
        XCTAssertTrue(app.descendants(matching: .any)["insights-glance"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.descendants(matching: .any)["insights-first-month"].exists)
        XCTAssertEqual(app.staticTexts["insights-headline"].label, "$25", "A first month shows its total, not a change from zero")
        let quickLine = app.descendants(matching: .any)["insights-quick-line"].label
        XCTAssertTrue(quickLine.contains("1 expense") && quickLine.contains("Most on Food"), quickLine)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH ' So Far'")).firstMatch.exists)
        sleep(1)
        attachScreenshot(named: "Insights in a first month")
    }

    @MainActor
    func testNumericExpenseKeyboardHasAnAccessibleDismissAction() throws {
        let addExpense = app.buttons["Add expense"]
        XCTAssertTrue(addExpense.waitForExistence(timeout: patience))
        addExpense.tap()

        let amountField = app.textFields["expense-amount"].firstMatch
        XCTAssertTrue(amountField.waitForExistence(timeout: patience))
        amountField.tap()

        let dismissKeyboard = app.buttons["keyboard-dismiss"]
        XCTAssertTrue(dismissKeyboard.waitForExistence(timeout: patience))

        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "Keyboard Dismiss Control"
        attachment.lifetime = .keepAlways
        add(attachment)

        dismissKeyboard.tap()
        XCTAssertFalse(app.keyboards.element.waitForExistence(timeout: 2))

        app.buttons["Cancel"].tap()
    }

    /// Tester feedback on 2.0 (16): with Quick Add above the amount, the number
    /// pad hid the categories. Typing an amount brings them back into view.
    @MainActor
    func testCategoriesStayAboveTheKeyboardWhileTypingAnAmount() throws {
        let add = app.buttons["Add expense"]
        XCTAssertTrue(add.waitForExistence(timeout: patience))
        add.tap()
        let amount = app.textFields["expense-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        amount.tap()
        amount.typeText("12")
        showWholeForm()
        // A category in the grid's first row (the button's label includes its name).
        // On the smallest iPhones the icons sit above Save and the names just under it.
        let grocery = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Grocery")).firstMatch
        let save = app.buttons["Save"]
        let visible = expectation(for: NSPredicate { _, _ in
            grocery.exists && save.exists && grocery.frame.midY < save.frame.minY && grocery.isHittable
        }, evaluatedWith: nil)
        // Hosted CI simulators can take several seconds per UI snapshot.
        wait(for: [visible], timeout: patience)
        XCTAssertTrue(amount.isHittable, "The amount being typed stays in view")
        attachScreenshot(named: "Categories above the keyboard")
        grocery.tap()
    }

    /// The keyboard comes up with New Expense, every time it opens.
    @MainActor
    func testTheKeyboardComesWithNewExpense() throws {
        let add = app.buttons["Add expense"], cancel = app.buttons["Cancel"]
        for number in 1...5 {
            XCTAssertTrue(add.waitForExistence(timeout: patience))
            add.tap()
            XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience), "Opening \(number)")
            XCTAssertEqual(app.textFields["expense-amount"].firstMatch.value(forKey: "hasKeyboardFocus") as? Bool, true, "It types into the amount")
            // A closed iPhone Duo slides the bar away for the keyboard.
            if !cancel.waitForExistence(timeout: 2) { app.scrollViews.firstMatch.swipeDown() }
            cancel.tap()
            XCTAssertTrue(cancel.waitForNonExistence(timeout: patience))
        }
    }

    /// What is on screen is what gets saved, also after digits are deleted.
    @MainActor
    func testTheAmountOnScreenIsTheAmountSaved() throws {
        let add = app.buttons["Add expense"]
        XCTAssertTrue(add.waitForExistence(timeout: patience))
        add.tap()
        let amount = app.textFields["expense-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        amount.tap()
        amount.typeText("1234.5")
        XCTAssertEqual(amount.value as? String, "1234.5", "Nothing is redrawn while typing")
        app.buttons["keyboard-dismiss"].tap()
        waitForAmount("1,234.50")

        // Delete from the end until 1,2 is left. 2.0 saved that as 1.00.
        tapEndOfAmount()
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 5))
        waitForAmount("1,2")
        app.buttons["keyboard-dismiss"].tap()
        waitForAmount("12.00")

        // Not a number: it can't be saved as the part before it.
        tapEndOfAmount()
        amount.typeText(".5")
        XCTAssertFalse(app.buttons["Save"].isEnabled, "12.00.5 isn't an amount")

        // A third decimal is rounded to the amount shown, which can be saved.
        amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4) + "345")
        waitForAmount("12.345")
        app.buttons["keyboard-dismiss"].tap()
        waitForAmount("12.35")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["DailySpend"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["-$12.35"].waitForExistence(timeout: patience))
    }

    /// Budgets, prices, taxes, and tips also keep what is typed. 2.0 could
    /// save the "1,2" left of 1,234.5 as 1.
    @MainActor
    func testEveryNumberFieldKeepsWhatIsTyped() throws {
        /// Types 1234.5, then deletes from the end until 1,2 is left.
        func check(_ field: XCUIElement, _ name: String) {
            field.tap()
            field.typeText("1234.5")
            XCTAssertEqual(field.value as? String, "1234.5", "\(name): nothing is redrawn while typing")
            app.buttons["keyboard-dismiss"].tap()
            waitForValue("1,234.5", of: field, name)
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 4))
            waitForValue("1,2", of: field, name)
            app.buttons["keyboard-dismiss"].tap()
            waitForValue("12", of: field, name)
        }

        navigationButton(named: "Split Bill").tap()
        app.segmentedControls["split-mode-picker"].buttons["By Item"].tap()
        let tax = app.textFields["Tax amount"]
        for _ in 0..<4 where !tax.isHittable { app.scrollViews.firstMatch.swipeUp() }
        check(tax, "Tax")
        app.buttons["tip-custom"].tap()
        // While the keyboard goes, a slow Mac can miss the first tap.
        let fixed = app.textFields["Fixed tip amount"]
        for _ in 0..<3 where !fixed.exists {
            app.segmentedControls["custom-tip-type"].buttons.element(boundBy: 1).tap()
            _ = fixed.waitForExistence(timeout: 5)
        }
        check(fixed, "Fixed tip")
        app.segmentedControls["custom-tip-type"].buttons.element(boundBy: 0).tap()
        let percentage = app.textFields["Tip percentage"]
        percentage.tap()
        percentage.typeText("18")
        app.buttons["keyboard-dismiss"].tap()
        waitForValue("18", of: percentage, "Tip percentage")
        attachScreenshot(named: "Number fields in By Item")

        navigationButton(named: "Settings").tap()
        let budgetSwitch = app.switches.matching(NSPredicate(format: "label CONTAINS[c] 'budget'")).firstMatch
        for _ in 0..<4 where !budgetSwitch.isHittable { app.swipeUp() }
        let budget = app.textFields["budget-amount"]
        if !budget.exists { budgetSwitch.switches.firstMatch.tap() }
        XCTAssertTrue(budget.waitForExistence(timeout: patience))
        budget.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        budget.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
        XCTAssertEqual(budget.value as? String, "0", "Empty, showing its placeholder")
        check(budget, "Budget")
        // Text that isn't a number changes nothing; it used to save 0.
        budget.coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
        budget.typeText("..5")
        waitForValue("12..5", of: budget, "Budget")
        app.buttons["keyboard-dismiss"].tap()
        waitForValue("12", of: budget, "Budget")
        attachScreenshot(named: "Number fields in Settings")
        budgetSwitch.switches.firstMatch.tap()
    }

    /// With Settings > Number Format set to 1.234,56, looking at an amount in
    /// Edit must not change it.
    @MainActor
    func testEditKeepsAnAmountWithAnotherNumberFormat() throws {
        app.terminate()
        app.launchArguments += ["-AppleICUNumberSymbols", "{0 = \",\"; 1 = \".\"; 10 = \",\"; 17 = \".\";}"]
        app.launch()
        app.buttons["Add expense"].tap()
        let amount = app.textFields["expense-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        amount.tap()
        amount.typeText("57,5")
        app.buttons["keyboard-dismiss"].tap()
        waitForAmount("57,50")
        app.buttons["Save"].tap()

        let saved = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH '-$57'")).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: patience))
        let label = saved.label
        saved.tap()
        XCTAssertTrue(app.navigationBars["Edit Expense"].waitForExistence(timeout: patience))
        waitForAmount("57,50")
        tapEndOfAmount()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        app.buttons["keyboard-dismiss"].tap()
        waitForAmount("57,50")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.staticTexts[label].waitForExistence(timeout: patience))
    }

    @MainActor
    private func waitForValue(_ text: String, of field: XCUIElement, _ name: String, line: UInt = #line) {
        let shows = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: field)
        XCTAssertEqual(XCTWaiter.wait(for: [shows], timeout: patience), .completed, "\(name) shows \(field.value ?? "nothing"), not \(text)", line: line)
    }

    @MainActor
    private func waitForAmount(_ text: String, line: UInt = #line) {
        let amount = app.textFields["expense-amount"].firstMatch
        let shown = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", text), object: amount)
        XCTAssertEqual(XCTWaiter.wait(for: [shown], timeout: patience), .completed,
                       "Expected \(text), shows \(amount.value as? String ?? "nothing")", line: line)
    }

    @MainActor
    private func tapEndOfAmount() {
        app.textFields["expense-amount"].firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.98, dy: 0.5)).tap()
    }

    /// Quick Add and a scan replace an amount that is still being typed. The
    /// keypad closing afterwards must not bring the old text back.
    @MainActor
    func testFillingInReplacesAnAmountStillBeingTyped() throws {
        app.terminate()
        app.launchArguments += ["-quickAddUsed", "NO", "-ui-test-receipt"]
        app.launch()
        app.buttons["Add expense"].tap()
        let amount = app.textFields["expense-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience), "The keypad is ready for an amount")
        amount.typeText("5")
        sleep(1) // Typing scrolls the categories into view.
        if isClosedDuo {
            // There, the keypad goes first, and Quick Add is above the amount.
            showWholeForm()
            app.scrollViews.firstMatch.swipeDown()
            XCTAssertTrue(app.buttons["quick-example-1"].isHittable)
        } else {
            let title = app.staticTexts["Amount"].firstMatch
            title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.05, thenDragTo: title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                    .withOffset(CGVector(dx: 0, dy: 130)))
            sleep(1)
            XCTAssertTrue(app.keyboards.element.exists, "Still typing the amount")
            waitForAmount("5")
        }
        app.buttons["quick-example-1"].tap()
        waitForAmount("12.00")
        XCTAssertTrue(app.buttons["Save"].isEnabled)

        tapEndOfAmount()
        XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: patience))
        amount.typeText("7")
        app.buttons["Scan Receipt"].tap()
        if app.buttons["Choose from Photos"].waitForExistence(timeout: 1) {
            app.buttons["Choose from Photos"].tap()
        }
        XCTAssertTrue(app.descendants(matching: .any)["receipt-draft-banner"].waitForExistence(timeout: patience))
        waitForAmount("42.51")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["DailySpend"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["-$42.51"].waitForExistence(timeout: patience))
    }

    @MainActor
    private func addLongNoteExpense() throws {
        app.buttons["Add expense"].tap()
        let amount = app.textFields["expense-amount"].firstMatch
        XCTAssertTrue(amount.waitForExistence(timeout: patience))
        amount.tap()
        amount.typeText("57.50")
        let dismissKeyboard = app.buttons["keyboard-dismiss"]
        if dismissKeyboard.exists { dismissKeyboard.tap() }
        let note = app.descendants(matching: .any).matching(identifier: "expense-note").firstMatch
        for _ in 0..<4 where !note.isHittable { app.scrollViews.firstMatch.swipeUp() }
        XCTAssertTrue(note.isHittable)
        note.tap()
        note.typeText("Split with 2 people · Total $115.00\nMy share $57.50\nDinner with friends and several shared dishes.")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.navigationBars["DailySpend"].waitForExistence(timeout: patience))
    }

    @MainActor
    func testTransactionCardOpensOnFirstTapAcrossItsEntireArea() throws {
        try addLongNoteExpense()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "transaction-")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: patience))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "Expanded transaction note"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        // Closed, iPhone Duo keeps its tabs in a column on the right, over the
        // end of the row. The card itself ends before it.
        let window = app.windows.firstMatch.frame, tab = navigationButton(named: "Home").frame
        let right = 0.92 * (tab.minX > window.midX ? tab.minX / window.width : 1)
        for point in [CGVector(dx: right, dy: 0.85), CGVector(dx: 0.15, dy: 0.2),
                      CGVector(dx: 0.55, dy: 0.5), CGVector(dx: right, dy: 0.85), CGVector(dx: 0.5, dy: 0.5)] {
            row.coordinate(withNormalizedOffset: point).tap()
            XCTAssertTrue(app.navigationBars["Edit Expense"].waitForExistence(timeout: patience))
            app.buttons["Cancel"].tap()
            XCTAssertTrue(app.navigationBars["DailySpend"].waitForExistence(timeout: patience))
        }
        row.swipeLeft()
        let deletion = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        deletion.name = "Destructive swipe action"
        deletion.lifetime = .keepAlways
        add(deletion)
    }

    @MainActor
    func testWidgetQuickAddWaitsForExistingEditToDismiss() throws {
        try addLongNoteExpense()
        let row = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "transaction-")).firstMatch
        row.tap()
        XCTAssertTrue(app.navigationBars["Edit Expense"].waitForExistence(timeout: patience))
        // XCUIApplication.open relaunches the app and destroys its in-memory
        // test store/draft. Deliver a real warm URL through the system instead.
        XCUIDevice.shared.system.open(URL(string: "dailyspend://add")!)
        XCUIDevice.shared.system.open(URL(string: "dailyspend://add")!)
        XCTAssertTrue(app.navigationBars["Edit Expense"].exists)
        XCTAssertFalse(app.navigationBars["New Expense"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: patience))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.navigationBars["DailySpend"].waitForExistence(timeout: patience))
        XCTAssertEqual(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "transaction-")).count, 1)
    }

    @MainActor
    func testAboutRemainsReadableAtAccessibilityTextSize() throws {
        app.terminate()
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        app.launch()
        navigationButton(named: "Settings").tap()
        let about = app.buttons["about-dailyspend"]
        for _ in 0..<8 where !about.isHittable { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(about.isHittable)
        about.tap()
        XCTAssertTrue(app.navigationBars["About DailySpend"].waitForExistence(timeout: patience))
        let screenshot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        screenshot.name = "About accessibility text"
        screenshot.lifetime = .keepAlways
        add(screenshot)
        let support = app.buttons["contact-support"]
        for _ in 0..<12 where !support.isHittable { app.collectionViews.firstMatch.swipeUp() }
        XCTAssertTrue(support.isHittable)
    }

    // MARK: - 2.0 tour

    private enum WhatsNewArgument {
        static let show = "-show-whats-new"
    }

    private func launchTour(_ extra: [String] = [], language: String = "en", locale: String = "en_US") {
        app.terminate()
        app.launchArguments = ["-ui-testing", WhatsNewArgument.show, "-AppleLanguages", "(\(language))", "-AppleLocale", locale] + extra
        app.launch()
    }

    /// Walks every page, saving a screenshot of each, and returns the titles.
    @discardableResult
    private func walkTour(named name: String, pages: Int) -> [String] {
        var titles: [String] = []
        let tour = app.otherElements["whats-new"]
        for page in 1...pages {
            // Each page's title is its own; wait for the new one to settle.
            let title = app.staticTexts.matching(identifier: "whats-new-title").allElementsBoundByIndex
                .first { $0.isHittable }
            titles.append(title?.label ?? "")
            Thread.sleep(forTimeInterval: 2.6)
            attachScreenshot(named: "\(name) \(page)")
            let next = app.buttons["whats-new-continue"]
            if page < pages {
                XCTAssertTrue(next.waitForExistence(timeout: patience))
                next.tap()
                Thread.sleep(forTimeInterval: 0.6)
            }
        }
        XCTAssertTrue(tour.exists)
        return titles
    }

    @MainActor
    func testWhatsNewWelcomesANewInstall() throws {
        launchTour()
        XCTAssertTrue(app.staticTexts["Spending, made clear"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.buttons["whats-new-back-up"].exists)

        let titles = walkTour(named: "Welcome tour", pages: isClosedDuo ? 7 : 6)
        XCTAssertEqual(titles, [
            "Spending, made clear", "Scan a receipt", "Split a bill from the receipt",
            "Add in plain words", "Siri, Shortcuts, and Controls", "Your month at a glance"
        ] + (isClosedDuo ? ["Made for iPhone Duo"] : []))
        XCTAssertEqual(app.buttons["whats-new-continue"].label, "Get Started")
        XCTAssertTrue(app.staticTexts["You can see this again in Settings."].exists)
        app.buttons["whats-new-continue"].tap()

        XCTAssertTrue(app.buttons["add-first-expense"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.otherElements["whats-new"].exists)
    }

    @MainActor
    func testWhatsNewOffersABackupAfterAnUpdate() throws {
        launchTour(["-seed-demo-data"])
        let backUp = app.buttons["whats-new-back-up"]
        XCTAssertTrue(backUp.waitForExistence(timeout: patience))
        let title = app.staticTexts.matching(identifier: "whats-new-title").firstMatch
        XCTAssertTrue(title.label.hasPrefix("Your ") && title.label.hasSuffix(" expenses are all here"), title.label)
        Thread.sleep(forTimeInterval: 2.6)
        attachScreenshot(named: "Update tour 1 backup")

        // Back Up Now opens the same encrypted backup as Settings.
        backUp.tap()
        XCTAssertTrue(app.navigationBars["Encrypt Backup"].waitForExistence(timeout: patience))
        attachScreenshot(named: "Update tour backup passphrase")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(backUp.waitForExistence(timeout: patience))

        app.buttons["whats-new-not-now"].tap()
        XCTAssertTrue(app.staticTexts["Scan a receipt"].waitForExistence(timeout: patience))
        XCTAssertTrue(app.staticTexts["NEW IN 2.0"].exists)
        app.buttons["whats-new-skip"].tap()
        XCTAssertTrue(app.staticTexts["Recent Transactions"].waitForExistence(timeout: patience))
    }

    @MainActor
    func testWhatsNewWaitsWhenAWidgetOpensTheApp() throws {
        app.terminate()
        app.launchArguments += [WhatsNewArgument.show]
        app.open(URL(string: "dailyspend://add")!)
        XCTAssertTrue(app.navigationBars["New Expense"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.otherElements["whats-new"].exists)
        app.buttons["Cancel"].tap()
        // Still this visit: the tour waits for the next ordinary launch.
        XCTAssertTrue(app.navigationBars["DailySpend"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.otherElements["whats-new"].waitForExistence(timeout: 2))
    }

    @MainActor
    func testWhatsNewCanBeOpenedAgainFromSettings() throws {
        // Ordinary test launches never show the tour by themselves.
        XCTAssertFalse(app.otherElements["whats-new"].waitForExistence(timeout: 2))
        navigationButton(named: "Settings").tap()
        let replay = app.buttons["whats-new-replay"]
        // It sits near the end of Settings, below the first screen.
        for _ in 0..<6 where !replay.isHittable { app.swipeUp() }
        XCTAssertTrue(replay.waitForExistence(timeout: patience))
        replay.tap()
        XCTAssertTrue(app.staticTexts["Scan a receipt"].waitForExistence(timeout: patience))
        XCTAssertFalse(app.buttons["whats-new-back-up"].exists)
        app.buttons["whats-new-skip"].tap()
        XCTAssertTrue(replay.waitForExistence(timeout: patience))
    }

    @MainActor
    func testWhatsNewInChinese() throws {
        launchTour(["-seed-demo-data"], language: "zh-Hans", locale: "zh_CN")
        XCTAssertTrue(app.buttons["whats-new-back-up"].waitForExistence(timeout: patience))
        Thread.sleep(forTimeInterval: 2.6)
        attachScreenshot(named: "Chinese tour 1")
        app.buttons["whats-new-not-now"].tap()
        walkTour(named: "Chinese tour", pages: isClosedDuo ? 6 : 5)
        XCTAssertEqual(app.buttons["whats-new-continue"].label, "开始使用")
    }

    @MainActor
    func testWhatsNewAtTheLargestTextSize() throws {
        launchTour(["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"])
        XCTAssertTrue(app.buttons["whats-new-continue"].waitForExistence(timeout: patience))
        Thread.sleep(forTimeInterval: 2.6)
        attachScreenshot(named: "Tour largest text 1")
        app.buttons["whats-new-continue"].tap()
        Thread.sleep(forTimeInterval: 2.6)
        attachScreenshot(named: "Tour largest text 2")
        XCTAssertTrue(app.buttons["whats-new-continue"].isHittable)
    }
}
