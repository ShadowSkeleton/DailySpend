import SwiftUI

/// Switches for the iPhone Duo screens, on since 2.1. A Debug build turns them
/// off with a launch argument, to compare. If something goes wrong on a real
/// iPhone Duo, either can be switched off here without touching anything else.
enum DuoFeatures {
    /// Two pages while the phone is open.
    static let twoPages = isOn(unless: "-duo-off")
    /// The animation while it opens. It needs the two pages.
    static let openingAnimation = twoPages && isOn(unless: "-duo-still")

    /// iPhone Duo came with iOS 27. Everything older keeps the screens exactly
    /// as they were.
    private static func isOn(unless argument: String) -> Bool {
        guard #available(iOS 27.0, *) else { return false }
        #if DEBUG
        return !ProcessInfo.processInfo.arguments.contains(argument)
        #else
        return true
        #endif
    }
}

// MARK: - Where the phone folds

/// The strip along the fold of an iPhone Duo, in the coordinates of the view
/// that asked for it.
nonisolated struct DeviceFold: Equatable {
    /// 40 points wide on iPhone Duo. Nothing to read or tap belongs here.
    var frame: CGRect
    /// Partly open, like a book or a small laptop. False when it lies flat.
    var isBent: Bool

    /// Whether the fold runs from left to right, with one half above the other.
    var runsAcross: Bool { frame.width > frame.height }
    var middle: CGFloat { runsAcross ? frame.midY : frame.midX }

    func moved(by offset: CGPoint) -> DeviceFold {
        DeviceFold(frame: frame.offsetBy(dx: offset.x, dy: offset.y), isBent: isBent)
    }
}

extension GeometryProxy {
    /// Nil on every other device, while an iPhone Duo is closed, and in the
    /// first tenth of a second after the app starts.
    nonisolated var deviceFold: DeviceFold? {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *), let region = reservedRegions(kind: .division, options: .includeInactive).first {
            return DeviceFold(frame: region.frame, isBent: region.isActive)
        }
        #endif
        return nil
    }
}

/// How the phone is held, as far as the layout is concerned.
nonisolated enum DevicePosture: Equatable {
    /// Any other iPhone or iPad, a closed iPhone Duo, and whatever isn't
    /// covered below: the layout everyone knows.
    case compact
    /// An iPhone Duo standing on a table like a small laptop: one half above
    /// the other.
    case tabletop
    /// Open like a book, flat or not: two pages side by side.
    case openFlat

    /// Smaller than this, half of the window is no page: an iPhone is at least
    /// 320 points wide. That also covers an app that shares the open screen.
    static let smallestPage: CGFloat = 320

    /// Standing on a table, the keyboard takes the whole lower half, and both
    /// pages share the upper one. A page lower than this has no room for more
    /// than what is being typed.
    static let typingPage: CGFloat = 260

    /// `size` and `fold` belong to the same view.
    init(fold: DeviceFold?, size: CGSize) {
        guard let fold else { self = .compact; return }
        let length = fold.runsAcross ? size.height : size.width
        guard min(fold.middle, length - fold.middle) >= Self.smallestPage else { self = .compact; return }
        // Open and upright without being bent is one tall page.
        self = !fold.runsAcross ? .openFlat : fold.isBent ? .tabletop : .compact
    }
}

/// The outer screen of a closed iPhone Duo. It keeps the time and the buttons
/// in a column on the right.
nonisolated struct OuterScreen: Equatable {
    var column: CGFloat
    var middle: CGFloat

    /// Nil on every other device and in every other pose: those have the same
    /// room on both sides while they are upright.
    init?(leading: CGFloat, trailing: CGFloat, window: CGSize, posture: DevicePosture) {
        guard posture == .compact, window.width < window.height, trailing - leading >= 40 else { return nil }
        column = trailing - leading
        middle = window.width / 2
    }
}

extension EnvironmentValues {
    @Entry var devicePosture: DevicePosture = .compact
    /// It changes together with the posture.
    @Entry var outerScreen: OuterScreen?
    /// Where the phone folds, in global coordinates. It changes together with
    /// the posture, so two pages never meet anywhere else first.
    @Entry var deviceFold: DeviceFold?
    /// An iPhone Duo, however it is held. False until iOS has said so, a moment
    /// after the app starts.
    @Entry var isDuo = false
}

extension View {
    /// Tells everything inside how the phone is held. Without the switch
    /// nothing is read, and every device keeps today's layout. The switch can't
    /// change while the app runs, so neither branch ever replaces the other.
    /// `opening` says whether the app is in front, and whether it is locked. It
    /// is for the one view around everything, which opens with the phone.
    @ViewBuilder
    func readsDevicePosture(onDuo: @escaping () -> Void = {}, opening: (() -> (isActive: Bool, isLocked: Bool))? = nil) -> some View {
        if DuoFeatures.twoPages {
            modifier(DevicePostureReader(onDuo: onDuo, opening: opening))
        } else {
            self
        }
    }
}

private struct DevicePostureReader: ViewModifier {
    private nonisolated struct Reading: Equatable {
        var posture = DevicePosture.compact
        var outerScreen: OuterScreen?
        var fold: DeviceFold?
    }

    let onDuo: () -> Void
    let opening: (() -> (isActive: Bool, isLocked: Bool))?
    @State private var isDuo = false
    @State private var reading = Reading()
    @State private var motion = DuoFeatures.openingAnimation ? DuoOpeningMotion() : nil
    @Environment(\.accessibilityReduceMotion) private var isStill

    func body(content: Content) -> some View {
        content
            .modifier(HingeReader(motion: opening == nil ? nil : motion))
            .environment(opening == nil ? nil : motion)
            .environment(\.devicePosture, reading.posture)
            .environment(\.outerScreen, reading.outerScreen)
            .environment(\.deviceFold, reading.fold)
            .environment(\.isDuo, isDuo)
            .onGeometryChange(for: Reading.self) { proxy in
                // The whole window: the keyboard takes away from the size, and
                // the page someone is typing on must not go because of it.
                let insets = proxy.safeAreaInsets, fold = proxy.deviceFold
                let window = CGSize(width: proxy.size.width + insets.leading + insets.trailing, height: proxy.size.height + insets.top + insets.bottom)
                let posture = DevicePosture(fold: fold?.moved(by: CGPoint(x: insets.leading, y: insets.top)), size: window)
                return Reading(posture: posture,
                               outerScreen: OuterScreen(leading: insets.leading, trailing: insets.trailing, window: window, posture: posture),
                               fold: fold?.moved(by: proxy.frame(in: .global).origin))
            } action: { new in
                if let opening {
                    let app = opening()
                    motion?.postureChanged(from: reading.posture, to: new.posture, isActive: app.isActive, isLocked: app.isLocked, isStill: isStill)
                }
                reading = new
                if !isDuo, new.fold != nil || new.outerScreen != nil {
                    isDuo = true
                    onDuo()
                }
            }
    }
}

// MARK: - Two pages

/// Two pages that meet at the fold. In the compact layout only one is there,
/// the first unless `lasting` says otherwise. It stays the same view through
/// every change, so folding the phone never loses what was typed or chosen on
/// it. What the other page holds must be kept by whoever shows it.
struct FoldAwarePanes<Primary: View, Secondary: View>: View {
    enum Page { case first, second }

    @Environment(\.devicePosture) private var posture
    @Environment(\.deviceFold) private var fold
    private let lasting: Page
    private let primary: Primary
    private let secondary: Secondary

    init(lasting: Page = .first, @ViewBuilder primary: () -> Primary, @ViewBuilder secondary: () -> Secondary) {
        self.lasting = lasting
        self.primary = primary()
        self.secondary = secondary()
    }

    var body: some View {
        GeometryReader { proxy in
            let origin = proxy.frame(in: .global).origin
            FoldLayout(posture: posture, fold: fold?.moved(by: CGPoint(x: -origin.x, y: -origin.y))) {
                // VoiceOver reads one page to its end before the other.
                if posture != .compact || lasting == .first {
                    primary.accessibilityElement(children: .contain)
                }
                if posture != .compact || lasting == .second {
                    secondary.accessibilityElement(children: .contain)
                }
            }
        }
    }
}

/// Gives each page its side of the fold. The two meet in its middle, and the
/// pages' own margins keep their content off it.
nonisolated struct FoldLayout: Layout {
    /// With less than this on one side of the fold, the keyboard has taken the
    /// rest. The pages then share what is left.
    static let smallestPart: CGFloat = 160

    var posture: DevicePosture
    var fold: DeviceFold?

    static func pages(in size: CGSize, posture: DevicePosture, fold: DeviceFold?) -> [CGRect] {
        guard posture != .compact else { return [CGRect(origin: .zero, size: size)] }
        let isStacked = posture == .tabletop
        let length = isStacked ? size.height : size.width
        // While the phone turns, the fold can still be the one from before.
        let middle = fold.flatMap { $0.runsAcross == isStacked && min($0.middle, length - $0.middle) >= smallestPart ? $0.middle : nil } ?? length / 2
        let (first, second) = CGRect(origin: .zero, size: size).divided(atDistance: middle, from: isStacked ? .minYEdge : .minXEdge)
        return [first, second]
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, page) in zip(subviews, Self.pages(in: bounds.size, posture: posture, fold: fold)) {
            subview.place(at: CGPoint(x: bounds.minX + page.minX, y: bounds.minY + page.minY), proposal: ProposedViewSize(page.size))
        }
    }
}

// MARK: - Alone on the screen

/// The middle for what is alone on the screen, such as App Lock. Beside the
/// column of buttons on iPhone Duo, iOS centers in the room that is left. While
/// the phone is partly open, one page holds it, so nothing is on the fold.
struct CenteredOnScreen: ViewModifier {
    @Environment(\.devicePosture) private var posture
    @Environment(\.deviceFold) private var fold
    @State private var column: CGFloat = 0

    func body(content: Content) -> some View {
        if !DuoFeatures.twoPages {
            content
        } else if posture != .compact, fold?.isBent == true {
            // iOS asks for the passcode on the first page, too.
            FoldAwarePanes {
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
            } secondary: {
                Color.clear
            }
        } else {
            content
                .padding(.leading, max(column, 0))
                .padding(.trailing, max(-column, 0))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing - $0.safeAreaInsets.leading } action: { column = $0 }
        }
    }
}
