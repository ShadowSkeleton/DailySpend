import Foundation
import SwiftData
import SwiftUI

// 核心枚举：周期性频率
enum RecurrenceFrequency: String, Codable, CaseIterable, Identifiable {
    case none = "None"
    case daily = "Daily"
    case weekly = "Weekly"
    case monthly = "Monthly"
    case yearly = "Yearly"
    
    var id: String { self.rawValue }
    
    var displayName: String {
        switch self {
        case .none: return L10n.recurrenceNone
        case .daily: return L10n.recurrenceDaily
        case .weekly: return L10n.recurrenceWeekly
        case .monthly: return L10n.recurrenceMonthly
        case .yearly: return L10n.recurrenceYearly
        }
    }
}

// 分类预算模型
@Model
final class CategoryBudget {
    var category: String = ""
    // Kept optional so existing SwiftData stores can migrate additively. A
    // missing value is read from the legacy Double until it is backfilled.
    var amountMinorUnits: Int64? = nil
    var amount: Double = 0.0
    
    init(category: String, amount: Double, amountMinorUnits: Int64? = nil) {
        let money = amountMinorUnits.map(Money.init(minorUnits:)) ?? Money(amount)
        self.category = category
        self.amount = money.amount
        self.amountMinorUnits = money.minorUnits
    }

    var money: Money {
        amountMinorUnits.map(Money.init(minorUnits:)) ?? Money(amount)
    }

    var normalizedAmount: Double { money.amount }

    func setAmount(_ newAmount: Double) {
        let money = Money(newAmount)
        amount = money.amount
        amountMinorUnits = money.minorUnits
    }

    func setMoney(_ money: Money) {
        amount = money.amount
        amountMinorUnits = money.minorUnits
    }

    func backfillMinorUnitsIfNeeded() {
        guard amountMinorUnits == nil else { return }
        amountMinorUnits = Money(amount).minorUnits
    }
}

@Model
final class Expense {
    var id: UUID = UUID()
    // This optional field is an additive, crash-safe migration from legacy
    // Double storage. The old amount remains untouched for recovery.
    var amountMinorUnits: Int64? = nil
    var amount: Double = 0.0
    var category: String = "Other"
    var note: String = ""
    var date: Date = Date()
    
    // 频率：Optional 兼容旧数据
    var frequency: RecurrenceFrequency? = RecurrenceFrequency.none
    
    // 核心字段：记录上一次自动生成的时间
    var lastProcessedDate: Date? = nil
    
    // ✨ 新增字段：标记这是否是自动生成的子账单
    // 作用：让 UI 可以显示 Recurring 图标，但逻辑层知道不要再次处理它
    var isRecurringChild: Bool = false
    
    init(id: UUID = UUID(), amount: Double, amountMinorUnits: Int64? = nil, category: String, note: String, date: Date = Date(), frequency: RecurrenceFrequency = .none, lastProcessedDate: Date? = nil, isRecurringChild: Bool = false) {
        let money = amountMinorUnits.map(Money.init(minorUnits:)) ?? Money(amount)
        self.id = id
        self.amount = money.amount
        self.amountMinorUnits = money.minorUnits
        self.category = category
        self.note = note
        self.date = date
        self.frequency = frequency
        self.lastProcessedDate = lastProcessedDate
        self.isRecurringChild = isRecurringChild
    }
    
    /// Gives the expense another day or rhythm. The entries it has made stay as
    /// they are, and none of them is made again.
    func reschedule(to newDate: Date, frequency newFrequency: RecurrenceFrequency, now: Date = Date()) {
        let isNewFrequency = safeFrequency != newFrequency
        if isNewFrequency || !Calendar.current.isDate(date, inSameDayAs: newDate) {
            lastProcessedDate = RecurrenceEngine.lastProcessed(lastProcessedDate, movedTo: newDate, frequency: newFrequency, isNewFrequency: isNewFrequency, now: now)
        }
        date = newDate
        frequency = newFrequency
    }

    var safeFrequency: RecurrenceFrequency {
        return frequency ?? .none
    }

    /// Presentation-only cleanup for older generated entries. Never rewrite
    /// stored notes during a fetch or strip a user's ordinary non-recurring note.
    var displayNote: String {
        let visibleNote: String
        if isRecurringChild && note == "(Auto)" {
            visibleNote = ""
        } else if isRecurringChild && note.hasSuffix(" (Auto)") {
            visibleNote = String(note.dropLast(" (Auto)".count))
        } else {
            visibleNote = note
        }
        return SplitNote.readableLegacyNote(visibleNote)
    }

    /// The first line of the note, for lists such as Home and Insights.
    /// Scanned notes start with the store name; the full note, including
    /// items and split details, stays in the editor.
    var notePreview: String {
        displayNote
            .split(whereSeparator: \.isNewline)
            .lazy
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? ""
    }

    var money: Money {
        amountMinorUnits.map(Money.init(minorUnits:)) ?? Money(amount)
    }

    var normalizedAmount: Double { money.amount }

    func setAmount(_ newAmount: Double) {
        let money = Money(newAmount)
        amount = money.amount
        amountMinorUnits = money.minorUnits
    }

    func setMoney(_ money: Money) {
        amount = money.amount
        amountMinorUnits = money.minorUnits
    }

    func backfillMinorUnitsIfNeeded() {
        guard amountMinorUnits == nil else { return }
        amountMinorUnits = Money(amount).minorUnits
    }
    
    // UI 配置
    static let categories: [(name: String, icon: String, color: Color)] = [
        ("Food", "fork.knife", .orange),
        ("Grocery", "basket.fill", .green),
        ("Shopping", "bag.fill", .pink),
        ("Transport", "car.fill", .blue),
        ("Housing", "house.fill", .indigo),
        ("Entertainment", "popcorn.fill", .purple),
        ("Health", "heart.fill", .red),
        ("Utilities", "bolt.fill", .yellow),
        ("Other", "creditcard.fill", .gray)
    ]
    
    var color: Color {
        Expense.categories.first(where: { $0.name == category })?.color ?? .gray
    }
    
    var icon: String {
        Expense.categories.first(where: { $0.name == category })?.icon ?? "questionmark.circle"
    }
}

extension Expense {
    /// The values Insights' summaries need, apart from the stored model.
    var spendingRecord: SpendingRecord {
        SpendingRecord(money: money, category: category, note: note, date: date)
    }
}
