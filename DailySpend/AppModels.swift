import SwiftUI
import SwiftData
import UniformTypeIdentifiers
import CoreTransferable
import CryptoKit

// MARK: - CSV & JSON
struct CSVDocument: FileDocument, Transferable {
    static func row(_ fields: [String]) -> String {
        fields.map { field in
            // Quoting alone does not prevent spreadsheet formula execution.
            let first = field.trimmingCharacters(in: .whitespacesAndNewlines).first
            let needsTextPrefix = first.map { "=+-@".contains($0) } ?? false
            let text = (needsTextPrefix ? "'" : "") + field
            return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }.joined(separator: ",") + "\r\n"
    }

    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var text: String; init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws { guard let data = configuration.file.regularFileContents, let string = String(data: data, encoding: .utf8) else { throw CocoaError(.fileReadCorruptFile) }; text = string }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(contentType: .commaSeparatedText) { document in
            Data(document.text.utf8)
        } importing: { data in
            guard let text = String(data: data, encoding: .utf8) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return CSVDocument(text: text)
        }
    }
}

struct JSONBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.data = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { return FileWrapper(regularFileWithContents: data) }
}

// MARK: - Versioned Backup Format

/// Optional fields keep previously exported JSON readable after an app update.
struct ExpenseBackupItem: Codable {
    let id: UUID?
    let amount: Double
    let amountMinorUnits: Int64?
    let category: String
    let note: String
    let date: Date
    let frequency: RecurrenceFrequency?
    let lastProcessedDate: Date?
    let isRecurringChild: Bool?

    init(id: UUID? = nil, amount: Double, amountMinorUnits: Int64? = nil, category: String, note: String, date: Date, frequency: RecurrenceFrequency? = nil, lastProcessedDate: Date? = nil, isRecurringChild: Bool? = nil) {
        self.id = id
        self.amount = amount
        self.amountMinorUnits = amountMinorUnits
        self.category = category
        self.note = note
        self.date = date
        self.frequency = frequency
        self.lastProcessedDate = lastProcessedDate
        self.isRecurringChild = isRecurringChild
    }

    var money: Money {
        amountMinorUnits.map(Money.init(minorUnits:)) ?? Money(amount)
    }

    var normalizedAmount: Double { money.amount }
}

struct CategoryBudgetBackupItem: Codable, Equatable {
    let category: String
    let amount: Double
    let amountMinorUnits: Int64?

    init(category: String, amount: Double, amountMinorUnits: Int64? = nil) {
        self.category = category
        self.amount = amount
        self.amountMinorUnits = amountMinorUnits
    }

    var money: Money {
        amountMinorUnits.map(Money.init(minorUnits:)) ?? Money(amount)
    }

    var normalizedAmount: Double { money.amount }

    /// Early versions could store a limit that rounds to 0.00. It limits
    /// nothing, and is no reason to refuse a backup.
    var isLimit: Bool { money > .zero && !category.allSatisfy(\.isWhitespace) }
}

struct BackupSettings: Codable, Equatable {
    let isBudgetEnabled: Bool
    let budgetAmount: Double
    let alertThreshold: Double
    let dailyNotify: Bool
    let notifyTime: Double

    /// Amounts as Settings keeps them, in whole cents and never below zero. It
    /// tidies them when it closes, but a backup can be made before that, and an
    /// odd budget is no reason to refuse someone's expenses.
    var cleaned: BackupSettings {
        func clean(_ amount: Double) -> Double {
            Money(minorUnits: min(max(Money(amount).minorUnits, 0), ExpenseInputValidator.maximumInputMinorUnits)).amount
        }
        return BackupSettings(isBudgetEnabled: isBudgetEnabled, budgetAmount: clean(budgetAmount), alertThreshold: clean(alertThreshold),
                              dailyNotify: dailyNotify, notifyTime: notifyTime)
    }
}

struct AppBackup: Codable {
    static let currentFormatVersion = 3

    let formatVersion: Int
    let createdAt: Date
    let expenses: [ExpenseBackupItem]
    let categoryBudgets: [CategoryBudgetBackupItem]
    let settings: BackupSettings?

    init(expenses: [ExpenseBackupItem], categoryBudgets: [CategoryBudgetBackupItem], settings: BackupSettings?) {
        self.formatVersion = Self.currentFormatVersion
        self.createdAt = Date()
        self.expenses = expenses
        self.categoryBudgets = categoryBudgets
        self.settings = settings
    }
}

extension AppBackup {
    /// Everything in the store, ready to encrypt. Settings and the 2.0 tour
    /// both save backups through this, so their files are identical.
    static func data(from context: ModelContext, settings: BackupSettings) throws -> Data {
        let fetchDescriptor = FetchDescriptor<Expense>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        let expenses = try context.fetch(fetchDescriptor)
        let budgets = try context.fetch(FetchDescriptor<CategoryBudget>())
        let items = expenses.map {
            ExpenseBackupItem(
                id: $0.id,
                amount: $0.normalizedAmount,
                amountMinorUnits: $0.money.minorUnits,
                category: $0.category,
                note: $0.note,
                date: $0.date,
                frequency: $0.safeFrequency,
                lastProcessedDate: $0.lastProcessedDate,
                isRecurringChild: $0.isRecurringChild
            )
        }
        let backup = AppBackup(
            expenses: items,
            categoryBudgets: budgets.map {
                CategoryBudgetBackupItem(
                    category: $0.category,
                    amount: $0.normalizedAmount,
                    amountMinorUnits: $0.money.minorUnits
                )
            },
            settings: settings.cleaned
        )
        let encoder = JSONEncoder()
        // V2 uses an absolute ISO 8601 timestamp so changing time zones
        // between export and restore cannot move an expense to another day.
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = .prettyPrinted
        let data = try encoder.encode(backup)
        // A file that can't be restored must never be called a backup.
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        try BackupRestorer.validate(decoder.decode(AppBackup.self, from: data))
        return data
    }
}

/// A legacy export has no stable identifiers or recurrence state. Restoring it
/// safely must never guess which records are recurrence templates.
struct ImportedBackup {
    let backup: AppBackup
    let isLegacy: Bool
}

/// Merge intentionally only adds records that do not already exist. This makes
/// importing a backup safe when the current device has newer edits. Replacing
/// is the explicit recovery path after the user has saved a safety backup.
enum BackupRestoreMode {
    case merge
    case replace
}

enum BackupRestorer {
    /// Applies a validated backup in one save. Any save error is left for the
    /// caller to roll back, so a failed restore never leaves a partial result.
    /// Returns settings only for an explicit replacement; merging records must
    /// not silently overwrite someone’s current notification or budget choices.
    static func apply(
        _ importedBackup: ImportedBackup,
        mode: BackupRestoreMode,
        in modelContext: ModelContext
    ) throws -> BackupSettings? {
        try validate(importedBackup.backup)

        let existingExpenses = try modelContext.fetch(FetchDescriptor<Expense>())
        let existingByID = Dictionary(grouping: existingExpenses, by: \.id)
        // Nearly always one item for each ID. Restoring one file on two phones
        // that sync leaves two records with one ID, and a backup holds both.
        var savedIDs: [UUID] = []
        var itemsByID: [UUID: [ExpenseBackupItem]] = [:]
        for item in importedBackup.backup.expenses {
            let id = importedBackup.isLegacy ? UUID() : (item.id ?? UUID())
            if itemsByID[id] == nil { savedIDs.append(id) }
            itemsByID[id, default: []].append(item)
        }
        var matched = Set<ObjectIdentifier>()

        for id in savedIDs {
            var items = itemsByID[id] ?? []
            var records = existingByID[id] ?? []
            var freeIDs = records.isEmpty ? [id] : []
            // A second item gets an ID of its own, always the same one, so
            // merging the file again finds it and adds nothing.
            var number = 1
            while items.count > 1, freeIDs.count < items.count {
                let copy = copyID(of: id, number: number)
                number += 1
                guard itemsByID[copy] == nil else { continue }
                if let known = existingByID[copy] { records += known } else { freeIDs.append(copy) }
            }

            func match(_ record: Expense, with item: ExpenseBackupItem) {
                matched.insert(ObjectIdentifier(record))
                // A merge never changes a matching local record. The local copy
                // might be newer than the backup, and we have no edit timestamp
                // that could resolve that safely.
                if mode == .replace { update(record, from: item) }
            }
            // Those that are the same find each other first. Each record is for
            // one item only.
            items.removeAll { item in
                guard let same = records.firstIndex(where: { isSame($0, item) }) else { return false }
                match(records.remove(at: same), with: item)
                return true
            }
            for item in items {
                if !records.isEmpty {
                    match(records.removeFirst(), with: item)
                } else {
                    let expense = Expense(
                        id: freeIDs.removeFirst(),
                        amount: item.normalizedAmount,
                        amountMinorUnits: item.money.minorUnits,
                        category: item.category,
                        note: item.note,
                        date: item.date
                    )
                    update(expense, from: item)
                    modelContext.insert(expense)
                }
            }
        }

        if mode == .replace {
            for expense in existingExpenses where !matched.contains(ObjectIdentifier(expense)) {
                modelContext.delete(expense)
            }
        }

        // Two phones can each set a limit for one category before they sync. The
        // first is the one the app shows.
        var incomingCategories = Set<String>()
        let incomingBudgets = importedBackup.backup.categoryBudgets.filter { $0.isLimit && incomingCategories.insert($0.category).inserted }
        let existingBudgets = try modelContext.fetch(FetchDescriptor<CategoryBudget>())
        let budgetsByCategory = Dictionary(grouping: existingBudgets, by: \.category)
        var matchedBudgets = Set<ObjectIdentifier>()

        for item in incomingBudgets {
            if let existing = budgetsByCategory[item.category]?.first {
                matchedBudgets.insert(ObjectIdentifier(existing))
                if mode == .replace {
                    existing.setMoney(item.money)
                }
            } else {
                modelContext.insert(
                    CategoryBudget(
                        category: item.category,
                        amount: item.normalizedAmount,
                        amountMinorUnits: item.money.minorUnits
                    )
                )
            }
        }

        if mode == .replace {
            for budget in existingBudgets where !matchedBudgets.contains(ObjectIdentifier(budget)) {
                modelContext.delete(budget)
            }
        }

        try modelContext.save()
        return mode == .replace ? importedBackup.backup.settings?.cleaned : nil
    }

    /// An ID for a second record that shares one. It is always the same, so
    /// merging a file again adds nothing.
    private static func copyID(of id: UUID, number: Int) -> UUID {
        let digest = Array(SHA256.hash(data: Data("\(id.uuidString) \(number)".utf8)))
        return NSUUID(uuidBytes: Array(digest.prefix(16))) as UUID
    }

    /// Backups keep whole seconds.
    private static func isSame(_ expense: Expense, _ item: ExpenseBackupItem) -> Bool {
        expense.money == item.money && expense.category == item.category && expense.note == item.note
            && abs(expense.date.timeIntervalSince(item.date)) < 1
            && expense.safeFrequency == (item.frequency ?? .none) && expense.isRecurringChild == (item.isRecurringChild ?? false)
    }

    private static func update(_ expense: Expense, from item: ExpenseBackupItem) {
        expense.setMoney(item.money)
        expense.category = item.category
        expense.note = item.note
        expense.date = item.date
        expense.frequency = item.frequency ?? RecurrenceFrequency.none
        expense.lastProcessedDate = item.lastProcessedDate
        expense.isRecurringChild = item.isRecurringChild ?? false
    }

    static func validate(_ backup: AppBackup) throws {
        guard backup.formatVersion > 0, backup.formatVersion <= AppBackup.currentFormatVersion else {
            throw CocoaError(.fileReadCorruptFile)
        }

        // Records of 0.00 or below from earlier versions remain restorable. New
        // input blocks them, but rejecting older backup data would break
        // migration, and one of them would block every backup.
        for expense in backup.expenses {
            guard isValidBackupExpenseAmount(expense) else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }

        for budget in backup.categoryBudgets where budget.isLimit {
            guard budget.amount.isFinite,
                  budget.money.minorUnits <= ExpenseInputValidator.maximumInputMinorUnits,
                  isConsistent(budget.amount, minorUnits: budget.amountMinorUnits) else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }

        if let settings = backup.settings {
            guard settings.notifyTime.isFinite, settings.notifyTime >= 0 else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
    }

    private static func isValidBackupExpenseAmount(_ item: ExpenseBackupItem) -> Bool {
        item.amount.isFinite &&
        abs(item.normalizedAmount) <= Money(minorUnits: ExpenseInputValidator.maximumInputMinorUnits).amount &&
        isConsistent(item.amount, minorUnits: item.amountMinorUnits)
    }

    private static func isConsistent(_ amount: Double, minorUnits: Int64?) -> Bool {
        guard let minorUnits else { return true }
        return Money(amount).minorUnits == minorUnits
    }
}

enum BackupMigration {
    /// V1 did not save stable IDs, recurrence-processing state, or child flags.
    /// Keep its recurring templates alive from their next scheduled cycle while
    /// preserving previously generated `(Auto)` entries as children.
    static func upgradeLegacyExpenses(_ items: [ExpenseBackupItem], referenceDate: Date = Date()) -> AppBackup {
        let upgraded = items.map { item in
            let frequency = item.frequency ?? .none
            let isGeneratedChild = item.note == "(Auto)" || item.note.hasSuffix(" (Auto)")
            let lastProcessedDate = isGeneratedChild
                ? nil
                : RecurrenceEngine.mostRecentScheduledDate(
                    initialDate: item.date,
                    frequency: frequency,
                    noLaterThan: referenceDate
                )

            return ExpenseBackupItem(
                id: nil,
                amount: item.amount,
                amountMinorUnits: item.amountMinorUnits,
                category: item.category,
                note: item.note,
                date: item.date,
                frequency: frequency,
                lastProcessedDate: lastProcessedDate,
                isRecurringChild: isGeneratedChild
            )
        }
        return AppBackup(expenses: upgraded, categoryBudgets: [], settings: nil)
    }
}

// MARK: - Enums
enum TimeRange: Int, CaseIterable, Identifiable {
    case thisMonth = 0; case lastMonth = 1; case thisYear = 2; case all = 3
    var id: Int { self.rawValue }
    var displayName: String { L10n.timeRanges[self.rawValue] }
}

// ✨ 关键修复：InsightTab 更新为 Trends 和 Activity
enum InsightTab: String, CaseIterable, Identifiable {
    case trends, activity
    var id: String { self.rawValue }
    
    var displayName: String {
        switch self {
        case .trends: return L10n.trends
        case .activity: return L10n.activity
        }
    }
}
