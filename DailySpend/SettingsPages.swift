import SwiftUI

/// What opens from Settings.
enum SettingsLink: Hashable {
    case about, privacyPolicy
}

/// Settings with its navigation around it, or on both pages of iPhone Duo.
struct SettingsTab: View {
    let themeColor: Color
    @State private var path: [SettingsLink] = []

    var body: some View {
        if DuoFeatures.twoPages {
            SettingsView(themeColor: themeColor, path: $path)
        } else {
            // Not inside Settings: whatever changes there would then change the
            // tab as well, and iOS 26 leaves the tab bar's icons gray when that
            // happens while a form closes.
            NavigationStack(path: $path) {
                ZStack {
                    Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                    SettingsView(themeColor: themeColor, path: $path)
                }
                .settingsDestinations(themeColor: themeColor)
            }
        }
    }
}

extension View {
    func settingsDestinations(themeColor: Color) -> some View {
        navigationDestination(for: SettingsLink.self) { link in
            switch link {
            case .about: AboutView(themeColor: themeColor)
            case .privacyPolicy: InAppPrivacyPolicyView()
            }
        }
    }
}

/// Settings, one list or two. On an open iPhone Duo the first part has the
/// first page. The rest, and what opens from it, has the second.
struct SettingsPages<First: View, Second: View>: View {
    @Binding var path: [SettingsLink]
    let themeColor: Color
    let onAppear: () -> Void
    let onDisappear: () -> Void
    @ViewBuilder let first: First
    @ViewBuilder let second: Second
    @Environment(\.devicePosture) private var posture

    private var isSplit: Bool { posture == .openFlat }

    var body: some View {
        // The stack lasts, so what is open stays open when the phone folds. A
        // new one would start by closing it.
        FoldAwarePanes(lasting: .second) { firstPage } secondary: { stack.opensAsPage() }
            // Standing on a table, it is one list.
            .environment(\.devicePosture, isSplit ? .openFlat : .compact)
            .background(Color(uiColor: .systemGroupedBackground))
            // The bar at the top is empty: its buttons are in the column at the side.
            .ignoresSafeArea(.container, edges: isSplit ? .top : [])
    }

    private var firstPage: some View {
        Form {
            Section {
                Text(L10n.settings)
                    .font(.largeTitle.bold())
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 0))
                    .listRowBackground(Color.clear)
            }
            .listSectionSpacing(8)
            first
        }
        .contentMargins(.horizontal, 16, for: .scrollContent)
        // A row leaves some room above its text.
        .contentMargins(.top, InsightsPages.top - 6, for: .scrollContent)
        .contentMargins(.bottom, InsightsPages.bottom, for: .scrollContent)
        // The iCloud status is here, whatever is open beside it.
        .onAppear(perform: onAppear)
    }

    private var stack: some View {
        NavigationStack(path: $path) {
            ZStack {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()
                Form {
                    if !isSplit { first }
                    second
                }
                .contentMargins(.top, isSplit ? InsightsPages.top : nil, for: .scrollContent)
                // The list stays where it is when the keyboard brings its
                // button, and with it the bar.
                .ignoresSafeArea(.container, edges: isSplit ? .top : [])
                // Two pages have the title on their own first line.
                .navigationTitle(isSplit ? "" : L10n.settings)
                .toolbarBackground(Color(uiColor: .systemGroupedBackground), for: .navigationBar)
                .keyboardDismissInNavigationBar()
                .onAppear(perform: onAppear)
                .onDisappear(perform: onDisappear)
            }
            .settingsDestinations(themeColor: themeColor)
        }
    }
}
