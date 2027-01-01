import SwiftUI

/// What is picked on the first page of Home: a category or a day.
struct HomeChoice: Equatable {
    enum Chart: CaseIterable { case categories, days }

    var chart = Chart.categories {
        didSet { if chart != oldValue { clear() } }
    }
    var category: String?
    var day: Date?

    var isEmpty: Bool { category == nil && day == nil }

    mutating func clear() {
        category = nil
        day = nil
    }

    /// The expenses of a month that belong to what is picked.
    func expenses(in month: [Expense], calendar: Calendar = .current) -> [Expense] {
        if let day { return month.filter { calendar.isDate($0.date, inSameDayAs: day) } }
        if let category { return month.filter { $0.category == category } }
        return month
    }
}

/// Connects the open form with the page beside it. The form alone knows its
/// category and day, and tells them. A tap on the page is a request to change
/// one of them. If both sides kept a value, each would correct the other
/// without end. Nothing is saved by it.
@Observable
final class ExpenseFormLink {
    nonisolated deinit { }

    struct Request: Equatable {
        var category: String?
        var day: Date?
        /// The same request twice is still two.
        var number = 0
    }

    /// What a scan filled the form with, and the receipt it was read from.
    struct Receipt {
        let draft: ReceiptDraft
        let sheet: ReceiptSheet?
    }

    fileprivate(set) var category: String?
    fileprivate(set) var day: Date?
    /// The form's amount once typing rests, to check it against the receipt.
    fileprivate(set) var amount: Money?
    private(set) var request = Request()
    private(set) var receipt: Receipt?
    /// Counts how often the page closed what a scan found.
    private(set) var dismissals = 0
    /// The form's own scans.
    private(set) var scanner: ReceiptScanController?

    func follow(_ scanner: ReceiptScanController) {
        self.scanner = scanner
    }

    func show(_ draft: ReceiptDraft, sheet: ReceiptSheet?) {
        receipt = Receipt(draft: draft, sheet: sheet)
    }

    func dismissReceipt() {
        receipt = nil
        dismissals += 1
    }

    /// The form is gone, and with it the photo, whether it was saved or not.
    func close() {
        scanner?.cancel()
        scanner = nil
        receipt = nil
        amount = nil
    }

    func pick(category: String? = nil, day: Date? = nil) {
        request = Request(category: category, day: day, number: request.number + 1)
    }

    /// The page's side of `category`: a form always has one, so tapping it
    /// again changes nothing.
    var pickedCategory: String? {
        get { category }
        set { if let newValue { pick(category: newValue) } }
    }
}

/// Tells the page beside a form what the form has, and does what is tapped
/// there.
struct ExpenseFormFollower: ViewModifier {
    let form: ExpenseFormLink?
    @Binding var category: String
    @Binding var date: Date
    var amount: Money?

    func body(content: Content) -> some View {
        content
            .onChange(of: amount, initial: true) { _, amount in form?.amount = amount }
            .onChange(of: category, initial: true) { _, category in form?.category = category }
            .onChange(of: date, initial: true) { _, date in form?.day = date }
            .onChange(of: form?.request) { _, request in
                if let picked = request?.category { category = picked }
                if let day = request?.day { date = date.moved(toDayOf: day) }
            }
    }
}

extension Date {
    /// The same time on another day, so an expense keeps its place among
    /// those of that day.
    func moved(toDayOf day: Date, calendar: Calendar = .current) -> Date {
        let time = calendar.dateComponents([.hour, .minute, .second], from: self)
        return calendar.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0, of: day) ?? day
    }
}

/// Puts a sheet over the second page of an open iPhone Duo, and a form over the
/// whole outer screen of a closed one. Everywhere else it is the sheet it always
/// was, and it stays the same sheet when the phone folds.
struct SecondPagePresentation: ViewModifier {
    /// Off for what iOS lays out itself, such as the share sheet.
    var isForm = true
    /// Off where a tap on the first page would close the form, or change what
    /// it was filled with.
    var leavesFirstPageUsable = true
    /// For a list, which would let the page behind it shine through.
    var isOpaque = false
    @Environment(\.devicePosture) private var posture
    @Environment(\.deviceFold) private var fold
    @Environment(\.outerScreen) private var outerScreen
    /// iOS doesn't move an open form while the phone turns, so it is asked again
    /// once the turn is over.
    @State private var turns = 0
    @Environment(\.isDuo) private var isDuo

    /// The second page with the column of buttons beside it, less the space
    /// iOS keeps around a sheet. Both pages are as wide as the fold is far in.
    nonisolated static func size(beside fold: DeviceFold) -> CGSize {
        CGSize(width: fold.middle - 16, height: fold.frame.height - 16)
    }

    func body(content: Content) -> some View {
        #if compiler(>=6.4)
        // Only values depend on the phone. A branch that changed while a form
        // is open would make the form again, without what was typed in it.
        if DuoFeatures.twoPages, #available(iOS 27.1, *) {
            let isPage = posture == .openFlat
            content
                .modifier(OpaquePresentation(isOn: isOpaque))
                .presentationSizing(SecondPageSizing(page: isPage ? fold.map(Self.size(beside:)) : nil, turns: turns))
                .presentationPlacement(isPage ? .trailing : .automatic)
                .presentationDetents([.large])
                .presentationCompactAdaptation(isForm && (outerScreen != nil || fold != nil) ? .fullScreenCover : .automatic)
                .presentationBackgroundInteraction(isPage && leavesFirstPageUsable ? .enabled(upThrough: .large) : isDuo ? .disabled : .automatic)
                .task(id: posture) {
                    guard fold != nil || outerScreen != nil else { return }
                    // The sooner it listens, the less anyone sees: the large
                    // screen is still dark at first.
                    for wait in [50, 50, 60, 80, 100, 160, 200] {
                        try? await Task.sleep(for: .milliseconds(wait))
                        guard !Task.isCancelled else { return }
                        turns += 1
                    }
                }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

/// `isOn` never changes while the sheet is open.
private struct OpaquePresentation: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.presentationBackground(Color(uiColor: .systemGroupedBackground))
        } else {
            content
        }
    }
}

/// A page, or what iOS thinks best. The form inside still gives way to the
/// column of buttons and to the keyboard.
@available(iOS 18.0, *)
private struct SecondPageSizing: PresentationSizing {
    let page: CGSize?
    let turns: Int

    func proposedSize(for root: PresentationSizingRoot, context: PresentationSizingContext) -> ProposedViewSize {
        page.map(ProposedViewSize.init) ?? AutomaticPresentationSizing.automatic.proposedSize(for: root, context: context)
    }
}

/// Keeps Cancel and the title of a form in sight on iPhone Duo, open or
/// closed. Beside the column of buttons, iOS slides the bar away as soon as a
/// form scrolls, and this one scrolls by itself when the amount is typed.
struct FixedFormBar: ViewModifier {
    @Environment(\.isDuo) private var isDuo

    func body(content: Content) -> some View {
        #if compiler(>=6.4)
        if DuoFeatures.twoPages, #available(iOS 27.1, *) {
            content.toolbarMinimizationBehavior(isDuo ? .never : .automatic, for: .navigationBar)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

// MARK: - Two pages

/// Home on an open iPhone Duo: the month on one page, and what it was made of
/// on the other.
struct HomePages: View {
    @Binding var month: Date
    /// Those of the month.
    let expenses: [Expense]
    @Binding var choice: HomeChoice
    /// The open form, if there is one.
    let form: ExpenseFormLink?
    /// What a scan found, also in the moment before its form is open. Without
    /// it the month would flash up between the two.
    let link: ExpenseFormLink
    /// Home's own scans, which open a form when they are done.
    let scanner: ReceiptScanController
    @Binding var showsMonthPicker: Bool
    let themeColor: Color
    let isBudgetEnabled: Bool
    let budgetAmount: Double
    let categoryBudgets: [CategoryBudget]
    let onEdit: (Expense) -> Void
    let onDelete: (Expense) -> Void
    let onAdd: () -> Void
    let onOpenSplitBill: () -> Void

    var body: some View {
        let scan = form == nil ? scanner : form?.scanner
        FoldAwarePanes {
            let showsReceipt = scan?.isReading == true || link.receipt != nil
            ZStack {
                if showsReceipt {
                    HomeReceiptPage(scan: scan, form: link, themeColor: themeColor)
                        .transition(.opacity)
                } else {
                    HomeMonthPage(month: $month, expenses: expenses, choice: $choice, form: form, showsMonthPicker: $showsMonthPicker, themeColor: themeColor,
                                  isBudgetEnabled: isBudgetEnabled, budgetAmount: budgetAmount, categoryBudgets: categoryBudgets)
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.2), value: showsReceipt)
        } secondary: {
            HomeExpensesPage(isWaiting: scanner.isReading, month: month, isEmpty: expenses.isEmpty, shown: choice.expenses(in: expenses), choice: $choice, themeColor: themeColor,
                             onEdit: onEdit, onDelete: onDelete, onAdd: onAdd, onOpenSplitBill: onOpenSplitBill)
        }
        // The bar at the top is empty: its buttons are in the column at the side.
        .ignoresSafeArea(.container, edges: .top)
        // The keyboard belongs to the form on top of the second page.
        .ignoresSafeArea(.keyboard, edges: .bottom)
    }
}

/// The receipt being read, or the one the form was filled from, in place of
/// the month until the form is done.
private struct HomeReceiptPage: View {
    let scan: ReceiptScanController?
    let form: ExpenseFormLink
    let themeColor: Color

    var body: some View {
        let reading = scan.flatMap { $0.isReading ? $0 : nil }
        let draft = reading == nil ? form.receipt?.draft.checked(with: form.amount) : nil
        ZStack {
            if let reading {
                ReceiptReadingPage(sheet: reading.sheet, places: reading.places, themeColor: themeColor, onCancel: reading.cancel)
                    .transition(.asymmetric(insertion: .identity, removal: .opacity))
                    .zIndex(1)
            } else {
                ReceiptPhotoPage(sheet: form.receipt?.sheet, total: draft?.totalPlace,
                                 totalColor: draft.map { ReceiptDraftWords(draft: $0, context: .expense).totalColor(themeColor) } ?? themeColor, themeColor: themeColor) {
                    if let draft {
                        ReceiptDraftBanner(draft: draft, context: .expense, themeColor: themeColor, isOnPage: true) {
                            withAnimation(.snappy) { form.dismissReceipt() }
                        }
                    }
                }
                .transition(.asymmetric(insertion: .identity, removal: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: reading == nil)
    }
}

private struct HomeMonthPage: View {
    @Binding var month: Date
    let expenses: [Expense]
    @Binding var choice: HomeChoice
    let form: ExpenseFormLink?
    @Binding var showsMonthPicker: Bool
    let themeColor: Color
    let isBudgetEnabled: Bool
    let budgetAmount: Double
    let categoryBudgets: [CategoryBudget]

    var body: some View {
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 8) {
                    Text(verbatim: "DailySpend")
                        .font(.largeTitle.bold())
                        .lineLimit(1)
                        .accessibilityAddTraits(.isHeader)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 20)
                    HomeHeaderView(currentMonth: $month, showsMonthPicker: $showsMonthPicker, total: expenses.reduce(0) { $0 + $1.normalizedAmount },
                                   themeColor: themeColor, isBudgetEnabled: isBudgetEnabled, budgetAmount: budgetAmount,
                                   categoryBudgets: categoryBudgets, monthlyExpenses: expenses, fillsPage: true, canPickMonth: form == nil) {
                        HomeMonthChart(month: month, expenses: expenses, choice: $choice, form: form, themeColor: themeColor)
                            .opensGently(from: 0.2, to: 0.6)
                    }
                }
                .padding(.top, InsightsPages.top)
                .padding(.bottom, InsightsPages.bottom)
                // The chart takes what the page has left. Larger text scrolls.
                .frame(minHeight: page.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .ignoresSafeArea(edges: .bottom)
    }
}

/// The month by category or by day, inside its card.
private struct HomeMonthChart: View {
    let month: Date
    let expenses: [Expense]
    @Binding var choice: HomeChoice
    let form: ExpenseFormLink?
    let themeColor: Color

    /// While a form is open, the page shows the form's category and day.
    private var category: Binding<String?> {
        if let form { @Bindable var form = form; return $form.pickedCategory }
        return $choice.category
    }

    var body: some View {
        Picker(L10n.isZh ? "查看方式" : "Show", selection: $choice.chart) {
            Text(L10n.isZh ? "分类" : "Categories").tag(HomeChoice.Chart.categories)
            Text(L10n.isZh ? "日期" : "Days").tag(HomeChoice.Chart.days)
        }
        .pickerStyle(.segmented)
        .padding(.top, 4)
        .accessibilityIdentifier("home-chart-picker")

        switch choice.chart {
        case .categories:
            HomeCategories(expenses: expenses, selectedCategoryName: category)
        case .days:
            MonthDays(month: month, totals: totals, selectedDate: form == nil ? choice.day : form?.day, themeColor: themeColor,
                      isCompact: Calendar.current.weekRows(in: month) > 5) { day in
                withAnimation(.snappy) {
                    if let form {
                        form.pick(day: day)
                    } else {
                        choice.day = choice.day.map { Calendar.current.isDate($0, inSameDayAs: day) } == true ? nil : day
                    }
                }
            }
        }
    }

    private var totals: [Date: Double] {
        Dictionary(grouping: expenses) { Calendar.current.startOfDay(for: $0.date) }
            .mapValues { $0.reduce(Money.zero) { $0 + $1.money }.amount }
    }
}

/// The ring, and the names of its colors. A name works like its part.
private struct HomeCategories: View {
    let expenses: [Expense]
    @Binding var selectedCategoryName: String?

    /// Room for "Entertainment", so larger text takes fewer columns.
    @ScaledMetric(relativeTo: .caption2) private var nameWidth = 74.0

    var body: some View {
        // The form can be on a category without expenses this month.
        let stats = CategoryRing.stats(of: expenses)
        let shown = selectedCategoryName.flatMap { name in stats.contains { $0.name == name } ? name : nil }
        CategoryRing(expenses: expenses, selectedCategoryName: $selectedCategoryName, fillsPage: true)
            .frame(minHeight: 150, maxHeight: .infinity)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: max(80, nameWidth)), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 2) {
            ForEach(stats, id: \.name) { item in
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) {
                        selectedCategoryName = selectedCategoryName == item.name ? nil : item.name
                    }
                    UISelectionFeedbackGenerator().selectionChanged()
                } label: {
                    HStack(spacing: 5) {
                        Circle().fill(item.color).frame(width: 8, height: 8)
                        Text(item.displayName)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(shown == item.name ? Color.primary : Color.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .opacity(shown == nil || shown == item.name ? 1 : 0.5)
                    .frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(item.total.formatted(.currency(code: L10n.currencyCode)))
                .accessibilityAddTraits(shown == item.name ? .isSelected : [])
            }
        }
    }
}

private struct HomeExpensesPage: View {
    /// For a scan, which opens a form here when it is done.
    let isWaiting: Bool
    let month: Date
    let isEmpty: Bool
    let shown: [Expense]
    @Binding var choice: HomeChoice
    let themeColor: Color
    let onEdit: (Expense) -> Void
    let onDelete: (Expense) -> Void
    let onAdd: () -> Void
    let onOpenSplitBill: () -> Void

    /// The first cards leave the fold in this order.
    private var places: [Expense.ID: Int] {
        DuoOpening.places(of: shown.map(\.id))
    }

    var body: some View {
        if isEmpty {
            HomeEmptyState(onAddExpense: onAdd, onOpenSplitBill: onOpenSplitBill)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxHeight: .infinity)
                .opensAsPage()
        } else {
            let places = places
            VStack(spacing: 8) {
                HomeExpensesTitle(month: month, total: shown.reduce(Money.zero) { $0 + $1.money }, choice: $choice, themeColor: themeColor)
                    .opensGently(from: 0, to: 0.5)
                List {
                    if shown.isEmpty {
                        Text(L10n.noSpendDay)
                            .font(.subheadline.bold())
                            .foregroundStyle(themeColor)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                    ForEach(shown) { expense in
                        HomeExpenseRow(expense: expense, onEdit: onEdit, onDelete: onDelete, place: DuoFeatures.openingAnimation ? places[expense.id] ?? 6 : nil)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .disabled(isWaiting)
            }
            .opensFromFold()
        }
    }
}

/// "Recent Transactions" with the month, or what is picked with its total.
private struct HomeExpensesTitle: View {
    let month: Date
    let total: Money
    @Binding var choice: HomeChoice
    let themeColor: Color

    private var picked: String? {
        choice.day?.formatted(.dateTime.month(.abbreviated).day()) ?? choice.category.map(L10n.categoryName)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            if let picked {
                Text("\(picked) · \(total.amount.formatted(.currency(code: L10n.currencyCode)))")
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .accessibilityIdentifier("home-picked-total")
                Spacer()
                Button(L10n.isZh ? "显示全部" : "Show All") {
                    withAnimation(.snappy) { choice.clear() }
                }
                .foregroundStyle(themeColor)
                .buttonStyle(.plain)
            } else {
                Text(L10n.recentTransactions)
                    .foregroundStyle(.secondary)
                Spacer()
                Text(month.formatted(.dateTime.month().year()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .font(.headline)
        .padding(.horizontal, 20)
        .frame(minHeight: 41)
        .padding(.top, InsightsPages.top)
    }
}
