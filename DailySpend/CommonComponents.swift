import SwiftUI

// MARK: - Expense Row Card
struct ExpenseRowCard: View {
    let expense: Expense
    let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
    
    // 辅助计算属性：检查是否是当前年份
    var isCurrentYear: Bool {
        Calendar.current.component(.year, from: expense.date) == Calendar.current.component(.year, from: Date())
    }
    
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ZStack {
                Circle().fill(expense.color.opacity(0.15)).frame(width: 48, height: 48)
                Image(systemName: expense.icon).foregroundStyle(expense.color).font(.title3)
            }
            VStack(alignment: .leading, spacing: 6) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(L10n.categoryName(expense.category)).font(.body.weight(.semibold))
                        Spacer(minLength: 0)
                        amountLabel.fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.categoryName(expense.category)).font(.body).fontWeight(.semibold)
                        amountLabel
                    }
                }

                Text(expense.date.formatted(isCurrentYear
                    ? .dateTime.day().month() : .dateTime.year().month().day()))
                    .font(.caption).foregroundStyle(.secondary)
                if expense.safeFrequency != .none || expense.isRecurringChild {
                    Label(L10n.isZh ? "定期支出" : "Recurring", systemImage: "arrow.triangle.2.circlepath")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                // One line keeps every row the same compact height; the full
                // note opens with the expense.
                if !expense.notePreview.isEmpty {
                    Text(expense.notePreview)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
        .contentShape(Rectangle())
    }

    private var amountLabel: some View {
        Text("-\(expense.normalizedAmount.formatted(.currency(code: L10n.currencyCode)))")
            .font(.system(.headline, design: .rounded).weight(.bold))
            .monospacedDigit()
            .foregroundStyle(.primary)
    }
}

// MARK: - Category Button
struct CategoryButton: View {
    let item: (name: String, icon: String, color: Color)
    let isSelected: Bool
    let action: () -> Void
    @Environment(\.devicePosture) private var posture
    @Environment(\.outerScreen) private var outerScreen
    @Environment(\.dynamicTypeSize) private var typeSize

    /// "Entertainment" is a little too long beside iPhone Duo's column of
    /// buttons, and broke into two lines. Large text still takes two.
    private var isNarrow: Bool { (posture != .compact || outerScreen != nil) && typeSize < .xxLarge }
    
    var body: some View {
        Button(action: { action(); UISelectionFeedbackGenerator().selectionChanged() }) {
            VStack(spacing: 10) {
                ZStack {
                    Circle().fill(isSelected ? item.color : Color(uiColor: .tertiarySystemGroupedBackground)).frame(width: 64, height: 64).shadow(color: isSelected ? item.color.opacity(0.4) : .black.opacity(0.05), radius: isSelected ? 8 : 2, y: isSelected ? 4 : 1)
                    Image(systemName: item.icon).font(.title2).fontWeight(.semibold).foregroundStyle(isSelected ? .white : .gray)
                }
                Text(L10n.categoryName(item.name)).font(.caption).fontWeight(.medium).foregroundStyle(isSelected ? item.color : .secondary)
                    .lineLimit(isNarrow ? 1 : nil)
                    .minimumScaleFactor(isNarrow ? 0.8 : 1)
            }
        }
        .buttonStyle(.plain)
        .scaleEffect(isSelected ? 1.05 : 1.0)
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: isSelected)
    }
}

// MARK: - Number Field

/// What was typed in fields that are made again when an iPhone Duo folds.
final class TypedNumbers {
    nonisolated deinit { }
    var texts: [String: String] = [:]
    var folded: Date?

    /// The text to go on with, right after folding. Any other time a field
    /// shows its number the usual way.
    func text(for field: String, value: Double?, now: Date = Date()) -> String? {
        guard let folded, now.timeIntervalSince(folded) < 4, let value, let typed = texts[field], NumberField.number(from: typed) == value else { return nil }
        return typed
    }
}

extension EnvironmentValues {
    @Entry var typedNumbers: TypedNumbers?
}

/// A text field for a number.
///
/// It holds the text as typed and works the number out from it. A field bound
/// to the number itself can redraw "4" as "4.00" while someone is still
/// typing, on a slower or busy iPhone, and the next digits then land after the
/// cents: 12.34 was saved as 1.00. Apple's number format also reads only the
/// start of a text, so "1,2", left after deleting digits from 1,234, became 1.
struct NumberField: View {
    private let placeholder: String
    @Binding private var value: Double?
    private let minimumFractionDigits: Int
    /// The number for an empty field. When there is one, text that isn't a
    /// number changes nothing.
    private let emptyValue: Double?
    /// The font for what the field shows, for one that adapts to it.
    private let font: ((String) -> Font)?
    @State private var text = ""
    /// The text the field last handed over, or showed when editing began.
    @State private var lastTyped = ""
    @FocusState private var isFocused: Bool
    @Environment(\.outerScreen) private var outerScreen
    /// Its name in `typedNumbers`, for a field that folding makes again.
    private let keptAs: String?
    @Environment(\.typedNumbers) private var typedNumbers
    /// The text as it was typed when the phone folded and the keyboard went.
    @State private var unfinished = ""
    @State private var typing = FoldedWhileTyping()

    init(_ placeholder: String, value: Binding<Double?>, minimumFractionDigits: Int = 0, keptAs: String? = nil, font: ((String) -> Font)? = nil) {
        self.placeholder = placeholder
        _value = value
        self.minimumFractionDigits = minimumFractionDigits
        emptyValue = nil
        self.keptAs = keptAs
        self.font = font
    }

    /// For a number that is always there. An empty field means 0, as its
    /// placeholder says; text that isn't a number changes nothing.
    init(_ placeholder: String, value: Binding<Double>) {
        self.placeholder = placeholder
        _value = Binding(get: { value.wrappedValue }, set: { value.wrappedValue = $0 ?? 0 })
        minimumFractionDigits = 0
        emptyValue = 0
        keptAs = nil
        font = nil
    }

    /// The number changes in the same step as the text, so a button never uses
    /// an older number than the one on screen.
    private var typedText: Binding<String> {
        Binding(get: { text }, set: { newText in
            // When editing ends, the field hands over its text once more. That
            // isn't typing, and mustn't undo a number that Quick Add or a
            // receipt has just filled in.
            guard newText != lastTyped else { return }
            lastTyped = newText
            guard newText != text else { return }
            text = newText
            if let keptAs { typedNumbers?.texts[keptAs] = newText }
            let isEmpty = newText.allSatisfy(\.isWhitespace)
            guard let number = isEmpty ? emptyValue : Self.number(from: newText) else {
                if emptyValue == nil { value = nil }
                return
            }
            value = number
        })
    }

    var body: some View {
        TextField(placeholder, text: typedText)
            .transformEnvironment(\.font) { if let font { $0 = font(text) } }
            .focused($isFocused)
            .onAppear { if !isFocused { text = shown(value) } }
            // Filled in by a receipt, Quick Add, or a split, not by typing
            // here. Edit stores 0 for text that isn't a number, so nil and 0
            // are the same.
            .onChange(of: value) {
                guard (value ?? 0) != (Self.number(from: text) ?? 0) else { return }
                text = shown(value)
            }
            .onChange(of: isFocused) { _, focused in
                if focused {
                    // After folding, typing goes on where it stopped: "12" and
                    // not "12.00", or a 5 would come after the cents.
                    if let moment = typing.moment, Date().timeIntervalSince(moment) < 3, Self.number(from: unfinished) == value { text = unfinished }
                    typing = FoldedWhileTyping()
                    if let keptAs, let typed = typedNumbers?.text(for: keptAs, value: value) { text = typed }
                    lastTyped = text
                } else {
                    unfinished = text
                    typing.stopped = Date()
                    // "12.345" becomes the 12.35 that is shown, so it can be saved.
                    if let typed = value { value = Money(typed).amount }
                    text = shown(value)
                }
            }
            .onChange(of: outerScreen == nil) { _, _ in typing.folded = Date() }
    }

    private func shown(_ number: Double?) -> String {
        Self.text(for: number, minimumFractionDigits: minimumFractionDigits)
    }

    /// `NumberFormatter` follows Settings > Number Format, like the keypad and
    /// `number(from:)`; `.formatted` doesn't, and "57.50" could be read back as
    /// 5,750.
    nonisolated static func text(for number: Double?, minimumFractionDigits: Int = 0, isGrouped: Bool = true, locale: Locale = .autoupdatingCurrent) -> String {
        guard let number else { return "" }
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = isGrouped
        formatter.minimumFractionDigits = minimumFractionDigits
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: number)) ?? ""
    }

    /// Nil unless the whole text is a number, so "4.5.6" can't be saved as 4.5.
    /// Digits deleted from "1,234.50" leave "1,23", which still means 123.
    /// Pasted text may have one currency ("1500元") and spaces between
    /// thousands ("1 234,56"), but "3 50" isn't 350. One separator too many at
    /// the end ("3.54.") changes nothing.
    nonisolated static func number(from text: String, locale: Locale = .autoupdatingCurrent) -> Double? {
        func isCurrency(_ character: Character) -> Bool { character.isCurrencySymbol || character == "元" }
        var digits = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if digits.first.map(isCurrency) == true { digits.removeFirst() } else if digits.last.map(isCurrency) == true { digits.removeLast() }
        digits = digits.replacingOccurrences(of: #"(?<=\d)\s(?=\d{3}(?!\d))"#, with: "", options: .regularExpression)
        if let decimal = locale.decimalSeparator, digits.hasSuffix(decimal), digits.components(separatedBy: decimal).count == 3 {
            digits.removeLast(decimal.count)
        }
        if let grouping = locale.groupingSeparator, !grouping.isEmpty, grouping != locale.decimalSeparator {
            digits = digits.replacingOccurrences(of: grouping, with: "")
        }
        // Some regions show and type other digits, such as ٤٥ for 45.
        digits = String(digits.map { character in
            guard let digit = character.wholeNumberValue, (0...9).contains(digit) else { return character }
            return Character(String(digit))
        })
        return MoneyTextInput.parse(digits, locale: locale)
    }
}
