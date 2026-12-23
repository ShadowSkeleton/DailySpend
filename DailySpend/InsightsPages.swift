import SwiftUI

/// Insights on an open iPhone Duo. The same cards as everywhere else, on two
/// pages that answer each other: what is picked on one changes the other.
struct InsightsPages: View {
    let expenses: [Expense]
    let categoryBudgets: [CategoryBudget]
    let budget: Money?
    let isBudgetEnabled: Bool
    let budgetAmount: Double
    @Binding var tab: InsightTab
    @Binding var trends: TrendsChoice
    @Binding var glance: GlanceState
    @Binding var currentMonth: Date
    @Binding var selectedDate: Date?
    @Binding var showsCalendarMonthPicker: Bool
    let themeColor: Color
    let cardBackground: Color

    /// Without a navigation bar the pages begin at the very top of the screen.
    private static let top: CGFloat = 28

    var body: some View {
        let now = Date()
        let shown = expenses.filter { trends.timeRange.contains($0.date, now: now) }
        // A category picked in another period may have nothing in this one.
        let category = trends.categoryName.flatMap { name in shown.contains { $0.category == name } ? name : nil }
        FoldAwarePanes {
            first(shown, category: category)
        } secondary: {
            second(shown, category: category)
        }
    }

    // MARK: The month, and where it went over time

    private func first(_ shown: [Expense], category: String?) -> some View {
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 14) {
                    title
                    InsightsGlanceCard(expenses: expenses, budget: budget, themeColor: themeColor, state: $glance, isSplit: true)
                    if tab == .trends {
                        PeriodPicker(choice: $trends, themeColor: themeColor, isOneLine: true)
                        if !shown.isEmpty {
                            SpendingTrendChart(
                                expenses: shown,
                                timeRange: trends.timeRange,
                                summary: PeriodRecap.make(records: expenses.filter { category == nil || $0.category == category }.map(\.spendingRecord),
                                                          period: trends.timeRange.summaryPeriod(), budget: nil),
                                cardBackground: cardBackground,
                                themeColor: themeColor,
                                categoryName: category,
                                fillsHeight: true
                            )
                        }
                    } else {
                        CalendarView(
                            currentMonth: $currentMonth,
                            selectedDate: $selectedDate,
                            showsMonthPicker: $showsCalendarMonthPicker,
                            expenses: expenses,
                            themeColor: themeColor,
                            cardBackground: cardBackground,
                            isBudgetEnabled: isBudgetEnabled,
                            budgetAmount: budgetAmount,
                            isCompact: Self.weeks(in: currentMonth) > 5
                        )
                    }
                }
                .padding(.top, Self.top)
                .padding(.bottom, 16)
                // The chart takes what the page has left. Larger text scrolls.
                .frame(minHeight: page.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var title: some View {
        HStack(spacing: 16) {
            Text(L10n.insights)
                .font(.largeTitle.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            CustomTabSwitcher(selectedTab: $tab, themeColor: themeColor)
                .frame(maxWidth: 220)
        }
        .padding(.horizontal, 20)
    }

    /// How many rows the calendar needs.
    static func weeks(in month: Date, calendar: Calendar = .current) -> Int {
        guard let first = calendar.dateInterval(of: .month, for: month)?.start,
              let days = calendar.range(of: .day, in: .month, for: month)?.count else { return 5 }
        return (calendar.component(.weekday, from: first) - 1 + days + 6) / 7
    }

    // MARK: What it was spent on

    private func second(_ shown: [Expense], category: String?) -> some View {
        ScrollView {
            VStack(spacing: 20) {
                if glance.showsDetails, let recap = InsightsGlanceCard.recap(of: expenses, budget: budget) {
                    GlanceDetails(recap: recap, state: glance, themeColor: themeColor)
                        .padding(20)
                        .background(cardBackground, in: RoundedRectangle(cornerRadius: 20))
                        .shadow(color: .black.opacity(0.06), radius: 12, x: 0, y: 6)
                        .padding(.horizontal)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                if tab == .activity {
                    DayDetailView(date: selectedDate,
                                  expenses: selectedDate.map { day in expenses.filter { Calendar.current.isDate($0.date, inSameDayAs: day) } } ?? [],
                                  themeColor: themeColor,
                                  cardBackground: cardBackground)
                } else if shown.isEmpty {
                    ContentUnavailableView(L10n.noDataFor + trends.timeRange.displayName, systemImage: "chart.xyaxis.line")
                        .padding(.top, 40)
                } else {
                    let picked = Binding(get: { category }, set: { trends.categoryName = $0 })
                    InteractivePieChart(
                        expenses: shown,
                        categoryBudgets: categoryBudgets,
                        isBudgetEnabled: isBudgetEnabled,
                        selectedRange: trends.timeRange,
                        selectedCategoryName: picked,
                        themeColor: themeColor,
                        cardBackground: cardBackground
                    )
                    RankingList(
                        expenses: shown,
                        categoryBudgets: categoryBudgets,
                        isBudgetEnabled: isBudgetEnabled,
                        selectedRange: trends.timeRange,
                        selectedCategoryName: picked,
                        cardBackground: cardBackground,
                        listsWholePeriod: true
                    )
                }
            }
            .padding(.top, Self.top)
            .padding(.bottom, 16)
        }
    }
}
