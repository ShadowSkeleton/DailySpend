import SwiftData
import XCTest
@testable import DailySpend

/// When the one-time 2.0 tour shows, and which version of it. Each test uses
/// its own preferences suite, never the app's.
@MainActor
final class WhatsNewTests: XCTestCase {
    private var defaults: UserDefaults!
    private var widgetDefaults: UserDefaults!
    private var suites: [String] = []

    override func setUp() {
        super.setUp()
        defaults = makeSuite()
        widgetDefaults = makeSuite()
    }

    override func tearDown() {
        suites.forEach { UserDefaults.standard.removePersistentDomain(forName: $0) }
        super.tearDown()
    }

    private func makeSuite() -> UserDefaults {
        let name = "WhatsNewTests.\(UUID().uuidString)"
        suites.append(name)
        return UserDefaults(suiteName: name)!
    }

    func testANewInstallGetsTheWelcomeTour() {
        WhatsNew.recordEarlierUse(defaults: defaults, widgetDefaults: widgetDefaults)

        XCTAssertTrue(WhatsNew.needsTour(defaults: defaults, arguments: [], isTesting: false))
        XCTAssertEqual(WhatsNew.kind(expenseCount: 0, defaults: defaults), .welcome)
        XCTAssertEqual(WhatsNew.pages(for: .welcome).first, .welcome)
        XCTAssertFalse(WhatsNew.pages(for: .welcome).contains(.backup))
    }

    func testAnyPreference1Point0WroteMeansAnUpdate() {
        for key in WhatsNew.earlierUseKeys {
            let defaults = makeSuite()
            defaults.set(false, forKey: key)
            WhatsNew.recordEarlierUse(defaults: defaults, widgetDefaults: makeSuite())
            XCTAssertEqual(WhatsNew.kind(expenseCount: 0, defaults: defaults), .upgrade(expenseCount: 0), key)
        }
    }

    func testAWidgetSnapshotMeansAnUpdate() {
        widgetDefaults.set(Data(), forKey: WidgetSnapshot.storageKey)
        WhatsNew.recordEarlierUse(defaults: defaults, widgetDefaults: widgetDefaults)
        XCTAssertEqual(WhatsNew.kind(expenseCount: 0, defaults: defaults), .upgrade(expenseCount: 0))
    }

    func testRecordsOnThisPhoneMeanAnUpdateWithTheirCount() {
        WhatsNew.recordEarlierUse(defaults: defaults, widgetDefaults: widgetDefaults)
        let kind = WhatsNew.kind(expenseCount: 128, defaults: defaults)
        XCTAssertEqual(kind, .upgrade(expenseCount: 128))
        XCTAssertEqual(WhatsNew.pages(for: kind).first, .backup)
    }

    /// 2.0's own first launch writes preferences; a second launch before the
    /// tour is finished must still treat a new install as new.
    func testTheFirstLaunchDecidesOnce() {
        WhatsNew.recordEarlierUse(defaults: defaults, widgetDefaults: widgetDefaults)
        defaults.set(false, forKey: DailySpendApp.cloudKitStoreFallbackKey)
        WhatsNew.recordEarlierUse(defaults: defaults, widgetDefaults: widgetDefaults)
        XCTAssertEqual(WhatsNew.kind(expenseCount: 0, defaults: defaults), .welcome)
    }

    func testFinishingTheTourShowsItOnlyOnce() {
        defaults.set(false, forKey: DailySpendApp.cloudKitStoreFallbackKey)
        WhatsNew.recordEarlierUse(defaults: defaults, widgetDefaults: widgetDefaults)
        WhatsNew.markSeen(defaults: defaults)

        XCTAssertFalse(WhatsNew.needsTour(defaults: defaults, arguments: [], isTesting: false))
        XCTAssertNil(defaults.object(forKey: WhatsNew.earlierUseKey))
        // A later launch doesn't record anything again.
        WhatsNew.recordEarlierUse(defaults: defaults, widgetDefaults: widgetDefaults)
        XCTAssertNil(defaults.object(forKey: WhatsNew.earlierUseKey))
    }

    func testAutomatedRunsOnlySeeItWhenAsked() {
        XCTAssertFalse(WhatsNew.needsTour(defaults: defaults, arguments: [], isTesting: true))
        XCTAssertTrue(WhatsNew.needsTour(defaults: defaults, arguments: [WhatsNew.showArgument], isTesting: true))
    }

    func testReplayFromSettingsShowsOnlyTheFeatures() {
        XCTAssertEqual(WhatsNew.pages(for: .replay), [.scan, .split, .quickAdd, .siri, .insights])
    }

    // MARK: iPhone Duo, since 2.1

    private func tour(isDuo: Bool, expenses: Int = 0, defaults: UserDefaults) -> WhatsNew.Kind? {
        WhatsNew.tour(isDuo: isDuo, expenseCount: expenses, defaults: defaults, arguments: [], isTesting: false)
    }

    func testWhoeverSawTheTourSeesNothingNewOnOtherPhones() {
        WhatsNew.markSeen(defaults: defaults)
        XCTAssertNil(tour(isDuo: false, expenses: 12, defaults: defaults))
    }

    func testWhoeverSawTheTourGetsTheDuoPageOnce() {
        WhatsNew.markSeen(defaults: defaults)
        XCTAssertEqual(tour(isDuo: true, expenses: 12, defaults: defaults), .duo)
        XCTAssertEqual(WhatsNew.pages(for: .duo, isDuo: true), [.duo])
        WhatsNew.markSeen(isDuo: true, defaults: defaults)
        XCTAssertNil(tour(isDuo: true, expenses: 12, defaults: defaults))
    }

    func testComingFrom1Point0StillStartsWithTheBackup() {
        defaults.set(false, forKey: DailySpendApp.cloudKitStoreFallbackKey)
        WhatsNew.recordEarlierUse(defaults: defaults, widgetDefaults: widgetDefaults)
        for isDuo in [false, true] {
            let kind = tour(isDuo: isDuo, expenses: 128, defaults: defaults)
            XCTAssertEqual(kind, .upgrade(expenseCount: 128))
            XCTAssertEqual(WhatsNew.pages(for: .upgrade(expenseCount: 128), isDuo: isDuo).first, .backup)
            XCTAssertEqual(WhatsNew.pages(for: .upgrade(expenseCount: 128), isDuo: isDuo).contains(.duo), isDuo)
        }
        // Its last page was about iPhone Duo, so that is done as well.
        WhatsNew.markSeen(isDuo: true, defaults: defaults)
        XCTAssertNil(tour(isDuo: true, expenses: 128, defaults: defaults))
    }

    func testANewPersonGetsTheWelcomeOnAnyPhone() {
        WhatsNew.recordEarlierUse(defaults: defaults, widgetDefaults: widgetDefaults)
        for isDuo in [false, true] {
            XCTAssertEqual(tour(isDuo: isDuo, defaults: defaults), .welcome)
            XCTAssertEqual(WhatsNew.pages(for: .welcome, isDuo: isDuo).last, isDuo ? .duo : .insights)
        }
    }

    /// Someone who moves to an iPhone Duo later finds out then.
    func testTheDuoPageWaitsForAnIPhoneDuo() {
        WhatsNew.markSeen(isDuo: false, defaults: defaults)
        XCTAssertNil(tour(isDuo: false, defaults: defaults))
        XCTAssertEqual(tour(isDuo: true, defaults: defaults), .duo)
    }

    func testAutomatedRunsNeverGetTheDuoPageByThemselves() {
        WhatsNew.markSeen(defaults: defaults)
        XCTAssertNil(WhatsNew.tour(isDuo: true, expenseCount: 1, defaults: defaults, arguments: [], isTesting: true))
    }

    // MARK: App Lock

    func testAppLockAsksByItselfOnlyUntilSomeoneSaysNo() {
        var prompt = AppLockPrompt()
        XCTAssertTrue(prompt.asksByItself, "At launch")
        prompt.ended(success: false)
        XCTAssertFalse(prompt.asksByItself, "Closing the sheet must not bring it back")
        prompt.appLeft()
        XCTAssertTrue(prompt.asksByItself, "Coming back from another app")
        prompt.ended(success: false)
        prompt.ended(success: true)
        XCTAssertTrue(prompt.asksByItself, "After Unlock, the next lock asks again")
        prompt.appLeft()
        prompt.ended(success: false, isInterrupted: true)
        XCTAssertTrue(prompt.asksByItself, "Leaving while Face ID asks is no answer")
    }

    /// The tour's backup is the same file Settings saves.
    func testTourBackupMatchesTheSettingsFormat() throws {
        let container = try ModelContainer(
            for: Expense.self, CategoryBudget.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
        let context = container.mainContext
        context.insert(Expense(amount: 12.5, category: "Food", note: "Lunch", date: Date()))
        try context.save()

        let settings = BackupSettings(isBudgetEnabled: true, budgetAmount: 500, alertThreshold: 100, dailyNotify: false, notifyTime: 0)
        let data = try AppBackup.data(from: context, settings: settings)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(AppBackup.self, from: data)
        XCTAssertEqual(backup.formatVersion, AppBackup.currentFormatVersion)
        XCTAssertEqual(backup.expenses.count, 1)
        XCTAssertEqual(backup.expenses.first?.amountMinorUnits, 1250)
        XCTAssertEqual(backup.settings?.budgetAmount, 500)

        let encrypted = try SecureBackupCodec.encrypt(data, passphrase: "correct horse battery")
        XCTAssertEqual(try SecureBackupCodec.decrypt(encrypted, passphrase: "correct horse battery"), data)
    }

    /// Files can't save two backups with one name, and never says so.
    func testEveryBackupHasANameOfItsOwn() {
        let first = Date(timeIntervalSince1970: 1_798_000_000)
        let names = [0, 1, 59].map { JSONBackupDocument.filename(prefix: "DailySpend_Before_Restore", date: first.addingTimeInterval($0)) }
        XCTAssertEqual(Set(names).count, 3)
        XCTAssertNotNil(names[0].range(of: #"^DailySpend_Before_Restore_\d{4}-\d\d-\d\d_\d{6}$"#, options: .regularExpression), names[0])
    }
}
