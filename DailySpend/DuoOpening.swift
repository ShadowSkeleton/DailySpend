import SwiftUI

/// How far the animation is while an iPhone Duo opens, from 0 to 1. It follows
/// the hinge, never runs backward, and always ends: when the hand rests, and at
/// the latest a little over a second after the last movement.
nonisolated struct DuoOpening: Equatable {
    /// The large screen comes on at about 115 degrees and lies flat at 180.
    static let angles = 115.0...180.0
    /// A hand that stops this long has stopped.
    static let rest: TimeInterval = 0.16
    static let limit: TimeInterval = 1.2
    /// iOS brightens the large screen from black in about a third of a second.
    /// However fast the phone opens, there is something to see after that.
    static let shortest: TimeInterval = 1.25
    /// Close enough behind the hand to feel tied to it.
    static let closest: TimeInterval = 0.45

    enum Phase: Equatable {
        /// Everything is in its place. The state at launch, on every other
        /// device, and nearly always.
        case still
        case following
        /// The hand rests: the remaining way goes by itself.
        case finishing
    }

    private(set) var phase = Phase.still
    private(set) var goal = 1.0
    private var lastMove: TimeInterval = 0
    private var began: TimeInterval = 0

    /// How long the way to `goal` takes from here.
    func duration(at time: TimeInterval) -> TimeInterval { max(Self.closest, Self.shortest - (time - began)) }

    static func goal(at angle: Double) -> Double {
        guard angle.isFinite else { return 1 }
        return min(1, max(0, (angle - angles.lowerBound) / (angles.upperBound - angles.lowerBound)))
    }

    /// The large screen has just come on.
    mutating func start(at time: TimeInterval, angle: Double) {
        phase = .following
        goal = Self.goal(at: angle)
        lastMove = time
        began = time
        if goal == 1 { phase = .finishing }
    }

    /// True if there is somewhere new to go.
    mutating func move(to angle: Double, at time: TimeInterval) -> Bool {
        guard phase == .following else { return false }
        let next = Self.goal(at: angle)
        guard next > goal else { return false }
        goal = next
        lastMove = time
        if goal == 1 { phase = .finishing }
        return true
    }

    /// Asked from time to time. True if the rest of the way begins now.
    mutating func check(at time: TimeInterval) -> Bool {
        switch phase {
        case .still:
            return false
        case .following where time - lastMove >= Self.rest:
            phase = .finishing
            goal = 1
            return true
        case .finishing where time - lastMove >= Self.limit:
            phase = .still
            return false
        default:
            return false
        }
    }

    /// Closed again, tapped, or not wanted.
    mutating func end() { self = DuoOpening() }
}

extension DuoOpening {
    /// It plays only when the phone really opens in front of someone.
    struct Conditions: Equatable {
        /// The app was in front on the outer screen a moment ago.
        var wasClosed: Bool
        var isActive: Bool
        var isLocked: Bool
        /// A form, the tour, a scan, or a question is showing.
        var isCovered: Bool

        var allowsAnimation: Bool { wasClosed && isActive && !isLocked && !isCovered }
    }

    /// The part of the way between two points, for a piece that has its own.
    static func part(_ progress: Double, from start: Double, to end: Double) -> Double {
        min(1, max(0, (progress - start) / (end - start)))
    }

    /// Quick at first, then gently into place.
    static func settle(_ part: Double) -> Double { 1 - pow(1 - part, 3) }

    /// Cards leave the fold one after another. From the seventh on they are out
    /// of sight and go with the sixth.
    static func card(_ index: Int, at progress: Double) -> Double {
        let start = 0.05 + 0.085 * Double(min(max(index, 0), 5))
        return settle(part(progress, from: start, to: start + 0.5))
    }

    /// The order of the first six. Two expenses can share an ID, after one
    /// backup was restored on two phones that sync.
    static func places(of ids: [UUID]) -> [UUID: Int] {
        Dictionary(ids.prefix(6).enumerated().map { ($0.element, $0.offset) }, uniquingKeysWith: { first, _ in first })
    }
}

// MARK: - The hinge moves it

/// Turns the hinge into motion. Pieces of the screen read `progress`. The final
/// layout is there from the first frame, so whatever happens to the animation,
/// what lies under it is right.
@MainActor
@Observable
final class DuoOpeningMotion {
    nonisolated deinit { }

    private(set) var progress = 1.0
    /// Until everything has been still for a moment.
    private(set) var isPlaying = false
    /// The month's card on the outer screen, which the one inside grows from.
    var closedCard = CGSize(width: 350, height: 195)

    /// A scan has a page of its own.
    @ObservationIgnored var isReadingReceipt = false
    /// To see whether a form, a question, or a menu lies over the app.
    @ObservationIgnored weak var host: UIView?
    @ObservationIgnored private var opening = DuoOpening()
    @ObservationIgnored private var angle = 0.0
    /// With Reduce Motion one short fade takes the place of all of it.
    @ObservationIgnored private var isStill = false
    @ObservationIgnored private var lastClosed = -TimeInterval.infinity
    /// One spring for all pieces, moved on by the screen's own clock. With an
    /// animation of their own, cards in a list drift apart.
    @ObservationIgnored private var velocity = 0.0
    @ObservationIgnored private var clock: DisplayClock?

    private var now: TimeInterval { CACurrentMediaTime() }

    func hingeMoved(to angle: Double, isClosed: Bool) {
        self.angle = angle
        if isClosed { lastClosed = now }
        _ = opening.move(to: angle, at: now)
    }

    /// Belongs to the same update as the new layout: its first frame is already
    /// the first of the animation.
    func postureChanged(from old: DevicePosture, to new: DevicePosture, isActive: Bool, isLocked: Bool, isStill: Bool) {
        guard old == .compact, new == .openFlat else {
            if new != .openFlat { finish() }
            return
        }
        let isCovered = isReadingReceipt || host?.window?.rootViewController?.presentedViewController != nil
        guard DuoOpening.Conditions(wasClosed: now - lastClosed < 0.6, isActive: isActive, isLocked: isLocked, isCovered: isCovered).allowsAnimation else { return }
        opening.start(at: now, angle: angle)
        self.isStill = isStill
        progress = 0
        velocity = 0
        isPlaying = true
        clock?.stop()
        clock = DisplayClock { [weak self] in self?.step($0) }
    }

    /// At once, and from then on everything is as if nothing had moved.
    func finish() {
        guard isPlaying else { return }
        clock?.stop()
        clock = nil
        opening.end()
        progress = 1
        isPlaying = false
    }

    private func step(_ time: TimeInterval) {
        _ = opening.check(at: now)
        guard opening.phase != .still else { return finish() }
        // A frame that came late must not make it jump.
        let time = min(time, 1 / 30)
        if isStill {
            progress = min(1, progress + time / 0.2)
        } else {
            var value = progress
            Spring(duration: opening.duration(at: now), bounce: 0.05).update(value: &value, velocity: &velocity, target: opening.goal, deltaTime: time)
            // Never backward, whatever a spring does.
            progress = max(progress, value)
        }
    }
}

/// Calls once for every frame of the screen, with the time since the last.
@MainActor
private final class DisplayClock: NSObject {
    nonisolated deinit { }
    private var link: CADisplayLink?
    private let onFrame: (TimeInterval) -> Void

    init(onFrame: @escaping (TimeInterval) -> Void) {
        self.onFrame = onFrame
        super.init()
        let link = CADisplayLink(target: self, selector: #selector(frame))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    @objc private func frame(_ link: CADisplayLink) { onFrame(link.targetTimestamp - link.timestamp) }
}

/// Listens to the hinge. Only iPhone Duo has one.
struct HingeReader: ViewModifier {
    let motion: DuoOpeningMotion?

    func body(content: Content) -> some View {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            content
                .onHingeChange(isEnabled: motion != nil) { _, context in
                    guard let hinge = context.hinge else { return }
                    motion?.hingeMoved(to: hinge.angle.degrees, isClosed: hinge.status == .closed)
                }
                .background { if let motion { HostFinder(motion: motion).accessibilityHidden(true) } }
                // A tap ends it, and still counts as a tap.
                .simultaneousGesture(DragGesture(minimumDistance: 0).onChanged { _ in motion?.finish() },
                                     including: motion?.isPlaying == true ? .all : .subviews)
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct HostFinder: UIViewRepresentable {
    let motion: DuoOpeningMotion

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        motion.host = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {}
}

// MARK: - The pieces

extension View {
    /// A card that leaves the fold in its turn.
    /// A second page that leaves the fold in one piece.
    func opensAsPage() -> some View { modifier(OpeningSlide(index: nil)).modifier(OpeningFold()) }

    /// A second page whose cards leave the fold one by one.
    func opensFromFold() -> some View { modifier(OpeningFold()) }

    /// Appears in its place between two points of the way.
    func opensGently(from start: Double, to end: Double) -> some View { modifier(OpeningFade(start: start, end: end)) }

    /// The month's card, growing from its size on the outer screen.
    func opensAsMonth(cornerRadius: CGFloat, color: Color) -> some View { modifier(OpeningMonth(cornerRadius: cornerRadius, color: color)) }
}

/// `place` never changes for a row, so neither branch replaces the other.
struct OpeningCard: ViewModifier {
    let place: Int?

    func body(content: Content) -> some View {
        if let place { content.modifier(OpeningSlide(index: place)) } else { content }
    }
}

private struct OpeningSlide: ViewModifier {
    let index: Int?
    @Environment(DuoOpeningMotion.self) private var motion: DuoOpeningMotion?
    @Environment(\.accessibilityReduceMotion) private var isStill

    func body(content: Content) -> some View {
        if DuoFeatures.openingAnimation {
            content.modifier(Slide(progress: motion?.progress ?? 1, index: index, isPlaying: motion?.isPlaying == true, isStill: isStill))
        } else {
            content
        }
    }

    private struct Slide: ViewModifier, Animatable {
        var progress: Double
        let index: Int?
        let isPlaying: Bool
        let isStill: Bool

        nonisolated var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        func body(content: Content) -> some View {
            let way = index.map { DuoOpening.card($0, at: progress) } ?? DuoOpening.settle(DuoOpening.part(progress, from: 0.02, to: 0.75))
            content
                .shadow(color: .black.opacity(isPlaying && !isStill && index != nil ? 0.12 * (1 - way) : 0), radius: isPlaying ? 11 : 0, y: isPlaying ? 8 : 0)
                .visualEffect { [isStill] content, proxy in content.offset(x: isStill ? 0 : -(proxy.size.width + 40) * (1 - way)) }
                .opacity(isStill ? progress : 1)
        }
    }
}

/// Nothing shows on the first page's side of the fold, and a soft shade lies
/// along it while things come out.
private struct OpeningFold: ViewModifier {
    @Environment(DuoOpeningMotion.self) private var motion: DuoOpeningMotion?
    @Environment(\.accessibilityReduceMotion) private var isStill

    func body(content: Content) -> some View {
        if DuoFeatures.openingAnimation {
            content
                .clipShape(Beyond(isOn: motion?.isPlaying == true))
                .overlay(alignment: .leading) {
                    if motion?.isPlaying == true, !isStill {
                        LinearGradient(colors: [.black.opacity(0.18), .clear], startPoint: .leading, endPoint: .trailing)
                            .frame(width: 22)
                            .modifier(Fade(progress: motion?.progress ?? 1, start: 0.98, end: 0.5))
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
        } else {
            content
        }
    }

    private struct Beyond: Shape {
        let isOn: Bool
        func path(in rect: CGRect) -> Path {
            let far = rect.insetBy(dx: -2000, dy: -2000)
            return Path(isOn ? CGRect(x: rect.minX, y: far.minY, width: far.maxX - rect.minX, height: far.height) : far)
        }
    }
}

private struct OpeningFade: ViewModifier {
    let start: Double
    let end: Double
    @Environment(DuoOpeningMotion.self) private var motion: DuoOpeningMotion?

    func body(content: Content) -> some View {
        if DuoFeatures.openingAnimation {
            content.modifier(Fade(progress: motion?.progress ?? 1, start: start, end: end))
        } else {
            content
        }
    }
}

/// From `start` to `end`, or away again when `end` comes first.
private struct Fade: ViewModifier, Animatable {
    var progress: Double
    let start: Double
    let end: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let isLeaving = end < start, way = DuoOpening.part(progress, from: min(start, end), to: max(start, end))
        let soft = way * way * (3 - 2 * way)
        content.opacity(isLeaving ? 1 - soft : soft)
    }
}

private struct OpeningMonth: ViewModifier {
    let cornerRadius: CGFloat
    let color: Color
    @Environment(DuoOpeningMotion.self) private var motion: DuoOpeningMotion?
    @Environment(\.accessibilityReduceMotion) private var isStill

    func body(content: Content) -> some View {
        if DuoFeatures.openingAnimation {
            let isPlaying = motion?.isPlaying == true && !isStill
            let card = Card(progress: motion?.progress ?? 1, closed: motion?.closedCard ?? .zero, isPlaying: isPlaying, cornerRadius: cornerRadius)
            content
                .clipShape(card)
                .background { if isPlaying { card.fill(color).shadow(color: .black.opacity(0.03), radius: 15, y: 5) } }
        } else {
            content
        }
    }

    private struct Card: Shape {
        var progress: Double
        let closed: CGSize
        let isPlaying: Bool
        let cornerRadius: CGFloat

        var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        func path(in rect: CGRect) -> Path {
            guard isPlaying else { return Path(rect.insetBy(dx: -2000, dy: -2000)) }
            let way = DuoOpening.settle(DuoOpening.part(progress, from: 0, to: 0.62))
            let size = CGSize(width: min(rect.width, closed.width + (rect.width - closed.width) * way),
                              height: min(rect.height, closed.height + (rect.height - closed.height) * way))
            return Path(roundedRect: CGRect(origin: rect.origin, size: size), cornerRadius: cornerRadius)
        }
    }
}

/// The month's card says how large it is on the outer screen, and grows from
/// there on its page.
struct OpeningMonthCard: ViewModifier {
    let fillsPage: Bool
    let color: Color
    @Environment(DuoOpeningMotion.self) private var motion: DuoOpeningMotion?
    @Environment(\.outerScreen) private var outerScreen

    func body(content: Content) -> some View {
        if !DuoFeatures.openingAnimation {
            content
        } else if fillsPage {
            content.opensAsMonth(cornerRadius: 24, color: color)
        } else {
            content.onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                if outerScreen != nil { motion?.closedCard = size }
            }
        }
    }
}

// MARK: - The ring

/// The parts of the ring as plain shapes. Drawing the first chart takes iOS a
/// fifth of a second, which would stop everything that moves. The chart takes
/// over when all is still.
struct OpeningRing: View {
    let parts: [(name: String, displayName: String, total: Double, color: Color)]
    let selected: String?
    let progress: Double
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        let sum = parts.reduce(0) { $0 + $1.total }
        ZStack {
            ForEach(Array(parts.enumerated()), id: \.element.name) { index, part in
                let before = parts.prefix(index).reduce(0) { $0 + $1.total }
                RingPart(start: before / sum, end: (before + part.total) / sum, outer: selected == part.name ? 1 : 0.9)
                    .fill(part.color)
                    .shadow(radius: selected == part.name ? 4 : 0)
                    .opacity(selected == nil || selected == part.name ? 1 : 0.5)
            }
        }
        .modifier(Sweep(progress: isStill ? 1 : progress))
        .accessibilityHidden(true)
    }

    private struct Sweep: ViewModifier, Animatable {
        var progress: Double

        nonisolated var animatableData: Double {
            get { progress }
            set { progress = newValue }
        }

        func body(content: Content) -> some View {
            let way = DuoOpening.part(progress, from: 0.3, to: 0.97), turn = DuoOpening.settle(DuoOpening.part(progress, from: 0.3, to: 1))
            content
                .mask {
                    if way >= 1 {
                        Rectangle().padding(-20)
                    } else {
                        GeometryReader { space in
                            let side = min(space.size.width, space.size.height)
                            Circle()
                                .trim(from: 0, to: way * way * (3 - 2 * way))
                                .stroke(.black, lineWidth: side)
                                .rotationEffect(.degrees(-90))
                                .frame(width: side, height: side)
                                .position(x: space.size.width / 2, y: space.size.height / 2)
                        }
                    }
                }
                .rotationEffect(.degrees(-50 * (1 - turn)))
        }
    }
}

/// One part, drawn as Swift Charts draws it: straight sides two points from the
/// neighbor, and rounded corners.
nonisolated struct RingPart: Shape {
    let start: Double
    let end: Double
    let outer: Double
    /// Of the outer edge, not of the whole circle.
    var inner = 0.62
    var inset: CGFloat = 2
    var cornerRadius: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        let full = min(rect.width, rect.height) / 2, center = CGPoint(x: rect.midX, y: rect.midY)
        let far = full * outer, near = far * inner, from = start * 2 * .pi - .pi / 2, to = end * 2 * .pi - .pi / 2
        guard end > start, far > near else { return Path() }
        // Where a circle in a corner sits, as an angle from the side.
        func lean(_ radius: CGFloat, at distance: CGFloat) -> Double { Double(asin(min(1, (inset + radius) / distance))) }
        let half = (to - from) / 2
        guard half > lean(0, at: far) else { return Path() }
        // Corners get smaller where a part is too narrow for them.
        func fitting(_ distance: (CGFloat) -> CGFloat) -> CGFloat {
            var radius = min(cornerRadius, (far - near) / 2)
            while radius > 0.1, lean(radius, at: distance(radius)) > half { radius -= 0.1 }
            return max(0, radius)
        }
        let big = fitting { far - $0 }, small = fitting { near + $0 }
        let bigLean = lean(big, at: far - big), smallLean = min(half, lean(small, at: near + small))
        func point(_ distance: CGFloat, _ angle: Double) -> CGPoint { CGPoint(x: center.x + distance * CGFloat(cos(angle)), y: center.y + distance * CGFloat(sin(angle))) }
        var path = Path()
        path.addArc(center: center, radius: far, startAngle: .radians(from + bigLean), endAngle: .radians(to - bigLean), clockwise: false)
        path.addArc(center: point(far - big, to - bigLean), radius: big, startAngle: .radians(to - bigLean), endAngle: .radians(to + .pi / 2), clockwise: false)
        path.addArc(center: point(near + small, to - smallLean), radius: small, startAngle: .radians(to + .pi / 2), endAngle: .radians(to - smallLean + .pi), clockwise: false)
        path.addArc(center: center, radius: near, startAngle: .radians(to - smallLean), endAngle: .radians(from + smallLean), clockwise: true)
        path.addArc(center: point(near + small, from + smallLean), radius: small, startAngle: .radians(from + smallLean + .pi), endAngle: .radians(from + 1.5 * .pi), clockwise: false)
        path.addArc(center: point(far - big, from + bigLean), radius: big, startAngle: .radians(from - .pi / 2), endAngle: .radians(from + bigLean), clockwise: false)
        path.closeSubpath()
        return path
    }
}
