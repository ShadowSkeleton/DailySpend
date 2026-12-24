import SwiftUI

/// A form on the outer screen of a closed iPhone Duo. While its amount is typed
/// there is room for nothing else, so the amount has the whole screen, down to
/// the keypad. Elsewhere this changes nothing.
struct OuterForm {
    var screen: OuterScreen?
    var isTypingAmount = false

    var isOn: Bool { screen != nil }
    var isAmountAlone: Bool { isOn && isTypingAmount }
}

/// The amount in the middle of the outer screen while it is typed, clear of the
/// column of buttons, and on its card otherwise.
struct OuterAmount: ViewModifier {
    let form: OuterForm
    /// What the form shows of itself at once.
    let room: CGFloat?
    let themeColor: Color

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity)
            .padding(.vertical, form.isAmountAlone ? 0 : form.isOn ? 16 : 24)
            .padding(.leading, form.isAmountAlone ? form.screen?.column ?? 0 : 0)
            .frame(minHeight: form.isAmountAlone ? room : nil)
            .background { RoundedRectangle(cornerRadius: 20).fill(themeColor.opacity(form.isAmountAlone ? 0 : 0.1)) }
            .padding(.horizontal, form.isAmountAlone ? 0 : nil)
    }
}

/// What is behind a form: one surface from the top of the outer screen to the
/// keypad while the amount is typed, and the usual gray otherwise.
struct FormSurface: View {
    let form: OuterForm
    let themeColor: Color
    @Environment(\.isDuo) private var isDuo

    var body: some View {
        Color(uiColor: .systemGroupedBackground)
            .overlay(themeColor.opacity(form.isAmountAlone ? 0.1 : 0))
            // Other iPhones keep what they had behind the keyboard.
            .ignoresSafeArea(isDuo ? .all : .container)
    }
}

/// Save at the end of a form. On the outer screen it is as wide as the screen,
/// below the column of buttons, without a band behind it.
struct FormSaveBar: ViewModifier {
    let form: OuterForm
    let background: Color

    func body(content: Content) -> some View {
        content
            .background(background.opacity(form.isOn ? 0 : 1))
            .ignoresSafeArea(.container, edges: form.isOn ? .trailing : [])
            .overlay(alignment: .top) {
                if form.isOn && !form.isAmountAlone {
                    // The form fades out above it instead of being cut off.
                    LinearGradient(colors: [Color(uiColor: .systemGroupedBackground).opacity(0), Color(uiColor: .systemGroupedBackground)], startPoint: .top, endPoint: .bottom)
                        .frame(height: 20)
                        .offset(y: -20)
                        .allowsHitTesting(false)
                }
            }
    }
}

/// Keeps the amount in sight on the outer screen while it is typed. Dragging
/// the form puts the keypad away and brings the rest back: from the top when
/// nothing was typed, or else with the categories under the amount.
struct OuterFormScrolling: ViewModifier {
    static let top = "form-top"

    let form: OuterForm
    let hasAmount: Bool
    @Binding var room: CGFloat?
    let proxy: ScrollViewProxy

    func body(content: Content) -> some View {
        content
            .scrollDismissesKeyboard(form.isAmountAlone ? .immediately : .interactively)
            .modifier(DraggingEndsTyping(isOn: form.isAmountAlone))
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { room = $0 }
            .onChange(of: form.isAmountAlone, initial: true) { _, isAlone in
                if isAlone {
                    proxy.scrollTo("amount-section", anchor: .top)
                } else if form.isOn && !hasAmount {
                    proxy.scrollTo(Self.top, anchor: .top)
                }
            }
            .animation(.snappy, value: form.isAmountAlone)
            .modifier(HiddenScrollEdge(isHidden: form.isAmountAlone))
    }
}

/// The same with a keyboard connected to the phone. iOS then has no keypad to
/// put away, so typing goes on, and the amount would stay where it was dragged.
private struct DraggingEndsTyping: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if #available(iOS 18.0, *) {
            content.onScrollPhaseChange { _, phase in
                if isOn && phase == .interacting { UIApplication.dismissKeyboard() }
            }
        } else {
            content
        }
    }
}

/// The bar of buttons is part of the surface while the amount is alone.
private struct HiddenScrollEdge: ViewModifier {
    let isHidden: Bool

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(isHidden, for: .top)
        } else {
            content
        }
    }
}

/// The title of a form in the middle of the outer screen, where iOS puts it
/// beside Cancel.
struct OuterFormTitle: ToolbarContent {
    let form: OuterForm
    let title: String

    var body: some ToolbarContent {
        if let screen = form.screen {
            ToolbarItem(placement: .principal) {
                CenteredTitle(title: title, middle: screen.middle)
            }
        }
    }

    private struct CenteredTitle: View {
        let title: String
        let middle: CGFloat
        /// Where the bar puts it: in the middle of what the column leaves.
        @State private var given: CGFloat?

        var body: some View {
            Text(title)
                .font(.headline)
                .offset(x: given.map { middle - $0 } ?? 0)
                // Around the offset, or it would measure its own correction.
                .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).midX } action: { given = $0 }
                .accessibilityHidden(true)
        }
    }
}

/// Folding the phone puts the keyboard away. iOS reports the two in either
/// order, a moment apart.
nonisolated struct FoldedWhileTyping: Equatable {
    var folded: Date?
    var stopped: Date?

    /// When both have happened, unless they have nothing to do with each other.
    var moment: Date? {
        guard let folded, let stopped, abs(folded.timeIntervalSince(stopped)) < 2 else { return nil }
        return max(folded, stopped)
    }
}

/// Goes on typing when the phone folds. iOS puts the keyboard away while a form
/// changes between the whole outer screen and a page of the open phone.
struct TypingThroughFolding<Field: Equatable>: ViewModifier {
    /// The field in use, if any.
    let field: Field?
    let resume: (Field) -> Void

    @Environment(\.outerScreen) private var outerScreen
    @Environment(\.isAppLocked) private var isAppLocked
    @State private var last: Field?
    @State private var typing = FoldedWhileTyping()

    func body(content: Content) -> some View {
        content
            .onChange(of: field) { old, new in
                last = new ?? old
                typing.stopped = new == nil ? Date() : nil
            }
            .onChange(of: outerScreen == nil) { _, _ in typing.folded = Date() }
            .task(id: isAppLocked ? nil : typing.moment) {
                guard !isAppLocked, typing.moment != nil, let last else { return }
                // The keyboard is asked for once everything rests. Buttons that
                // still move could stop the app, as in New Expense.
                try? await Task.sleep(for: .milliseconds(1_000))
                guard !Task.isCancelled, field == nil else { return }
                typing = FoldedWhileTyping()
                resume(last)
            }
    }
}

/// Save while there is nothing to save. In a form on a page of the open phone,
/// iOS draws its shape in white on white; this is the gray it has elsewhere.
struct RestingSaveShape: ViewModifier {
    let isResting: Bool
    @Environment(\.devicePosture) private var posture

    func body(content: Content) -> some View {
        content.background {
            Capsule().fill(Color(uiColor: .secondarySystemFill)).opacity(isResting && posture == .openFlat ? 1 : 0)
        }
    }
}
