import SwiftUI

/// Insights on an open iPhone Duo. The same cards as everywhere else, on two
/// pages that answer each other: what is picked on one changes the other.
struct InsightsPages: View {
    let expenses: [Expense]
    let categoryBudgets: [CategoryBudget]
    let budget: Money?
    let isBudgetEnabled: Bool
    let budgetAmount: Double
    @Binding var choice: InsightsChoice
    @Binding var glance: GlanceState
    @Binding var currentMonth: Date
    @Binding var selectedDate: Date?
    @Binding var showsCalendarMonthPicker: Bool
    let themeColor: Color
    let cardBackground: Color

    /// Without a navigation bar the pages begin at the very top of the screen.
    static let top: CGFloat = 28
    /// A card that fills its page ends this far above the edge of the screen,
    /// clear of the line at the bottom.
    static let bottom: CGFloat = 20

    var body: some View {
        let now = Date()
        let shown = expenses.filter { choice.trends.timeRange.contains($0.date, now: now) }
        let categories = Set(shown.map(\.category))
        FoldAwarePanes {
            InsightsMonthPage(expenses: expenses, shown: shown, budget: budget, isBudgetEnabled: isBudgetEnabled, budgetAmount: budgetAmount,
                              choice: $choice, category: choice.trends[in: categories], glance: $glance,
                              currentMonth: $currentMonth, selectedDate: $selectedDate, showsCalendarMonthPicker: $showsCalendarMonthPicker,
                              themeColor: themeColor, cardBackground: cardBackground)
        } secondary: {
            InsightsSpendingPage(expenses: expenses, shown: shown, categoryBudgets: categoryBudgets, budget: budget, isBudgetEnabled: isBudgetEnabled,
                                 tab: choice.tab, timeRange: choice.trends.timeRange, category: $choice.trends[in: categories],
                                 glance: glance, selectedDate: selectedDate,
                                 themeColor: themeColor, cardBackground: cardBackground)
                .opensAsPage()
        }
    }
}

// MARK: - The month, and where it went over time

private struct InsightsMonthPage: View {
    let expenses: [Expense]
    /// Those of the picked period.
    let shown: [Expense]
    let budget: Money?
    let isBudgetEnabled: Bool
    let budgetAmount: Double
    @Binding var choice: InsightsChoice
    let category: String?
    @Binding var glance: GlanceState
    @Binding var currentMonth: Date
    @Binding var selectedDate: Date?
    @Binding var showsCalendarMonthPicker: Bool
    let themeColor: Color
    let cardBackground: Color

    var body: some View {
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 14) {
                    InsightsPageTitle(tab: $choice.tab, themeColor: themeColor)
                    InsightsGlanceCard(expenses: expenses, budget: budget, themeColor: themeColor, state: $glance, isSplit: true)
                    if choice.tab == .trends {
                        PeriodPicker(choice: $choice.trends, themeColor: themeColor, isOneLine: true)
                        if !shown.isEmpty {
                            SpendingTrendChart(
                                expenses: shown,
                                timeRange: choice.trends.timeRange,
                                summary: PeriodRecap.make(records: expenses.filter { category == nil || $0.category == category }.map(\.spendingRecord),
                                                          period: choice.trends.timeRange.summaryPeriod(), budget: nil),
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
                            isCompact: Calendar.current.weekRows(in: currentMonth) > 5
                        )
                    }
                }
                .padding(.top, InsightsPages.top)
                .padding(.bottom, InsightsPages.bottom)
                // The chart takes what the page has left. Larger text scrolls.
                .frame(minHeight: page.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .ignoresSafeArea(.container, edges: .bottom)
    }
}

private struct InsightsPageTitle: View {
    @Binding var tab: InsightTab
    let themeColor: Color

    var body: some View {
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
}

// MARK: - What it was spent on

private struct InsightsSpendingPage: View {
    let expenses: [Expense]
    /// Those of the picked period.
    let shown: [Expense]
    let categoryBudgets: [CategoryBudget]
    let budget: Money?
    let isBudgetEnabled: Bool
    let tab: InsightTab
    let timeRange: InsightTimeRange
    @Binding var category: String?
    let glance: GlanceState
    let selectedDate: Date?
    let themeColor: Color
    let cardBackground: Color

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if glance.showsDetails, let recap = InsightsGlanceCard.recap(of: expenses, budget: budget) {
                    GlanceDetails(recap: recap, savedWording: glance.wording, isWriting: glance.isWriting, themeColor: themeColor)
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
                    ContentUnavailableView(L10n.noDataFor + timeRange.displayName, systemImage: "chart.xyaxis.line")
                        .padding(.top, 40)
                } else {
                    InteractivePieChart(
                        expenses: shown,
                        categoryBudgets: categoryBudgets,
                        isBudgetEnabled: isBudgetEnabled,
                        selectedRange: timeRange,
                        selectedCategoryName: $category,
                        themeColor: themeColor,
                        cardBackground: cardBackground
                    )
                    RankingList(
                        expenses: shown,
                        categoryBudgets: categoryBudgets,
                        isBudgetEnabled: isBudgetEnabled,
                        selectedRange: timeRange,
                        selectedCategoryName: $category,
                        cardBackground: cardBackground,
                        listsWholePeriod: true
                    )
                }
            }
            .padding(.top, InsightsPages.top)
            .padding(.bottom, 16)
        }
    }
}

extension Calendar {
    /// How many rows a month needs in a calendar whose weeks begin on Sunday.
    func weekRows(in month: Date) -> Int {
        guard let first = dateInterval(of: .month, for: month)?.start, let days = range(of: .day, in: .month, for: month)?.count else { return 5 }
        return (component(.weekday, from: first) - 1 + days + 6) / 7
    }
}
