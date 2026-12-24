import Charts
import SwiftUI
import XCTest
@testable import DailySpend

/// The animation while an iPhone Duo opens, without an iPhone Duo.
final class DuoOpeningTests: XCTestCase {
    func testItFollowsTheHinge() {
        XCTAssertEqual(DuoOpening.goal(at: 0), 0)
        XCTAssertEqual(DuoOpening.goal(at: 115), 0)
        XCTAssertEqual(DuoOpening.goal(at: 147.5), 0.5)
        XCTAssertEqual(DuoOpening.goal(at: 180), 1)
        XCTAssertEqual(DuoOpening.goal(at: 200), 1)
        XCTAssertEqual(DuoOpening.goal(at: .nan), 1, "Never stuck")
    }

    func testNothingMovesUntilThePhoneOpens() {
        var opening = DuoOpening()
        XCTAssertEqual(opening.goal, 1)
        XCTAssertFalse(opening.move(to: 150, at: 1))
        XCTAssertFalse(opening.check(at: 99))
        XCTAssertEqual(opening, DuoOpening())
    }

    func testItNeverRunsBackward() {
        var opening = DuoOpening()
        opening.start(at: 0, angle: 120)
        XCTAssertTrue(opening.move(to: 150, at: 0.1))
        let far = opening.goal
        XCTAssertFalse(opening.move(to: 130, at: 0.15))
        XCTAssertFalse(opening.move(to: 150, at: 0.2))
        XCTAssertEqual(opening.goal, far)
        XCTAssertTrue(opening.move(to: 151, at: 0.21))
        XCTAssertGreaterThan(opening.goal, far)
    }

    func testAHandThatStopsLetsItFinish() {
        var opening = DuoOpening()
        opening.start(at: 10, angle: 118)
        XCTAssertTrue(opening.move(to: 140, at: 10.1))
        XCTAssertFalse(opening.check(at: 10.2))
        XCTAssertEqual(opening.phase, .following)
        XCTAssertTrue(opening.check(at: 10.27))
        XCTAssertEqual(opening.goal, 1)
        XCTAssertFalse(opening.check(at: 10.3), "Once")
        // Trembling or closing a little changes nothing any more.
        XCTAssertFalse(opening.move(to: 141, at: 10.31))
        XCTAssertFalse(opening.check(at: 11.29))
        XCTAssertEqual(opening.phase, .finishing)
        XCTAssertFalse(opening.check(at: 11.31))
        XCTAssertEqual(opening.phase, .still)
    }

    /// Fast, slow, trembling, and stopped halfway: twenty ways to open it.
    func testItAlwaysEnds() {
        for speed in [30.0, 65, 130, 400, 2000] {
            for stop in [120.0, 135, 160, 180] {
                var opening = DuoOpening(), time = 5.0, angle = 116.0, goal = 0.0
                opening.start(at: time, angle: angle)
                while opening.phase != .still {
                    time += 1 / 30
                    angle = min(stop, angle + speed / 30) - (Int(time * 30) % 3 == 0 ? 0.4 : 0)
                    _ = opening.move(to: angle, at: time)
                    _ = opening.check(at: time)
                    XCTAssertGreaterThanOrEqual(opening.goal, goal)
                    goal = opening.goal
                    guard time < 12 else { return XCTFail("\(speed) to \(stop) never ends") }
                }
                XCTAssertEqual(opening.goal, 1, "\(speed) to \(stop)")
            }
        }
    }

    func testAFastOpeningCanStillBeSeen() {
        var opening = DuoOpening()
        opening.start(at: 3, angle: 180)
        XCTAssertEqual(opening.duration(at: 3), 1.25)
        XCTAssertEqual(opening.duration(at: 3.2), 1.05, accuracy: 0.001)
        XCTAssertEqual(opening.duration(at: 3.8), 0.45, accuracy: 0.001)
        XCTAssertEqual(opening.duration(at: 9), 0.45)
        // It is over before the chart takes the ring's place.
        XCTAssertGreaterThan(Spring(duration: DuoOpening.shortest, bounce: 0.05).value(target: 1.0, time: DuoOpening.limit), 0.97)
    }

    func testClosingEndsItAtOnce() {
        var opening = DuoOpening()
        opening.start(at: 0, angle: 120)
        opening.end()
        XCTAssertEqual(opening, DuoOpening())
    }

    func testItPlaysOnlyWhenThePhoneOpensInFrontOfSomeone() {
        let open = DuoOpening.Conditions(wasClosed: true, isActive: true, isLocked: false, isCovered: false)
        XCTAssertTrue(open.allowsAnimation)
        for change in [\DuoOpening.Conditions.wasClosed, \.isActive, \.isLocked, \.isCovered] {
            var other = open
            other[keyPath: change].toggle()
            XCTAssertFalse(other.allowsAnimation)
        }
    }

    func testEveryPieceStartsAwayAndEndsInPlace() {
        for index in -1...40 {
            XCTAssertEqual(DuoOpening.card(index, at: 0), 0)
            XCTAssertEqual(DuoOpening.card(index, at: 1), 1, accuracy: 0.000_001)
            for step in 1...50 {
                let before = DuoOpening.card(index, at: Double(step - 1) / 50), now = DuoOpening.card(index, at: Double(step) / 50)
                XCTAssertGreaterThanOrEqual(now, before)
                XCTAssertGreaterThanOrEqual(now, DuoOpening.card(index + 1, at: Double(step) / 50), "One after another")
            }
        }
    }

    // MARK: The motion

    @MainActor
    private func open(_ motion: DuoOpeningMotion, isActive: Bool = true, isLocked: Bool = false, isStill: Bool = false) {
        motion.hingeMoved(to: 100, isClosed: true)
        motion.postureChanged(from: .compact, to: .openFlat, isActive: isActive, isLocked: isLocked, isStill: isStill)
    }

    @MainActor
    func testTheMotionGoesForwardAndEnds() async throws {
        for isStill in [false, true] {
            let motion = DuoOpeningMotion()
            XCTAssertEqual(motion.progress, 1)
            open(motion, isStill: isStill)
            XCTAssertTrue(motion.isPlaying)
            XCTAssertEqual(motion.progress, 0, "The first frame of the new layout")
            motion.hingeMoved(to: 180, isClosed: false)
            var last = 0.0
            for _ in 0..<150 where motion.isPlaying {
                try await Task.sleep(for: .milliseconds(20))
                XCTAssertGreaterThanOrEqual(motion.progress, last)
                last = motion.progress
            }
            XCTAssertFalse(motion.isPlaying)
            XCTAssertEqual(motion.progress, 1)
        }
    }

    @MainActor
    func testATapOrClosingEndsTheMotionAtOnce() {
        let motion = DuoOpeningMotion()
        open(motion)
        motion.finish()
        XCTAssertFalse(motion.isPlaying)
        XCTAssertEqual(motion.progress, 1)
        open(motion)
        motion.postureChanged(from: .openFlat, to: .compact, isActive: true, isLocked: false, isStill: false)
        XCTAssertFalse(motion.isPlaying)
        XCTAssertEqual(motion.progress, 1)
    }

    @MainActor
    func testTheMotionStaysAwayWhenItShould() {
        let motion = DuoOpeningMotion()
        motion.postureChanged(from: .compact, to: .openFlat, isActive: true, isLocked: false, isStill: false)
        XCTAssertFalse(motion.isPlaying, "Started with the phone open")
        open(motion, isLocked: true)
        XCTAssertFalse(motion.isPlaying)
        open(motion, isActive: false)
        XCTAssertFalse(motion.isPlaying)
        motion.isReadingReceipt = true
        open(motion)
        XCTAssertFalse(motion.isPlaying)
        XCTAssertEqual(motion.progress, 1)
    }

    // MARK: The ring

    /// When all is still, the real chart takes the place of the shapes. Nobody
    /// may see it happen.
    @MainActor
    func testTheShapesLookLikeTheChart() throws {
        for (amounts, selected) in [([74.0, 72, 58.4, 52, 36.72, 24, 18.6, 13.99], nil), ([90, 9, 0.6], nil), ([40, 30, 20], 1), ([10], nil)] as [([Double], Int?)] {
            let colors: [Color] = [.green, .indigo, .yellow, .orange, .pink, .red, .blue, .purple]
            let parts = amounts.enumerated().map { (name: "\($0)", displayName: "\($0)", total: $1, color: colors[$0]) }
            let chart = Chart(parts, id: \.name) { part in
                SectorMark(angle: .value("Amount", part.total), innerRadius: .ratio(0.62), outerRadius: part.name == selected.map(String.init) ? .ratio(1) : .ratio(0.9), angularInset: 2)
                    .cornerRadius(8)
                    .foregroundStyle(part.color)
                    .opacity(selected == nil || part.name == selected.map(String.init) ? 1 : 0.5)
            }
            .chartLegend(.hidden)
            let ring = OpeningRing(parts: parts, selected: selected.map(String.init), progress: 1)
            // Half a pixel along the edges, and the shadow of a picked part.
            let difference = try difference(chart, ring, side: 230)
            XCTAssertLessThan(difference, selected == nil ? 0.012 : 0.025, "\(amounts)")
        }
    }

    /// The part of the picture that looks different.
    @MainActor
    private func difference(_ one: some View, _ other: some View, side: CGFloat) throws -> Double {
        func pixels(_ view: some View) throws -> [UInt8] {
            let renderer = ImageRenderer(content: view.frame(width: side, height: side).background(.white))
            renderer.scale = 2
            let image = try XCTUnwrap(renderer.cgImage)
            var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let context = try XCTUnwrap(CGContext(data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return data
        }
        let first = try pixels(one), second = try pixels(other)
        XCTAssertEqual(first.count, second.count)
        XCTAssertGreaterThan(Set(first).count, 2, "Something was drawn")
        let changed = stride(from: 0, to: first.count, by: 4).filter { at in (0..<3).contains { abs(Int(first[at + $0]) - Int(second[at + $0])) > 60 } }
        return Double(changed.count) / Double(first.count / 4)
    }

    func testEveryPartOfTheRingCanBeDrawn() {
        let space = CGRect(x: 0, y: 0, width: 230, height: 230)
        for (start, end) in [(0.0, 1.0), (0, 0.5), (0.2, 0.2001), (0.3, 0.31), (0.999, 1), (0.5, 0.5), (0.6, 0.5)] {
            let path = RingPart(start: start, end: end, outer: 0.9).path(in: space)
            XCTAssertTrue(path.isEmpty || space.insetBy(dx: -1, dy: -1).contains(path.boundingRect), "\(start) to \(end)")
        }
        XCTAssertTrue(RingPart(start: 0, end: 1, outer: 0.9).path(in: .zero).isEmpty)
    }

    /// Two expenses can share an ID. Home used to stop the app over that.
    func testTwoExpensesWithOneIDOpenHome() {
        let one = UUID(), other = UUID()
        XCTAssertEqual(DuoOpening.places(of: [one, other, one]), [one: 0, other: 1])
        XCTAssertEqual(DuoOpening.places(of: (0..<9).map { _ in UUID() }).count, 6)
    }

    /// "12." goes on as "12." after folding, so a 5 makes 12.5. Without folding,
    /// "1,2" is shown as the 12 it means.
    func testTypedTextComesBackOnlyRightAfterFolding() {
        let numbers = TypedNumbers(), now = Date()
        numbers.texts["price"] = "12."
        XCTAssertNil(numbers.text(for: "price", value: 12, now: now), "Never folded")
        numbers.folded = now
        XCTAssertEqual(numbers.text(for: "price", value: 12, now: now.addingTimeInterval(1.2)), "12.")
        XCTAssertNil(numbers.text(for: "price", value: 30, now: now), "Another number is there by now")
        XCTAssertNil(numbers.text(for: "price", value: nil, now: now), "The item was added")
        XCTAssertNil(numbers.text(for: "tax", value: 12, now: now))
        XCTAssertNil(numbers.text(for: "price", value: 12, now: now.addingTimeInterval(10)))
    }
}
