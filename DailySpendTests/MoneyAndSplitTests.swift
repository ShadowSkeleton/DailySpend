import Foundation
import SwiftData
import XCTest
import SwiftUI
@testable import DailySpend

@MainActor
final class MoneyAndSplitTests: XCTestCase {
    func testWalletBrandAssetLoadsAndAboutRenders() throws {
        let logo = try XCTUnwrap(UIImage(named: "DailySpendLogo"))
        XCTAssertEqual(logo.size.width, logo.size.height)
        XCTAssertGreaterThanOrEqual(logo.size.width * logo.scale, 1024)
        let renderer = ImageRenderer(content: Image("DailySpendLogo")
            .resizable().scaledToFit().frame(width: 60, height: 60)
            .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous)))
        renderer.scale = 3
        let image = try XCTUnwrap(renderer.uiImage)
        XCTAssertNotNil(image.pngData())
        let attachment = XCTAttachment(image: image)
        attachment.name = "Wallet logo at home screen size"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testReceiptParserPrefersPayableTotalOverSubtotal() {
        let amount = ReceiptAmountParser.bestAmount(from: [
            .init(text: "Subtotal 89.00", boundingBox: CGRect(x: 0.65, y: 0.42, width: 0.2, height: 0.03)),
            .init(text: "Sales Tax (8.25%) 7.34", boundingBox: CGRect(x: 0.65, y: 0.37, width: 0.2, height: 0.03)),
            .init(text: "Total 96.34", boundingBox: CGRect(x: 0.65, y: 0.30, width: 0.2, height: 0.03))
        ])

        XCTAssertEqual(amount, 96.34)
    }

    func testReceiptParserPrefersGrandTotalAndReadsCommaSeparatedCurrency() {
        let amount = ReceiptAmountParser.bestAmount(from: [
            .init(text: "Total 1,199.00", boundingBox: CGRect(x: 0.65, y: 0.38, width: 0.2, height: 0.03)),
            .init(text: "Grand Total $1,224.50", boundingBox: CGRect(x: 0.65, y: 0.28, width: 0.2, height: 0.03))
        ])

        XCTAssertEqual(amount, 1_224.50)
    }

    /// Phones without Apple Intelligence read the total with this parser, so
    /// European receipts with decimal commas must work too.
    func testReceiptParserReadsDecimalCommaTotals() {
        let euroCafe = ReceiptAmountParser.bestAmount(from: [
            .init(text: "24/10/2026 09:40", boundingBox: CGRect(x: 0.1, y: 0.8, width: 0.6, height: 0.03)),
            .init(text: "Croissant 2,50 €", boundingBox: CGRect(x: 0.1, y: 0.7, width: 0.6, height: 0.03)),
            .init(text: "TOTAL TTC 12,00 €", boundingBox: CGRect(x: 0.1, y: 0.5, width: 0.6, height: 0.03)),
            .init(text: "dont TVA 10% 1,09 €", boundingBox: CGRect(x: 0.1, y: 0.45, width: 0.6, height: 0.03)),
            .init(text: "CB 12,00 €", boundingBox: CGRect(x: 0.1, y: 0.4, width: 0.6, height: 0.03))
        ])
        XCTAssertEqual(euroCafe, 12.00)

        XCTAssertEqual(ReceiptAmountParser.currencyAmount(in: "Total 1.234,56 €"), 1_234.56)
        XCTAssertEqual(ReceiptAmountParser.currencyAmount(in: "Total $1,224.50"), 1_224.50)
        XCTAssertEqual(ReceiptAmountParser.currencyAmount(in: "Total 12.50"), 12.50)
        // Thousands without cents and dates are not prices.
        XCTAssertNil(ReceiptAmountParser.currencyAmount(in: "Points 1,234"))
        XCTAssertNil(ReceiptAmountParser.currencyAmount(in: "24/10/2026"))
    }

    func testEvenSplitDistributesEveryCent() {
        let shares = Money.splitEvenly(Money(10), among: 3)

        XCTAssertEqual(shares.map(\.minorUnits), [334, 333, 333])
        XCTAssertEqual(shares.reduce(.zero, +), Money(10))
    }

    func testRecurringDisplayCleansOnlyGeneratedLegacyNotes() {
        let child = Expense(amount: 100, category: "Housing", note: "Rent (Auto)", frequency: .monthly, isRecurringChild: true)
        XCTAssertEqual(child.displayNote, "Rent")
        XCTAssertEqual(child.note, "Rent (Auto)", "Displaying an old note must not mutate stored history")
        child.note = "(Auto)"
        XCTAssertEqual(child.displayNote, "")
        child.note = "Rent"
        XCTAssertEqual(child.displayNote, "Rent")
        child.isRecurringChild = false
        child.note = "Car (Auto)"
        XCTAssertEqual(child.displayNote, "Car (Auto)", "Never strip a user's ordinary note")
    }

    func testSplitNoteDoesNotRepeatEqualShare() {
        let note = SplitNote.quick(total: Money(115), share: Money(57.5), people: 2)
        let amount = Money(57.5).amount.formatted(.currency(code: L10n.currencyCode))
        XCTAssertEqual(note.components(separatedBy: amount).count - 1, 1)
        XCTAssertTrue(note.contains("\n"))
        XCTAssertTrue(note.contains(Money(115).amount.formatted(.currency(code: L10n.currencyCode))))
    }

    func testLegacySplitNoteDisplayRemovesOnlyExactRedundancy() {
        let old = "Split: Total $115.00; my share $57.50. Each pays $57.50"
        let expense = Expense(amount: 57.5, category: "Food", note: old)
        XCTAssertEqual(expense.displayNote, "Split: Total $115.00\nMy share $57.50")
        XCTAssertEqual(expense.note, old)
        for note in ["Dinner. Each pays $57.50", old + " — paid cash", "Split: Total $10.00; my share $3.34. Each pays $3.33"] {
            XCTAssertEqual(SplitNote.readableLegacyNote(note), note)
        }
        XCTAssertEqual(SplitNote.readableLegacyNote("AA分账: 总额US$115.00；我的份额 US$57.50。每人支付 US$57.50"),
                       "AA分账: 总额US$115.00\n我的份额 US$57.50")
    }

    func testLongRecurringTransactionRendersAtAccessibilitySize() throws {
        let expense = Expense(amount: 57.5, category: "Housing",
                              note: "Split: Total $115.00; my share $57.50. Each pays $57.50 (Auto)",
                              frequency: .monthly, isRecurringChild: true)
        let renderer = ImageRenderer(content: ExpenseRowCard(expense: expense)
            .frame(width: 375)
            .background(Color(uiColor: .systemBackground))
            .environment(\.dynamicTypeSize, .accessibility5)
            .environment(\.colorScheme, .light))
        renderer.proposedSize = ProposedViewSize(width: 375, height: nil)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.uiImage)
        XCTAssertGreaterThan(image.size.height, 200)
        XCTAssertFalse(expense.displayNote.contains("(Auto)"))
        XCTAssertFalse(expense.displayNote.contains("Each pays"))
        let attachment = XCTAttachment(image: image)
        attachment.name = "Recurring note at largest text size"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testSharedItemBreakdownUsesExactAllocatedCentsAndOnlyAssignedItems() throws {
        let session = SplitSession()
        session.addPerson(name: "Friend")
        session.addPerson(name: "Guest")
        session.tipSelection = 0
        session.addSharedItem(name: "Shared starter", price: 10)
        session.addSharedItem(name: "Tea", price: 0.01)
        session.items[1].involvedPersonIDs = [session.people[0].id, session.people[1].id]
        for person in session.people {
            let shares = session.itemShares(for: person.id)
            XCTAssertEqual(shares.reduce(Money.zero) { $0 + $1.share }, Money(session.subtotal(for: person)))
        }
        XCTAssertEqual(session.itemShares(for: session.people[0].id).map { $0.share.minorUnits }, [334, 1])
        XCTAssertEqual(session.itemShares(for: session.people[1].id).map { $0.share.minorUnits }, [333, 0])
        XCTAssertEqual(session.itemShares(for: session.people[2].id).map(\.name), ["Shared starter"])
        session.removePerson(id: session.people[0].id)
        // Tea now has one person left, so it counts as theirs alone; every cent
        // is still allocated.
        XCTAssertEqual(session.people.reduce(Money.zero) { $0 + Money(session.subtotal(for: $1)) }, Money(10.01))
        XCTAssertEqual(session.itemShares(for: UUID()).count, 0)
    }

    func testDetailedReceiptIncludesItemSharesAndOneCentTaxWithoutDoubleCounting() throws {
        let session = SplitSession()
        session.tipSelection = 0
        session.addPerson(name: "Friend")
        session.addPersonalItem(to: session.people[0].id, name: "Steak", price: 45)
        session.addPersonalItem(to: session.people[1].id, name: "Fish", price: 25)
        session.addSharedItem(name: "A shared starter with a deliberately long name", price: 6)
        session.addSharedItem(name: "Tea 茶", price: 4)
        session.taxAmount = 0.01
        let receipt = session.makeReceiptData()
        XCTAssertEqual(receipt.total, 80.01)
        let details = receipt.items.filter { $0.style == .detail }
        XCTAssertEqual(details.count, 4)
        XCTAssertEqual(details.map(\.value), [.currency(3), .currency(2), .currency(3), .currency(2)])
        XCTAssertTrue(details.allSatisfy { $0.subtitle == nil && $0.participants == session.people.map(\.name) })
        XCTAssertEqual(receipt.items.filter { $0.style == .sharedSubtotal }.map(\.value), [.currency(5), .currency(5)])
        XCTAssertTrue(receipt.items.contains { $0.style == .standard && $0.value == .currency(0.01) })
        let totals = receipt.items.filter { $0.style == .personTotal }.reduce(Money.zero) { total, item in
            guard case .currency(let amount) = item.value else { return total }
            return total + Money(amount)
        }
        XCTAssertEqual(totals, Money(receipt.total))

        let image = try XCTUnwrap(ReceiptImageExporter.image(data: receipt, scale: 2))
        XCTAssertNotNil(image.pngData())
        XCTAssertGreaterThan(image.size.height, 500)
        let attachment = XCTAttachment(image: image)
        attachment.name = "Detailed shared receipt"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// A dragged card says what the whole receipt says about that person.
    func testOnePersonsReceiptIsTheirPartOfTheWhole() throws {
        let session = SplitSession()
        session.people[0].name = "Alex"
        session.addPerson(name: " Jamie ")
        session.addPerson(name: "  ")
        session.merchant = "Harbor Noodle House"
        session.tipSelection = 15
        session.taxAmount = 2.77
        session.addSharedItem(name: "Dumplings", price: 10)
        session.addPersonalItem(to: session.people[0].id, name: "Noodles", price: 16.5)
        session.addPersonalItem(to: session.people[1].id, name: "Tea", price: 4.55)
        XCTAssertTrue(session.isReadyToSettle)

        let whole = session.makeReceiptData(), each = session.people.map(session.makeReceiptData(for:))
        XCTAssertEqual(each.flatMap(\.items), whole.items)
        XCTAssertEqual(each.reduce(Money.zero) { $0 + Money($1.total) }, Money(whole.total), "To the cent")
        for (person, receipt) in zip(session.people, each) {
            XCTAssertEqual(receipt.total, session.finalTotal(for: person))
            XCTAssertEqual(receipt.highlight?.amount, receipt.total)
            XCTAssertEqual(receipt.title, whole.title)
            // They are in the rows already.
            XCTAssertNil(receipt.subtotal)
            XCTAssertNil(receipt.tax)
            XCTAssertEqual(receipt.tip, 0)
            let png = try DraggedReceipt(data: receipt, themeColor: .teal, scale: 2).png()
            XCTAssertEqual(try XCTUnwrap(UIImage(data: png)).size.width, 750)
        }
        XCTAssertEqual(each.map(\.items.first?.label), ["Alex", "Jamie", L10n.isZh ? "未命名" : "Guest"])
    }

    func testSharedReceiptNamesFollowAssignmentsAndRenamesWithoutChangingShares() throws {
        let session = SplitSession()
        session.people[0].name = "Alex"
        session.addPerson(name: "Alex")
        session.addPerson(name: "Not involved")
        session.tipSelection = 0
        session.addSharedItem(name: "Tea", price: 0.01)
        session.items[0].involvedPersonIDs = [session.people[1].id, UUID(), session.people[0].id, session.people[0].id]
        let details = session.makeReceiptData().items.filter { $0.style == .detail }
        XCTAssertEqual(details.map(\.participants), [["Alex", "Alex"], ["Alex", "Alex"]])
        XCTAssertEqual(details.map(\.value), [.currency(0.01), .currency(0)])
        session.people[1].name = "  Jamie  "
        XCTAssertEqual(session.makeReceiptData().items.first { $0.style == .detail }?.participants, ["Alex", "Jamie"])
        session.removePerson(id: session.people[0].id)
        session.people[0].name = " \n "
        // With one participant left, Tea is listed as that person's own item.
        let receipt = session.makeReceiptData()
        XCTAssertTrue(receipt.items.filter { $0.style == .detail }.isEmpty)
        XCTAssertTrue(receipt.items.contains(.text(L10n.isZh ? "未命名" : "Guest", "")))
        XCTAssertTrue(receipt.items.contains(.currency("Tea", 0.01)))
    }

    func testQuickSplitReceiptLeadsWithEachPersonsShare() throws {
        let receipt = ReceiptData(
            title: "Harbor Noodle House", items: [.integer("People", 2)],
            subtotal: 42.51, tax: 0, tip: 7.02, total: 49.53, footer: "",
            date: Calendar.current.date(from: DateComponents(year: 2026, month: 10, day: 24)),
            highlight: ReceiptHighlight(label: "My share", amount: 24.77, caption: "1 pays $24.77 • 1 pays $24.76"))
        let image = try XCTUnwrap(ReceiptImageExporter.image(data: receipt, scale: 2))
        XCTAssertEqual(image.size.width, 375)
        let attachment = XCTAttachment(image: image)
        attachment.name = "Quick split receipt"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testApprovedSharedReceiptLayoutRendersShortLongAndMultipleNames() throws {
        let session = SplitSession()
        session.people[0].name = "Alex"
        session.addPerson(name: "Jamie")
        session.addPerson(name: "Alexandra Catherine Montgomery-Wellington")
        session.tipSelection = 0
        session.addSharedItem(name: "Starter", price: 6)
        session.items[0].involvedPersonIDs = [session.people[0].id, session.people[1].id]
        session.addSharedItem(name: "Jasmine tea 茉莉花茶 for the table", price: 12)
        let receipt = session.makeReceiptData()
        XCTAssertEqual(receipt.total, 18)
        XCTAssertEqual(receipt.items.filter { $0.style == .sharedSubtotal }.map(\.value), [.currency(7), .currency(7), .currency(4)])
        XCTAssertEqual(Array(receipt.items.filter { $0.style == .detail }.prefix(2)).map(\.value), [.currency(3), .currency(4)])
        XCTAssertTrue(receipt.items.allSatisfy { $0.subtitle == nil })
        let image = try XCTUnwrap(ReceiptImageExporter.image(data: receipt, scale: 2))
        XCTAssertNotNil(image.pngData())
        XCTAssertEqual(image.size.width, 375)
        XCTAssertGreaterThan(image.size.height, 800)
        let attachment = XCTAttachment(image: image)
        attachment.name = "Approved shared receipt - short long and multiple names"
        attachment.lifetime = .keepAlways
        add(attachment)

        // Two long names must also fall back to the stacked layout, not truncate.
        session.people[0].name = "Christopher Alexander Worthington-Smythe"
        session.people[1].name = "王小明 Wang Xiaoming"
        let largeImage = try XCTUnwrap(ReceiptImageExporter.image(data: session.makeReceiptData(), scale: 2,
                                                                dynamicTypeSize: .accessibility3))
        XCTAssertNotNil(largeImage.pngData())
        XCTAssertGreaterThan(largeImage.size.height, image.size.height)
        let largeAttachment = XCTAttachment(image: largeImage)
        largeAttachment.name = "Shared receipt - long names and accessibility text"
        largeAttachment.lifetime = .keepAlways
        add(largeAttachment)
    }

    func testCategoryLimitKeepsCentsWhenShownAndSavedAgain() {
        let us = Locale(identifier: "en_US")
        let germany = Locale(identifier: "de_DE")
        XCTAssertEqual(CategoryBudgetRow.displayText(for: Money(180.5), locale: us), "180.50")
        XCTAssertEqual(CategoryBudgetRow.displayText(for: Money(180), locale: us), "180")
        XCTAssertEqual(CategoryBudgetRow.displayText(for: Money(180.5), locale: germany), "180,50")
        for locale in [us, germany] {
            let shown = CategoryBudgetRow.displayText(for: Money(1234.05), locale: locale)
            XCTAssertEqual(CategoryBudgetRow.parse(shown, locale: locale).map(Money.init), Money(1234.05))
        }
        XCTAssertEqual(CategoryBudgetRow.parse("12,5", locale: us), 12.5)
        XCTAssertEqual(CategoryBudgetRow.parse("1,234.50", locale: us), 1234.5)
        XCTAssertNil(CategoryBudgetRow.parse("abc", locale: us))
    }

    func testWeightedAllocationReconcilesToOriginalTotal() {
        let allocation = Money.allocate(Money(1), by: [1, 1, 1])

        XCTAssertEqual(allocation.map(\.minorUnits), [34, 33, 33])
        XCTAssertEqual(allocation.reduce(.zero, +), Money(1))
    }

    func testVeryLargeInputIsRejectedAndArithmeticCannotOverflow() {
        XCTAssertFalse(ExpenseInputValidator.isValidAmount(1_000_000_000_001))

        let saturated = Money(minorUnits: .max) + Money(minorUnits: 1)
        XCTAssertEqual(saturated.minorUnits, .max)
    }

    func testExpenseInputRejectsFractionsOfACent() {
        XCTAssertTrue(ExpenseInputValidator.isValidAmount(12.34))
        XCTAssertFalse(ExpenseInputValidator.isValidAmount(12.345))
    }

    func testMoneyBackfillPreservesLegacyRawValueAndUsesExactCents() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        let legacyExpense = Expense(amount: 12.34, category: "Food", note: "Legacy", date: Date())
        let legacyBudget = CategoryBudget(category: "Food", amount: 100)

        // Simulate records stored by the pre-cents schema. The raw value is
        // intentionally left untouched during the additive migration.
        legacyExpense.amount = 12.346
        legacyExpense.amountMinorUnits = nil
        legacyBudget.amount = 99.996
        legacyBudget.amountMinorUnits = nil
        context.insert(legacyExpense)
        context.insert(legacyBudget)
        try context.save()

        let result = try MoneyStoreMigration.backfillMissingMinorUnits(in: context)
        XCTAssertEqual(result, .init(migratedExpenses: 1, migratedCategoryBudgets: 1))
        XCTAssertEqual(legacyExpense.amount, 12.346)
        XCTAssertEqual(legacyExpense.amountMinorUnits, 1_235)
        XCTAssertEqual(legacyExpense.normalizedAmount, 12.35)
        XCTAssertEqual(legacyBudget.amount, 99.996)
        XCTAssertEqual(legacyBudget.amountMinorUnits, 10_000)
        XCTAssertEqual(legacyBudget.normalizedAmount, 100)

        XCTAssertEqual(
            try MoneyStoreMigration.backfillMissingMinorUnits(in: context),
            .unchanged
        )
    }

    func testBackupRejectsMismatchedRawAndMinorUnitAmounts() throws {
        let backup = AppBackup(
            expenses: [
                ExpenseBackupItem(
                    amount: 12.34,
                    amountMinorUnits: 1_235,
                    category: "Food",
                    note: "Mismatch",
                    date: Date()
                )
            ],
            categoryBudgets: [],
            settings: nil
        )

        XCTAssertThrowsError(
            try BackupRestorer.apply(
                ImportedBackup(backup: backup, isLegacy: false),
                mode: .merge,
                in: ModelContext(try makeInMemoryContainer())
            )
        )
    }

    func testEncryptedBackupRoundTripsAndRejectsWrongPassphrase() throws {
        let original = Data("private DailySpend backup".utf8)
        let encrypted = try SecureBackupCodec.encrypt(
            original,
            passphrase: "correct horse battery staple"
        )

        XCTAssertTrue(SecureBackupCodec.isEncryptedBackup(encrypted))
        XCTAssertNotEqual(encrypted, original)
        XCTAssertEqual(
            try SecureBackupCodec.decrypt(encrypted, passphrase: "correct horse battery staple"),
            original
        )
        XCTAssertThrowsError(
            try SecureBackupCodec.decrypt(encrypted, passphrase: "incorrect passphrase")
        )
    }

    func testEncryptedBackupRequiresAStrongPassphrase() {
        XCTAssertThrowsError(
            try SecureBackupCodec.encrypt(Data("backup".utf8), passphrase: "too-short")
        )
    }

    func testItemizedSettlementReconcilesSharedItemAndTax() {
        let session = SplitSession()
        session.addPerson(name: "Avery")
        session.addPerson(name: "Jordan")
        session.addSharedItem(name: "Dinner", price: 10)
        session.taxAmount = 1
        session.tipSelection = 0

        let recordedTotal = session.people
            .map { Money(session.finalTotal(for: $0)) }
            .reduce(.zero, +)

        XCTAssertTrue(session.isReadyToSettle)
        XCTAssertEqual(recordedTotal, Money(session.grandTotal))
        XCTAssertEqual(recordedTotal, Money(11))
    }

    func testUnassignedSharedItemCannotBeRecorded() {
        let session = SplitSession()
        session.tipSelection = 15
        session.addSharedItem(name: "Unassigned", price: 10)
        session.items[0].involvedPersonIDs = []

        XCTAssertFalse(session.isReadyToSettle)
        XCTAssertEqual(Money(session.grandTotal), Money(11.5))
    }

    func testVersionedBackupRetainsStableRecurrenceFields() throws {
        let id = UUID()
        let lastProcessed = Date(timeIntervalSince1970: 1_700_000_000)
        let backup = AppBackup(
            expenses: [
                ExpenseBackupItem(
                    id: id,
                    amount: 12.34,
                    category: "Food",
                    note: "Subscription",
                    date: lastProcessed,
                    frequency: .monthly,
                    lastProcessedDate: lastProcessed,
                    isRecurringChild: true
                )
            ],
            categoryBudgets: [CategoryBudgetBackupItem(category: "Food", amount: 200)],
            settings: BackupSettings(
                isBudgetEnabled: true,
                budgetAmount: 500,
                alertThreshold: 100,
                dailyNotify: true,
                notifyTime: 1_700_000_000
            )
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let restored = try decoder.decode(AppBackup.self, from: encoder.encode(backup))
        let restoredExpense = try XCTUnwrap(restored.expenses.first)

        XCTAssertEqual(restored.formatVersion, AppBackup.currentFormatVersion)
        XCTAssertEqual(restoredExpense.id, id)
        XCTAssertEqual(restoredExpense.frequency, .monthly)
        XCTAssertEqual(restoredExpense.lastProcessedDate, lastProcessed)
        XCTAssertEqual(restoredExpense.isRecurringChild, true)
        XCTAssertEqual(restored.categoryBudgets, [CategoryBudgetBackupItem(category: "Food", amount: 200)])
    }

    func testLegacyBackupMigrationPreservesFutureRecurrenceWithoutDuplicates() {
        let originalDate = Date(timeIntervalSince1970: 1_704_067_200) // 2024-01-01 12:00 UTC
        let referenceDate = Date(timeIntervalSince1970: 1_726_080_000) // 2024-09-12 08:00 UTC
        let legacy = [
            ExpenseBackupItem(
                amount: 25,
                category: "Utilities",
                note: "Internet",
                date: originalDate,
                frequency: .monthly
            ),
            ExpenseBackupItem(
                amount: 25,
                category: "Utilities",
                note: "Internet (Auto)",
                date: originalDate,
                frequency: .monthly
            )
        ]

        let migrated = BackupMigration.upgradeLegacyExpenses(legacy, referenceDate: referenceDate)

        XCTAssertEqual(migrated.expenses[0].frequency, .monthly)
        XCTAssertNotNil(migrated.expenses[0].lastProcessedDate)
        XCTAssertEqual(migrated.expenses[0].isRecurringChild, false)
        XCTAssertEqual(migrated.expenses[1].isRecurringChild, true)
        XCTAssertNil(migrated.expenses[1].lastProcessedDate)
    }

    func testExpenseModelPersistsStableIDAndRecurrenceState() throws {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let container = try ModelContainer(
            for: Expense.self,
            CategoryBudget.self,
            configurations: configuration
        )
        let writer = ModelContext(container)
        let id = UUID()
        let processed = Date(timeIntervalSince1970: 1_700_000_000)
        writer.insert(
            Expense(
                id: id,
                amount: 42.25,
                category: "Food",
                note: "Dinner",
                date: processed,
                frequency: .weekly,
                lastProcessedDate: processed,
                isRecurringChild: false
            )
        )
        try writer.save()

        let reader = ModelContext(container)
        let restored = try XCTUnwrap(reader.fetch(FetchDescriptor<Expense>()).first)

        XCTAssertEqual(restored.id, id)
        XCTAssertEqual(restored.amount, 42.25)
        XCTAssertEqual(restored.safeFrequency, .weekly)
        XCTAssertEqual(restored.lastProcessedDate, processed)
        XCTAssertFalse(restored.isRecurringChild)
    }

    func testSafeMergeAddsMissingRecordsWithoutOverwritingExistingData() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        let existingID = UUID()
        let missingID = UUID()

        context.insert(Expense(id: existingID, amount: 90, category: "Food", note: "Newer local edit", date: Date()))
        context.insert(CategoryBudget(category: "Food", amount: 300))
        try context.save()

        let backup = AppBackup(
            expenses: [
                ExpenseBackupItem(id: existingID, amount: 10, category: "Food", note: "Older backup", date: Date()),
                ExpenseBackupItem(id: missingID, amount: 25, category: "Transport", note: "Taxi", date: Date())
            ],
            categoryBudgets: [
                CategoryBudgetBackupItem(category: "Food", amount: 100),
                CategoryBudgetBackupItem(category: "Transport", amount: 80)
            ],
            settings: BackupSettings(isBudgetEnabled: true, budgetAmount: 500, alertThreshold: 100, dailyNotify: true, notifyTime: 1_700_000_000)
        )

        let returnedSettings = try BackupRestorer.apply(
            ImportedBackup(backup: backup, isLegacy: false),
            mode: .merge,
            in: context
        )

        XCTAssertNil(returnedSettings)
        let expenses = try context.fetch(FetchDescriptor<Expense>())
        XCTAssertEqual(expenses.count, 2)
        XCTAssertEqual(expenses.first(where: { $0.id == existingID })?.amount, 90)
        XCTAssertEqual(expenses.first(where: { $0.id == missingID })?.note, "Taxi")

        let budgets = try context.fetch(FetchDescriptor<CategoryBudget>())
        XCTAssertEqual(budgets.first(where: { $0.category == "Food" })?.amount, 300)
        XCTAssertEqual(budgets.first(where: { $0.category == "Transport" })?.amount, 80)
    }

    func testReplaceRestoresExactContentAndReturnsSettings() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        context.insert(Expense(amount: 15, category: "Food", note: "Remove me", date: Date()))
        context.insert(CategoryBudget(category: "Food", amount: 200))
        try context.save()

        let restoredID = UUID()
        let settings = BackupSettings(isBudgetEnabled: true, budgetAmount: 450, alertThreshold: 75, dailyNotify: false, notifyTime: 0)
        let backup = AppBackup(
            expenses: [ExpenseBackupItem(id: restoredID, amount: 42.50, category: "Utilities", note: "Internet", date: Date(), frequency: .monthly)],
            categoryBudgets: [CategoryBudgetBackupItem(category: "Utilities", amount: 120)],
            settings: settings
        )

        let returnedSettings = try BackupRestorer.apply(
            ImportedBackup(backup: backup, isLegacy: false),
            mode: .replace,
            in: context
        )

        XCTAssertEqual(returnedSettings, settings)
        let expenses = try context.fetch(FetchDescriptor<Expense>())
        XCTAssertEqual(expenses.count, 1)
        XCTAssertEqual(expenses.first?.id, restoredID)
        XCTAssertEqual(expenses.first?.safeFrequency, .monthly)

        let budgets = try context.fetch(FetchDescriptor<CategoryBudget>())
        XCTAssertEqual(budgets.count, 1)
        XCTAssertEqual(budgets.first?.category, "Utilities")
    }

    func testInvalidBackupIsRejectedBeforeChangingStoredData() throws {
        let container = try makeInMemoryContainer()
        let context = ModelContext(container)
        let existingID = UUID()
        context.insert(Expense(id: existingID, amount: 19, category: "Food", note: "Keep me", date: Date()))
        try context.save()

        let invalidBackup = AppBackup(
            expenses: [ExpenseBackupItem(id: UUID(), amount: 1_000_000_000_001, category: "Food", note: "Too large", date: Date())],
            categoryBudgets: [],
            settings: nil
        )

        XCTAssertThrowsError(
            try BackupRestorer.apply(
                ImportedBackup(backup: invalidBackup, isLegacy: false),
                mode: .replace,
                in: context
            )
        )

        let expenses = try context.fetch(FetchDescriptor<Expense>())
        XCTAssertEqual(expenses.count, 1)
        XCTAssertEqual(expenses.first?.id, existingID)
        XCTAssertEqual(expenses.first?.amount, 19)
    }

    /// Settings rounds a budget only when it closes, so 2.0 could write one with
    /// a third decimal into a backup, and then refuse the whole file.
    func testAnOddBudgetNeverCostsTheExpenses() throws {
        let odd = BackupSettings(isBudgetEnabled: true, budgetAmount: 12.345, alertThreshold: -3, dailyNotify: true, notifyTime: 60)
        let context = ModelContext(try makeInMemoryContainer()), id = UUID()
        let from20 = AppBackup(expenses: [ExpenseBackupItem(id: id, amount: 19, category: "Food", note: "Keep me", date: Date())], categoryBudgets: [], settings: odd)
        let settings = try BackupRestorer.apply(ImportedBackup(backup: from20, isLegacy: false), mode: .replace, in: context)
        XCTAssertEqual(try context.fetch(FetchDescriptor<Expense>()).map(\.id), [id])
        XCTAssertEqual(settings, odd.cleaned)
        XCTAssertEqual(try XCTUnwrap(settings).budgetAmount, 12.35, accuracy: 0.011)
        XCTAssertEqual(settings?.alertThreshold, 0)
        // 2.1 writes it in whole cents, so 2.0 can read the file as well.
        let written = try decode(AppBackup.data(from: context, settings: odd))
        XCTAssertEqual(written.settings, odd.cleaned)
        XCTAssertTrue(ExpenseInputValidator.isValidAmount(written.settings?.budgetAmount))
    }

    func testABackupWithABrokenReminderTimeChangesNothing() throws {
        let context = ModelContext(try makeInMemoryContainer()), id = UUID()
        context.insert(Expense(id: id, amount: 19, category: "Food", note: "Keep me", date: Date()))
        try context.save()
        let settings = BackupSettings(isBudgetEnabled: true, budgetAmount: 10, alertThreshold: 10, dailyNotify: false, notifyTime: -1)
        XCTAssertThrowsError(try BackupRestorer.apply(ImportedBackup(backup: AppBackup(expenses: [], categoryBudgets: [], settings: settings), isLegacy: false),
                                                      mode: .replace, in: context))
        XCTAssertEqual(try context.fetch(FetchDescriptor<Expense>()).map(\.id), [id])
    }

    // MARK: Two records with one ID, or two limits for one category

    /// After one backup was restored on two phones that sync, or both set a
    /// limit before they did. 2.0 saves such a backup and can't restore it.
    private func insertDoubles(in context: ModelContext) throws -> UUID {
        let id = UUID(), day = Date(timeIntervalSince1970: 1_700_000_000)
        context.insert(Expense(id: id, amount: 10, category: "Food", note: "Lunch", date: day))
        context.insert(Expense(id: id, amount: 12.5, category: "Food", note: "Lunch, edited", date: day.addingTimeInterval(1)))
        context.insert(Expense(amount: 7, category: "Transport", note: "Bus", date: day.addingTimeInterval(2)))
        context.insert(CategoryBudget(category: "Food", amount: 100))
        context.insert(CategoryBudget(category: "Food", amount: 80))
        try context.save()
        return id
    }

    private func decode(_ data: Data) throws -> AppBackup {
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(AppBackup.self, from: data)
    }

    private func amounts(in context: ModelContext) throws -> [Double] {
        try context.fetch(FetchDescriptor<Expense>()).map(\.amount).sorted()
    }

    func testASafetyBackupWithDoublesComesBackWhole() throws {
        let settings = BackupSettings(isBudgetEnabled: false, budgetAmount: 0, alertThreshold: 0, dailyNotify: false, notifyTime: 0)
        let old = ModelContext(try makeInMemoryContainer())
        let id = try insertDoubles(in: old)
        let safety = ImportedBackup(backup: try decode(AppBackup.data(from: old, settings: settings)), isLegacy: false)
        XCTAssertEqual(safety.backup.expenses.count, 3, "Nothing is left out of the file")

        // Replaced by something else, and then the safety backup again.
        let other = AppBackup(expenses: [ExpenseBackupItem(id: UUID(), amount: 1, category: "Food", note: "", date: Date())], categoryBudgets: [], settings: settings)
        try BackupRestorer.apply(ImportedBackup(backup: other, isLegacy: false), mode: .replace, in: old)
        XCTAssertEqual(try amounts(in: old), [1])
        XCTAssertTrue(try old.fetch(FetchDescriptor<CategoryBudget>()).isEmpty)
        try BackupRestorer.apply(safety, mode: .replace, in: old)
        XCTAssertEqual(try amounts(in: old), [7, 10, 12.5])
        XCTAssertEqual(Set(try old.fetch(FetchDescriptor<Expense>()).map(\.id)).count, 3, "Each has an ID of its own now")
        XCTAssertTrue(try old.fetch(FetchDescriptor<Expense>()).contains { $0.id == id })
        XCTAssertEqual(try old.fetch(FetchDescriptor<CategoryBudget>()).count, 1)

        // Restoring or merging it again adds nothing, on this phone or another.
        for mode in [BackupRestoreMode.replace, .merge, .merge] {
            try BackupRestorer.apply(safety, mode: mode, in: old)
            XCTAssertEqual(try amounts(in: old), [7, 10, 12.5])
        }
        let new = ModelContext(try makeInMemoryContainer())
        for _ in 0..<2 { try BackupRestorer.apply(safety, mode: .merge, in: new) }
        XCTAssertEqual(try amounts(in: new), [7, 10, 12.5])
    }

    func testMergingOnThePhoneThatHasTheDoublesAddsNothing() throws {
        let context = ModelContext(try makeInMemoryContainer())
        _ = try insertDoubles(in: context)
        let settings = BackupSettings(isBudgetEnabled: false, budgetAmount: 0, alertThreshold: 0, dailyNotify: false, notifyTime: 0)
        let backup = ImportedBackup(backup: try decode(AppBackup.data(from: context, settings: settings)), isLegacy: false)
        for mode in [BackupRestoreMode.merge, .replace, .merge] {
            try BackupRestorer.apply(backup, mode: mode, in: context)
            XCTAssertEqual(try amounts(in: context), [7, 10, 12.5])
        }
    }

    private let noSettings = BackupSettings(isBudgetEnabled: false, budgetAmount: 0, alertThreshold: 0, dailyNotify: false, notifyTime: 0)

    private func backup(of context: ModelContext) throws -> ImportedBackup {
        ImportedBackup(backup: try decode(AppBackup.data(from: context, settings: noSettings)), isLegacy: false)
    }

    /// Only one of the two was deleted. The merge brings back that one, and
    /// doesn't take the one that is left for it.
    func testMergingBringsBackTheOneOfTwoThatIsMissing() throws {
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        for deleted in [10, 12.5] {
            let context = ModelContext(try makeInMemoryContainer())
            _ = try insertDoubles(in: context)
            let whole = try backup(of: context)
            for expense in try context.fetch(FetchDescriptor<Expense>()) where expense.amount == deleted { context.delete(expense) }
            try context.save()
            for _ in 0..<2 {
                try BackupRestorer.apply(whole, mode: .merge, in: context)
                XCTAssertEqual(try amounts(in: context), [7, 10, 12.5], "\(deleted) was deleted")
            }
        }
        // Edited on the phone since: still the same expense, and the edit stays.
        let context = ModelContext(try makeInMemoryContainer()), id = UUID()
        context.insert(Expense(id: id, amount: 90, category: "Food", note: "Edited", date: day))
        try context.save()
        let older = AppBackup(expenses: [ExpenseBackupItem(id: id, amount: 10, category: "Food", note: "Older", date: day)], categoryBudgets: [], settings: nil)
        try BackupRestorer.apply(ImportedBackup(backup: older, isLegacy: false), mode: .merge, in: context)
        XCTAssertEqual(try amounts(in: context), [90])
    }

    /// Doubles, restored on another phone, synced back, and backed up again:
    /// the file then also holds the ID a second copy would get.
    func testEveryRecordOfAFileComesBackWhateverThePhoneHolds() throws {
        let first = ModelContext(try makeInMemoryContainer())
        let id = try insertDoubles(in: first)
        let phone = ModelContext(try makeInMemoryContainer())
        try BackupRestorer.apply(try backup(of: first), mode: .replace, in: phone)
        let known = try phone.fetch(FetchDescriptor<Expense>()).map(\.id)
        // iCloud brings two more with the first ID.
        let day = Date(timeIntervalSince1970: 1_700_000_000)
        for amount in [20.0, 30] { phone.insert(Expense(id: id, amount: amount, category: "Food", note: "Late \(amount)", date: day)) }
        try phone.save()
        let file = try backup(of: phone), all = [7, 10, 12.5, 20, 30]
        XCTAssertEqual(file.backup.expenses.compactMap(\.amount).sorted(), all)

        for mode in [BackupRestoreMode.replace, .merge] {
            // Empty, with the first three, with all of them, and with a double.
            for start in 0..<4 {
                let context = ModelContext(try makeInMemoryContainer())
                if start == 1 { try BackupRestorer.apply(try backup(of: first), mode: .replace, in: context) }
                if start == 2 { try BackupRestorer.apply(file, mode: .replace, in: context) }
                if start == 3 { _ = known.map { context.insert(Expense(id: $0, amount: 10, category: "Food", note: "Lunch", date: day)) }; try context.save() }
                for time in 0..<3 {
                    try BackupRestorer.apply(file, mode: mode, in: context)
                    let now = try amounts(in: context)
                    if mode == .replace || start != 3 { XCTAssertEqual(now, all, "\(mode), start \(start), time \(time)") }
                    if start == 3 { XCTAssertEqual(now.count, all.count, "\(mode), time \(time)") }
                }
                XCTAssertEqual(Set(try context.fetch(FetchDescriptor<Expense>()).map(\.id)).count, start == 1 || start == 0 || start == 2 ? all.count : try context.fetchCount(FetchDescriptor<Expense>()))
            }
        }
    }

    /// The first versions saved whatever was typed. One such record must not
    /// block every backup.
    func testOddRecordsOfEarlyVersionsDontBlockBackups() throws {
        let context = ModelContext(try makeInMemoryContainer())
        for amount in [-5.0, 0, 12] { context.insert(Expense(amount: amount, category: "Food", note: "\(amount)", date: Date())) }
        for (category, amount) in [("Food", 0.0), (" ", 50), ("Transport", 80)] { context.insert(CategoryBudget(category: category, amount: amount)) }
        try context.save()
        let file = try backup(of: context), other = ModelContext(try makeInMemoryContainer())
        try BackupRestorer.apply(file, mode: .replace, in: other)
        XCTAssertEqual(try amounts(in: other), [-5, 0, 12])
        XCTAssertEqual(try other.fetch(FetchDescriptor<CategoryBudget>()).map(\.category), ["Transport"])
    }

    func testABackupOfManyExpensesStaysQuick() throws {
        let context = ModelContext(try makeInMemoryContainer())
        for number in 0..<10_000 { context.insert(Expense(amount: Double(number % 90) + 0.35, category: "Food", note: "Lunch \(number)", date: Date(timeIntervalSince1970: 1_700_000_000 - Double(number) * 3_600))) }
        try context.save()
        let start = Date()
        let file = try backup(of: context)
        let made = Date().timeIntervalSince(start)
        try BackupRestorer.apply(file, mode: .merge, in: context)
        print("10,000 expenses: backup \(made) s, merge \(Date().timeIntervalSince(start) - made) s")
        XCTAssertEqual(try context.fetchCount(FetchDescriptor<Expense>()), 10_000)
        XCTAssertLessThan(made, 20)
    }

    func testReplaceLeavesNoSecondCopyBehind() throws {
        let context = ModelContext(try makeInMemoryContainer())
        let id = try insertDoubles(in: context)
        let backup = AppBackup(expenses: [ExpenseBackupItem(id: id, amount: 3, category: "Food", note: "Only this", date: Date())],
                               categoryBudgets: [CategoryBudgetBackupItem(category: "Food", amount: 50)], settings: nil)
        try BackupRestorer.apply(ImportedBackup(backup: backup, isLegacy: false), mode: .replace, in: context)
        XCTAssertEqual(try amounts(in: context), [3])
        XCTAssertEqual(try context.fetch(FetchDescriptor<CategoryBudget>()).map(\.amount), [50])
    }

    func testProductionConfigurationUsesTheExplicitPrivateCloudKitContainer() {
        let production = DailySpendApp.modelConfiguration(isRunningUITests: false)
        let testing = DailySpendApp.modelConfiguration(isRunningUITests: true)

        XCTAssertEqual(production.cloudKitContainerIdentifier, DailySpendApp.cloudKitContainerIdentifier)
        XCTAssertNil(testing.cloudKitContainerIdentifier)
        XCTAssertTrue(testing.isStoredInMemoryOnly)
    }

    private func makeInMemoryContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Expense.self,
            CategoryBudget.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        )
    }

    /// New Expense keeps the text as typed and reads the amount from it.
    func testTypedAmountsAreReadAsTyped() {
        let us = Locale(identifier: "en_US"), germany = Locale(identifier: "de_DE")
        func read(_ text: String, _ locale: Locale) -> Double? { NumberField.number(from: text, locale: locale) }
        // Every step of typing 45.67, then a leading separator.
        for (text, amount) in [("4", 4), ("45", 45), ("45.", 45), ("45.6", 45.6), ("45.67", 45.67), (".5", 0.5)] {
            XCTAssertEqual(read(text, us), amount, text)
        }
        XCTAssertEqual(read("12,5", germany), 12.5)
        XCTAssertEqual(read("٤٥٫٦", Locale(identifier: "ar_EG")), 45.6)
        // Deleting digits from the end of a shown 1,234.50.
        for (text, amount) in [("1,234.5", 1234.5), ("1,234", 1234), ("1,23", 123), ("1,2", 12), ("1,", 1)] {
            XCTAssertEqual(read(text, us), amount, text)
        }
        // Pasted with a currency or with spaces.
        for (text, amount) in [("$1,500", 1500), ("1500元", 1500), ("￥36", 36), (" 12.5 ", 12.5)] { XCTAssertEqual(read(text, us), amount, text) }
        for space in [" ", "\u{00A0}", "\u{202F}"] { XCTAssertEqual(read("1\(space)234,56", Locale(identifier: "fr_FR")), 1234.56) }
        for (text, amount) in [("$ 12.50", 12.5), ("1 234 567", 1_234_567), ("3.54.", 3.54), ("3..", 3)] { XCTAssertEqual(read(text, us), amount, text) }
        // Not a number: nothing can be saved, not even the part before it.
        for text in ["", ".", "..", "4.5.6", "1.002.34", "4.005.67", "3 50", "$5 $6", "12 3456"] { XCTAssertNil(read(text, us), text) }
    }

    /// The button must not appear before the keyboard, however late it comes.
    func testTheHideKeyboardButtonWaitsForTheKeyboard() {
        func delay(_ isFocused: Bool, _ isMoving: Bool, _ isUp: Bool) -> Duration {
            SettledKeyboardButton.delay(isFocused: isFocused, isMoving: isMoving, isUp: isUp)
        }
        XCTAssertEqual(delay(true, false, false), .seconds(2), "Focused, and the keyboard hasn't begun")
        XCTAssertEqual(delay(true, true, false), .seconds(2), "On its way up")
        XCTAssertEqual(delay(true, false, true), .milliseconds(250), "Up")
        XCTAssertEqual(delay(false, true, true), .seconds(2), "On its way down")
        XCTAssertEqual(delay(false, false, true), .milliseconds(250), "Another field has the keyboard")
        XCTAssertEqual(delay(false, false, false), .milliseconds(250), "Down")
    }

    func testShownAmountsKeepTheirCentsAndReadBackTheSame() {
        XCTAssertEqual(NumberField.text(for: nil), "")
        for (number, shown) in [(0, "0"), (500, "500"), (8.88, "8.88"), (12.5, "12.5"), (1500, "1,500")] {
            XCTAssertEqual(NumberField.text(for: number, locale: Locale(identifier: "en_US")), shown, "Budgets, taxes, and tips look as they always did")
        }
        XCTAssertEqual(NumberField.text(for: 222.2, minimumFractionDigits: 2, locale: Locale(identifier: "en_US")), "222.20")
        for id in ["en_US", "zh_Hans_CN", "de_DE", "fr_FR", "de_CH", "en_IN", "pt_BR", "ar_EG"] {
            let locale = Locale(identifier: id)
            for amount in [0, 0.05, 4, 12.34, 999.99, 1234.5, 987_654.32] {
                let shown = NumberField.text(for: amount, minimumFractionDigits: 2, locale: locale)
                XCTAssertEqual(NumberField.number(from: shown, locale: locale), amount, "\(id) \(shown)")
            }
        }
    }
}
