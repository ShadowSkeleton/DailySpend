import SwiftUI
import SwiftData
import UserNotifications
import LocalAuthentication

// MARK: - Main Content View (Entry Point)
struct ContentView: View {
    @Query(sort: \Expense.date, order: .reverse) private var expenses: [Expense]
    
    // AppStorage Settings
    @AppStorage("isBudgetEnabled") private var isBudgetEnabled = false
    @AppStorage("budgetAmount") private var budgetAmount = 0.0
    @AppStorage("alertThreshold") private var alertThreshold = 100.0
    @AppStorage("dailyNotify") private var dailyNotify = false
    @AppStorage("notifyTime") private var notifyTime: Double = 0
    @AppStorage("isAppLockEnabled") private var isAppLockEnabled = false
    
    // Tab 选中状态管理
    @State private var selectedTab = 0
    @State private var pendingQuickAdd = false
    @State private var pendingScan = false
    /// Requests from Siri, Shortcuts, and Control Center.
    @State private var router = AppRouter.shared
    @State private var syncTask: Task<Void, Never>? = nil
    @State private var isLocked = true
    @State private var isAuthenticating = false
    @State private var unlockErrorMessage: String?
    @State private var canDisableAppLock = false
    @State private var lockPrompt = AppLockPrompt()
    /// Known a moment after the app starts, and then for good.
    @State private var isDuo = false
    /// The one-time 2.0 tour, while it is showing.
    @State private var tourKind: WhatsNew.Kind?
    /// Set when Siri, a widget, or a control opened the app for a task; the
    /// tour waits until DailySpend is next opened on its own.
    @State private var deferTour = false
    @State private var tourShownThisLaunch = false
    @Environment(\.scenePhase) private var scenePhase
    
    let themeColor = Color(red: 0.0, green: 0.78, blue: 0.70)
    let backgroundColor = Color(uiColor: .systemGroupedBackground)
    
    var body: some View {
        tabs
        .fullScreenCover(isPresented: Binding(
            get: { tourKind != nil },
            set: { if !$0 { tourKind = nil } }
        )) {
            if let tourKind {
                WhatsNewTour(kind: tourKind, themeColor: themeColor, onFinish: finishTour)
            }
        }
        .task {
            // A Siri or widget launch delivers its request right after the
            // first frame; give it a moment so the tour doesn't cover it.
            try? await Task.sleep(for: .milliseconds(600))
            presentTourIfNeeded()
        }
        .onChange(of: isLocked) { _, _ in presentTourIfNeeded() }
        .onChange(of: isDuo) { _, _ in presentTourIfNeeded() }
        .readsDevicePosture(onDuo: { isDuo = true }) { (isActive: scenePhase == .active && tourKind == nil, isLocked: isAppLockEnabled && isLocked) }
    }

    private var tabs: some View {
        // 绑定 selection
        TabView(selection: $selectedTab) {
            // 1. 首页
            HomeView(themeColor: themeColor, onOpenSplitBill: {
                withAnimation(.snappy) { selectedTab = 1 }
            }, pendingQuickAdd: $pendingQuickAdd, pendingScan: $pendingScan,
               canOpenQuickAdd: selectedTab == 0 && scenePhase == .active && (!isAppLockEnabled || !isLocked) && tourKind == nil)
                .tabItem { Label(L10n.home, systemImage: "house.fill") }
                .tag(0)
            
            // SplitBillView owns its navigation stack. Keeping one stack avoids
            // nested-navigation behaviour when opening sheets or sharing.
            SplitBillView(themeColor: themeColor, goHome: {
                withAnimation(.snappy) { selectedTab = 0 }
            })
            .tabItem {
                Label(L10n.isZh ? "分账" : "Split Bill", systemImage: "person.2.fill")
            }
            .tag(1)
            
            // 3. 统计
            NavigationStack {
                ZStack {
                    backgroundColor.ignoresSafeArea()
                    InsightsView(themeColor: themeColor)
                }
            }
            .tabItem { Label(L10n.insights, systemImage: "chart.pie.fill") }
            .tag(2)
            
            // 4. 设置
            SettingsTab(themeColor: themeColor)
            .tabItem { Label(L10n.settings, systemImage: "gearshape.fill") }
            .tag(3)
        }
        .tint(themeColor)
        // A visual shield alone is not enough: keep VoiceOver from reaching
        // financial values behind App Lock as well.
        .accessibilityHidden(isAppLockEnabled && isLocked)
        .environment(\.isAppLocked, isAppLockEnabled && isLocked)
        // Never leave transaction content visible in the app switcher. If a
        // person chooses App Lock, require their device authentication again
        // whenever DailySpend becomes active.
        .background {
            SceneProtectionWindow(isPresented: scenePhase != .active || (isAppLockEnabled && isLocked)) {
                Group {
                    if scenePhase != .active {
                        PrivacyShieldView()
                    } else {
                        AppLockView(
                            themeColor: themeColor,
                            isAuthenticating: isAuthenticating,
                            errorMessage: unlockErrorMessage,
                            canDisableAppLock: canDisableAppLock,
                            unlock: unlockIfNeeded,
                            disableAppLock: disableAppLock
                        )
                    }
                }
                // A window of its own has to find out for itself.
                .readsDevicePosture()
            }
        }
        .onAppear {
            performDebouncedSync()
            updateNotifications()
            unlockIfNeeded()
        }
        .onChange(of: expenseWidgetValues) { _, _ in
            performDebouncedSync()
            updateNotifications()
        }
        .onChange(of: budgetAmount) { _, _ in
            performDebouncedSync()
            updateNotifications()
        }
        .onChange(of: isBudgetEnabled) { _, _ in
            performDebouncedSync()
            updateNotifications()
        }
        .onChange(of: alertThreshold) { _, _ in updateNotifications() }
        .onChange(of: notifyTime) { _, _ in updateNotifications() }
        .onChange(of: dailyNotify) { _, _ in updateNotifications() }
        .onChange(of: isAppLockEnabled) { _, isEnabled in
            syncWidgetNow()
            isLocked = isEnabled
            unlockErrorMessage = nil
            canDisableAppLock = false
            lockPrompt = AppLockPrompt()
            if isEnabled { unlockIfNeeded() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                syncWidgetNow()
                if lockPrompt.asksByItself { unlockIfNeeded() }
                presentTourIfNeeded()
            } else {
                syncWidgetNow()
                if isAppLockEnabled { isLocked = true }
                if phase == .background {
                    deferTour = false
                    lockPrompt.appLeft()
                }
            }
        }
        .onOpenURL { url in
            guard url.scheme == DailySpendLink.scheme else { return }
            if url.host == "home" || url.host == "add" || url.host == "scan" {
                // Opening Home from the widget is an ordinary launch.
                if url.host != "home" { setTourAside() }
                withAnimation(.snappy) { selectedTab = 0 }
                if url.host == "add" { pendingQuickAdd = true }
                if url.host == "scan" { pendingScan = true }
            }
        }
        .onChange(of: router.pendingAction) { _, _ in takeRouterAction() }
        .task { takeRouterAction() }
    }
    
    var currentMonthTotal: Double {
        let calendar = Calendar.current
        let now = Date()
        return expenses
            .filter { calendar.isDate($0.date, equalTo: now, toGranularity: .month) }
            .reduce(0) { $0 + $1.normalizedAmount }
    }
    
    private func performDebouncedSync() {
        syncTask?.cancel()
        syncTask = Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return }
            syncWidgetNow()
        }
    }

    // Observe field values, not just SwiftData object identities: editing an
    // existing expense must refresh the widget as reliably as inserting one.
    private var expenseWidgetValues: [ExpenseWidgetValue] {
        expenses.map { ExpenseWidgetValue(id: $0.id, date: $0.date, cents: $0.money.minorUnits) }
    }

    /// Opens what Siri or a shortcut asked for. Home waits for App Lock.
    private func takeRouterAction() {
        guard let action = router.pendingAction else { return }
        router.pendingAction = nil
        setTourAside()
        withAnimation(.snappy) { selectedTab = 0 }
        switch action {
        case .addExpense: pendingQuickAdd = true
        case .scanReceipt: pendingScan = true
        }
    }

    private func presentTourIfNeeded() {
        guard tourKind == nil, !tourShownThisLaunch, !deferTour,
              scenePhase == .active, !(isAppLockEnabled && isLocked),
              router.pendingAction == nil, !pendingQuickAdd, !pendingScan,
              let kind = WhatsNew.tour(isDuo: isDuo, expenseCount: expenses.count) else { return }
        tourShownThisLaunch = true
        tourKind = kind
    }

    private func finishTour() {
        WhatsNew.markSeen(isDuo: isDuo)
        tourKind = nil
    }

    /// Siri, a widget, or a control asked for something: that comes first,
    /// and an unfinished tour shows again next time.
    private func setTourAside() {
        deferTour = true
        if tourKind != nil {
            tourKind = nil
            tourShownThisLaunch = false
        }
    }

    private func syncWidgetNow() {
        syncTask?.cancel()
        WidgetDataService.saveToWidget(expenses: expenses, budget: budgetAmount,
                                      isBudgetEnabled: isBudgetEnabled, hidesAmounts: isAppLockEnabled)
    }
    
    private func updateNotifications() {
        // As everywhere else, a budget of 0 is no budget: "over budget" would be
        // all of the month's spending.
        if isBudgetEnabled && budgetAmount > 0 && notifyTime != 0 {
            let remaining = budgetAmount - currentMonthTotal
            let notifyDate = Date(timeIntervalSince1970: notifyTime)
            NotificationManager.shared.scheduleDailyNotification(
                remaining: remaining,
                alertThreshold: alertThreshold,
                time: notifyDate,
                isEnabled: dailyNotify
            )
        } else {
            NotificationManager.shared.cancelDailyNotification()
        }
    }

    private func unlockIfNeeded() {
        guard isAppLockEnabled, isLocked, !isAuthenticating else { return }

        isAuthenticating = true
        unlockErrorMessage = nil
        let context = LAContext()
        var availabilityError: NSError?

        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &availabilityError) else {
            isAuthenticating = false
            canDisableAppLock = true
            unlockErrorMessage = L10n.isZh
                ? "此设备未配置可用的设备认证。"
                : "Device authentication is not available on this device."
            return
        }

        context.evaluatePolicy(
            .deviceOwnerAuthentication,
            localizedReason: L10n.isZh
                ? "解锁 DailySpend 中的财务记录"
                : "Unlock your DailySpend financial records"
        ) { success, error in
            DispatchQueue.main.async {
                isAuthenticating = false
                lockPrompt.ended(success: success, isInterrupted: [.systemCancel, .appCancel].contains((error as? LAError)?.code))
                if success {
                    isLocked = false
                    canDisableAppLock = false
                } else {
                    unlockErrorMessage = error?.localizedDescription ?? (L10n.isZh
                        ? "无法验证身份，请重试。"
                        : "Couldn’t verify your identity. Try again.")
                }
            }
        }
    }

    private func disableAppLock() {
        isAppLockEnabled = false
        isLocked = false
        unlockErrorMessage = nil
        canDisableAppLock = false
    }
}

/// App Lock asks by itself when DailySpend comes to the front. Closing iOS's
/// passcode sheet looks like coming to the front, too, so the sheet used to
/// return at once. After a "no" it waits for a tap on Unlock, or until the app
/// was really left. The app stays locked all the while.
struct AppLockPrompt: Equatable {
    private(set) var asksByItself = true

    /// Leaving the app while Face ID is asking interrupts it. That is no "no".
    mutating func ended(success: Bool, isInterrupted: Bool = false) {
        if !isInterrupted { asksByItself = success }
    }
    mutating func appLeft() { asksByItself = true }
}

private struct ExpenseWidgetValue: Equatable {
    let id: UUID
    let date: Date
    let cents: Int64
}

private struct PrivacyShieldView: View {
    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea()
            VStack(spacing: 10) {
                Image(systemName: "lock.fill")
                    .font(.title2)
                Text("DailySpend")
                    .font(.headline)
            }
            .foregroundStyle(.secondary)
            .modifier(CenteredOnScreen())
        }
        .accessibilityHidden(true)
    }
}

private struct AppLockView: View {
    let themeColor: Color
    let isAuthenticating: Bool
    let errorMessage: String?
    let canDisableAppLock: Bool
    let unlock: () -> Void
    let disableAppLock: () -> Void

    var body: some View {
        ZStack {
            Color(uiColor: .systemGroupedBackground)
                .ignoresSafeArea()
            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: 44, weight: .semibold))
                    .foregroundStyle(themeColor)
                Text(L10n.isZh ? "DailySpend 已锁定" : "DailySpend is Locked")
                    .font(.title2.bold())
                Text(L10n.isZh
                     ? "使用设备认证查看您的财务记录。"
                     : "Use device authentication to view your financial records.")
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 32)
                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 28)
                }
                Button(action: unlock) {
                    if isAuthenticating {
                        ProgressView()
                            .tint(.white)
                    } else {
                        Label(L10n.isZh ? "解锁" : "Unlock", systemImage: "faceid")
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(themeColor)
                .disabled(isAuthenticating)
                .accessibilityHint(L10n.isZh ? "使用 Face ID、Touch ID 或设备密码解锁" : "Uses Face ID, Touch ID, or your device passcode")
                if canDisableAppLock {
                    Button(L10n.isZh ? "关闭 App Lock" : "Turn Off App Lock", role: .destructive, action: disableAppLock)
                        .font(.footnote)
                }
            }
            .modifier(CenteredOnScreen())
        }
    }
}
