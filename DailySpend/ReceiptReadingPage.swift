import SwiftUI
import UIKit

/// A page of an open iPhone Duo while a receipt is read. The same story as the
/// pop-up on every other iPhone, with the receipt itself as the paper: light
/// passes over it, a magnifying glass goes along its dishes, its total is
/// outlined, and then all of it is in sight while every line is ticked off.
struct ReceiptReadingPage: View {
    /// Nil until it is off its table.
    let sheet: ReceiptSheet?
    /// Nil until the text is recognized.
    let places: ReceiptReadingPlaces?
    let themeColor: Color
    let onCancel: () -> Void

    /// How what was there comes back: as soon as the receipt has faded.
    static let handover = Animation.easeInOut(duration: 0.28).delay(0.04)

    @State private var clock = ReceiptReadingClock()
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        GeometryReader { page in
            if reduceMotion {
                TimelineView(.periodic(from: .now, by: 0.2)) { content(at: $0.date, page: page.size) }
            } else {
                TimelineView(.animation) { content(at: $0.date, page: page.size) }
            }
        }
        .opacity(appeared ? 1 : 0)
        // What was there fades first, so that no words are ever on top of others.
        .onAppear { withAnimation(.easeOut(duration: 0.3).delay(0.14)) { appeared = true } }
        // The keyboard belongs to the other page.
        .ignoresSafeArea(edges: .bottom)
        .onChange(of: places != nil, initial: true) { _, isKnown in if isKnown { clock.stopWaiting(at: Date()) } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.isZh ? "正在读取收据" : "Reading receipt")
    }

    @ViewBuilder
    private func content(at date: Date, page: CGSize) -> some View {
        let time = clock.time(at: date), step = ReceiptReadingStep.at(time)
        let stage = ReceiptReadingStage(sheet: sheet, places: places, time: time, beat: date.timeIntervalSince(clock.start), isStill: reduceMotion, themeColor: themeColor)
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                ScrollView {
                    VStack(spacing: 20) {
                        header
                        stage.frame(height: max(150, page.height * 0.26))
                        words(step)
                    }
                    .padding(.top, InsightsPages.top)
                    .padding(.bottom, InsightsPages.bottom)
                }
                .scrollBounceBehavior(.basedOnSize)
            } else if page.width > page.height * 1.15 {
                // On the half of a phone that stands on a table.
                HStack(spacing: 20) {
                    stage
                    VStack(spacing: 14) {
                        words(step)
                        note.multilineTextAlignment(.center)
                    }
                    .frame(width: page.width * 0.42)
                }
                .padding(.vertical, 12)
            } else {
                VStack(spacing: 0) {
                    header
                    stage.padding(.top, 12)
                    words(step).padding(.top, 14)
                }
                .padding(.top, InsightsPages.top)
                .padding(.bottom, InsightsPages.bottom + 12)
            }
        }
        .padding(.horizontal, 16)
        .frame(width: page.width, height: page.height)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L10n.isZh ? "收据" : "Receipt")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            note
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private var note: some View {
        Text(L10n.isZh ? "只在核对时显示，照片不会保存。" : "Shown only while you check it. The picture is not saved.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func words(_ step: ReceiptReadingStep) -> some View {
        VStack(spacing: 8) {
            ReceiptReadingWords(step: step, isOnPage: true)
            Label(L10n.isZh ? "在此设备上处理" : "Processed on this device", systemImage: "lock.fill")
                .font(.footnote)
                .foregroundStyle(.secondary)
            Button(L10n.cancel, action: onCancel)
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.bordered)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(themeColor)
                .padding(.top, 6)
                .accessibilityIdentifier("receipt-reading-cancel")
        }
    }
}

// MARK: - Time

/// The story waits at its first step until the text is recognized, so that the
/// glass goes to the real dishes. Not for long: some photos have no text.
nonisolated struct ReceiptReadingClock: Equatable {
    static let longestWait: TimeInterval = 4
    /// Just before the first step ends.
    private static let waiting = ReceiptReadingStep.duration - 0.02

    var start = Date()
    private var waited: TimeInterval?

    init(start: Date = Date()) { self.start = start }

    func time(at date: Date) -> TimeInterval {
        let passed = max(0, date.timeIntervalSince(start))
        if let waited { return passed - waited }
        return passed < Self.longestWait ? min(passed, Self.waiting) : passed - Self.longestWait + Self.waiting
    }

    /// Time goes on from where it stood.
    mutating func stopWaiting(at date: Date) {
        guard waited == nil else { return }
        waited = max(0, date.timeIntervalSince(start)) - time(at: date)
    }
}

// MARK: - The scene

/// Where everything is at a moment of the reading. Lengths are in points, and
/// places on the paper are parts of its width.
nonisolated struct ReceiptReadingScene: Equatable {
    /// The paper's width, and its top in the stage.
    let width: CGFloat
    let top: CGFloat
    /// The light, from the top of the stage to its bottom.
    let beam: CGFloat
    /// The middle of the magnifying glass on the paper.
    let glass: CGPoint
    /// How many of the lines are ticked, and how much of the ticks there is to see.
    let ticked: CGFloat
    let ticks: CGFloat

    static let margin: CGFloat = 0.06

    /// `rows` are the middles of the dishes, top first, and `total` that of the
    /// total.
    init(time: TimeInterval, stage: CGSize, height: CGFloat, rows: [CGFloat], total: CGFloat, isStill: Bool = false) {
        func soft(_ x: Double) -> CGFloat { let x = min(max(x, 0), 1); return CGFloat(x * x * x * (x * (x * 6 - 15) + 10)) }
        func between(_ a: CGFloat, _ b: CGFloat, _ part: CGFloat) -> CGFloat { a + (b - a) * part }
        func begin(_ step: ReceiptReadingStep) -> Double { Double(step.rawValue) * ReceiptReadingStep.duration }
        let edge = stage.height * Self.margin
        let whole = min(stage.width * 0.72, (stage.height - 2 * edge) / height)
        let close = max(whole, min(stage.width * 0.66, 320))
        let first = rows.first ?? height / 2, last = rows.last ?? height / 2

        // Along the dishes, then to the total, and back to see all of it.
        let along = soft((time - begin(.items) - 0.3) / (ReceiptReadingStep.duration - 0.3))
        let row = between(first, last, along)
        let away = isStill ? 1 : soft((time - begin(.math)) / 0.95)
        var focus = between(0, row, soft((time - begin(.items)) / 0.6))
        focus = between(focus, total, soft((time - begin(.total)) / 0.7))
        focus = between(focus, height / 2, away)
        width = between(close, whole, away)
        let length = height * width
        top = length <= stage.height - 2 * edge ? (stage.height - length) / 2
            : min(max(stage.height / 2 - focus * width, stage.height - edge - length), edge)

        beam = soft(time / ReceiptReadingStep.duration)
        // It swings a little from names to prices.
        // While the paper moves to the first dish, it stays in sight, with its
        // handle.
        let sight = (min(64, stage.height * 0.3) - top) / width ... (stage.height - min(100, stage.height * 0.4) - top) / width
        glass = CGPoint(x: 0.5 - 0.2 * cos(Double(along) * 2.5 * .pi),
                        y: isStill ? rows[safe: rows.count / 2] ?? height / 2 : min(max(row, sight.lowerBound), sight.upperBound))

        // One after the other, with a rest, and again until the reading ends.
        let period = 3.4, checking = time - begin(.math) - 0.55
        let turn = max(0, checking).truncatingRemainder(dividingBy: period)
        ticked = isStill ? CGFloat(rows.count + 1) : checking < 0 ? 0 : CGFloat(min(turn / 2, 1)) * CGFloat(rows.count + 1)
        ticks = isStill ? 1 : 1 - soft((turn - period + 0.35) / 0.35)
    }
}

/// The receipt on a soft halo, and what happens on it.
struct ReceiptReadingStage: View {
    let sheet: ReceiptSheet?
    let places: ReceiptReadingPlaces?
    /// Time in the story, and time since it began, for what always moves.
    let time: TimeInterval
    let beat: TimeInterval
    let isStill: Bool
    let themeColor: Color

    var body: some View {
        GeometryReader { stage in
            let height = sheet?.height ?? 2
            let items = (places?.items ?? []).compactMap { sheet?.place($0) }
            let total = places?.total.flatMap { sheet?.place($0) }
            // Without text to go by, the middle of the paper.
            let rows = items.isEmpty ? (0..<6).map { height * (0.3 + 0.07 * CGFloat($0)) } : items.map(\.frame.midY)
            let end = total?.frame.midY ?? min(height * 0.96, (rows.last ?? 0) + height * 0.08)
            let shown = isStill ? (Double(ReceiptReadingStep.at(time).rawValue) + 0.6) * ReceiptReadingStep.duration : time
            let scene = ReceiptReadingScene(time: shown, stage: stage.size, height: height, rows: rows, total: end, isStill: isStill)
            let size = min(stage.size.width, stage.size.height)
            ZStack {
                halo(size * 0.94)
                if let sheet {
                    paper(sheet, scene: scene, items: items, total: total, rows: rows + [end], time: shown, stage: stage.size)
                        .rotationEffect(.degrees(isStill ? 0 : -1.1 + 0.9 * sin(beat * 1.2)))
                        .offset(y: isStill ? 0 : -3 * sin(beat * 2.4))
                        .id(ObjectIdentifier(sheet.picture))
                        .transition(.opacity)
                }
                ReceiptSparkle(size: 30, time: beat, phase: 0, themeColor: themeColor, isStill: isStill).offset(x: size * 0.42, y: -size * 0.36)
                ReceiptSparkle(size: 19, time: beat, phase: 2.1, themeColor: themeColor, isStill: isStill).offset(x: -size * 0.44, y: -size * 0.2)
                ReceiptSparkle(size: 24, time: beat, phase: 4.2, themeColor: themeColor, isStill: isStill).offset(x: -size * 0.38, y: size * 0.36)
            }
            .frame(width: stage.size.width, height: stage.size.height)
            .animation(.easeOut(duration: 0.3), value: sheet)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.isZh ? "收据照片" : "Photo of the receipt")
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("receipt-photo")
    }

    private func halo(_ size: CGFloat) -> some View {
        let wave = (beat * 0.6).truncatingRemainder(dividingBy: 1)
        return ZStack {
            Circle()
                .fill(themeColor.opacity(0.14))
                .scaleEffect(isStill ? 1 : 1 + 0.02 * sin(beat * 2.4))
            Circle()
                .stroke(themeColor.opacity(0.18), lineWidth: 1.5)
                .scaleEffect(1 + 0.1 * wave)
                .opacity(isStill ? 0 : 1 - wave)
        }
        .frame(width: size, height: size)
    }

    private func paper(_ sheet: ReceiptSheet, scene: ReceiptReadingScene, items: [ReceiptPlace], total: ReceiptPlace?, rows: [CGFloat], time: TimeInterval, stage: CGSize) -> some View {
        let length = sheet.height * scene.width
        let found = ReceiptReadingStep.items.presence(at: time), outline = ReceiptReadingStep.total.presence(at: time), math = ReceiptReadingStep.math.presence(at: time)
        let light = ReceiptReadingStep.reading.presence(at: time)
        return ZStack(alignment: .topLeading) {
            Image(uiImage: sheet.picture)
                .resizable()
                .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
            if light > 0 {
                Color.clear
                    .overlay(alignment: .top) { beam(scene: scene, stage: stage) }
                    // Only on the paper, along its real edges.
                    .mask { Image(uiImage: sheet.picture).resizable() }
                    .opacity(light)
            }
            ForEach(items.indices, id: \.self) { index in
                // The dishes the glass has passed.
                let row = items[index].frame, passed = min(max((scene.glass.y - row.minY) / max(row.height, 0.001), 0), 1)
                mark(items[index], scene: scene)
                    .fill(themeColor.opacity(0.2))
                    .blendMode(.multiply)
                    .opacity(found * (isStill ? 1 : passed) + 0.35 * outline)
            }
            if let total {
                mark(total, scene: scene)
                    .fill(themeColor.opacity(0.14))
                    .overlay { mark(total, scene: scene).stroke(themeColor, lineWidth: 2.5) }
                    .scaleEffect(1.2 - 0.2 * outline, anchor: UnitPoint(x: total.frame.midX, y: total.frame.midY / sheet.height))
                    .opacity(outline)
            }
            ticks(scene: scene, rows: rows).opacity(math * scene.ticks)
            glass(sheet, scene: scene, presence: found)
        }
        .frame(width: scene.width, height: length, alignment: .topLeading)
        .position(x: stage.width / 2, y: scene.top + length / 2)
        .frame(width: stage.width, height: stage.height)
        // A long receipt fades out where the page goes on.
        .mask {
            VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: stage.height * ReceiptReadingScene.margin)
                Rectangle()
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: stage.height * ReceiptReadingScene.margin)
            }
            .padding(.horizontal, -40)
        }
    }

    private func beam(scene: ReceiptReadingScene, stage: CGSize) -> some View {
        LinearGradient(colors: [themeColor.opacity(0), themeColor.opacity(0.3)], startPoint: .top, endPoint: .bottom)
            .frame(height: 96)
            .overlay(alignment: .bottom) {
                Rectangle()
                    .fill(themeColor)
                    .frame(height: 2)
                    .shadow(color: themeColor, radius: 5)
            }
            // Over the part of the paper that is in sight.
            .offset(y: isStill ? stage.height * 0.4 - scene.top : scene.beam * (stage.height + 20) - scene.top - 96)
    }

    /// A little larger than the row it is for, and leaning with it, but never
    /// over the edge of the paper.
    private func mark(_ place: ReceiptPlace, scene: ReceiptReadingScene) -> Path {
        let left = max(place.frame.minX * scene.width - 6, 4), right = min(place.frame.maxX * scene.width + 6, scene.width - 4)
        let size = CGSize(width: max(right - left, 1), height: place.frame.height * scene.width + 6)
        let row = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
        return Path(roundedRect: row, cornerRadius: min(row.height / 3, 7), style: .continuous)
            .applying(CGAffineTransform(translationX: (left + right) / 2, y: place.frame.midY * scene.width).rotated(by: place.angle))
    }

    /// Beside the paper, so that no price is covered. Where the lines are close
    /// together there are fewer, or they would run into each other.
    private func ticks(scene: ReceiptReadingScene, rows: [CGFloat]) -> some View {
        let items = rows.dropLast().map { $0 * scene.width }, total = (rows.last ?? 0) * scene.width
        let marks = Self.spread(items) + [total]
        let gap = marks.count > 2 ? (marks[marks.count - 2] - marks[0]) / CGFloat(marks.count - 2) : 20
        let size = min(max(gap * 0.72, 9), 17), done = scene.ticked / CGFloat(max(rows.count, 1)) * CGFloat(marks.count)
        return ZStack(alignment: .topLeading) {
            ForEach(marks.indices, id: \.self) { index in
                let isTotal = index == marks.count - 1
                let part = min(max((done - CGFloat(index)) * 1.6, 0), 1)
                Image(systemName: isTotal ? "checkmark.circle.fill" : "checkmark")
                    .font(.system(size: isTotal ? max(size * 1.5, 20) : size, weight: .heavy))
                    .foregroundStyle(themeColor)
                    .scaleEffect(part * (1 + 0.35 * sin(.pi * part)))
                    .position(x: scene.width + 18, y: marks[index])
            }
        }
    }

    /// The places of the lines, or as many between the first and the last as
    /// have room.
    static func spread(_ lines: [CGFloat], room: CGFloat = 13) -> [CGFloat] {
        guard let first = lines.first, let last = lines.last, lines.count > 1 else { return lines }
        let most = max(Int((last - first) / room) + 1, 2)
        guard most < lines.count else { return lines }
        return (0..<most).map { first + (last - first) * CGFloat($0) / CGFloat(most - 1) }
    }

    /// What is under the glass is larger.
    private func glass(_ sheet: ReceiptSheet, scene: ReceiptReadingScene, presence: Double) -> some View {
        let size: CGFloat = 108, zoom = scene.width * (isStill ? 2.2 : 1.55)
        return ZStack {
            Capsule()
                .fill(themeColor)
                .frame(width: 13, height: 46)
                .offset(y: size / 2 + 20)
                .rotationEffect(.degrees(-45))
            Image(uiImage: sheet.picture)
                .resizable()
                .frame(width: zoom, height: sheet.height * zoom)
                .offset(x: (0.5 - scene.glass.x) * zoom, y: (sheet.height / 2 - scene.glass.y) * zoom)
                .frame(width: size, height: size)
                .background(.white)
                .clipShape(Circle())
                .overlay { Circle().strokeBorder(themeColor, lineWidth: 7) }
                .overlay { Circle().inset(by: 7).stroke(.white.opacity(0.55), lineWidth: 1.5) }
        }
        .compositingGroup()
        .shadow(color: .black.opacity(0.2), radius: 10, y: 5)
        .scaleEffect(0.7 + 0.3 * presence)
        .opacity(presence)
        .position(x: scene.glass.x * scene.width, y: scene.glass.y * scene.width)
    }
}

private nonisolated extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
