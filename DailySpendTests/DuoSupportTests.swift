import SwiftUI
import XCTest
@testable import DailySpend

/// How an iPhone Duo is held, and where its two pages meet. The numbers are
/// the ones the iPhone Duo simulator reports.
@MainActor
final class DuoSupportTests: XCTestCase {
    private func fold(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, isBent: Bool = false) -> DeviceFold {
        DeviceFold(frame: CGRect(x: x, y: y, width: width, height: height), isBent: isBent)
    }

    private func posture(_ fold: DeviceFold?, _ width: CGFloat, _ height: CGFloat) -> DevicePosture {
        DevicePosture(fold: fold, size: CGSize(width: width, height: height))
    }

    func testOpenAndProppedPhones() {
        // Open on its side, flat and like a book.
        XCTAssertEqual(posture(fold(455.5, 0, 40, 669), 867, 635), .openFlat)
        XCTAssertEqual(posture(fold(455.5, 0, 40, 669, isBent: true), 867, 635), .openFlat)
        XCTAssertEqual(posture(fold(455.5, 0, 40, 669), 951, 669), .openFlat, "Without the safe area")
        // Upright: standing on a table, and held flat.
        XCTAssertEqual(posture(fold(0, 373.5, 669, 40, isBent: true), 669, 835), .tabletop)
        XCTAssertEqual(posture(fold(0, 373.5, 669, 40), 669, 835), .compact)
    }

    /// No size makes another device look like an open iPhone Duo: large
    /// iPhones on their side and iPads are wide too.
    func testEveryDeviceWithoutAFoldKeepsTodaysLayout() {
        for width in stride(from: CGFloat(320), through: 1400, by: 10) {
            for height in stride(from: CGFloat(320), through: 1400, by: 30) {
                XCTAssertEqual(posture(nil, width, height), .compact)
            }
        }
    }

    func testAPageIsNeverSmallerThanAnIPhone() {
        // Two apps share the open screen, and the fold is outside or at the edge.
        XCTAssertEqual(posture(fold(455.5, 0, 40, 669), 433, 635), .compact)
        XCTAssertEqual(posture(fold(-20, 0, 40, 669), 433, 635), .compact)
        XCTAssertEqual(posture(fold(413, 0, 40, 669), 640, 635), .compact)
        for middle in stride(from: CGFloat(-100), through: 1100, by: 5) {
            let isPage = middle >= 320 && 951 - middle >= 320
            XCTAssertEqual(posture(fold(middle - 20, 0, 40, 669), 951, 669), isPage ? .openFlat : .compact, "\(middle)")
            XCTAssertEqual(posture(fold(0, middle - 20, 669, 40, isBent: true), 669, 951), isPage ? .tabletop : .compact, "\(middle)")
        }
    }

    private func pages(_ width: CGFloat, _ height: CGFloat, _ posture: DevicePosture, _ fold: DeviceFold?) -> [CGRect] {
        FoldLayout.pages(in: CGSize(width: width, height: height), posture: posture, fold: fold)
    }

    func testThePagesMeetAtTheFold() {
        XCTAssertEqual(pages(867, 635, .openFlat, fold(455.5, 0, 40, 669)),
                       [CGRect(x: 0, y: 0, width: 475.5, height: 635), CGRect(x: 475.5, y: 0, width: 391.5, height: 635)])
        XCTAssertEqual(pages(669, 835, .tabletop, fold(0, 373.5, 669, 40, isBent: true)),
                       [CGRect(x: 0, y: 0, width: 669, height: 393.5), CGRect(x: 0, y: 393.5, width: 669, height: 441.5)])
        XCTAssertEqual(pages(393, 852, .compact, nil), [CGRect(x: 0, y: 0, width: 393, height: 852)])
    }

    /// iOS keeps its column of buttons on one side only. Whichever it is, the
    /// pages meet at the fold and not in the middle of what is left.
    func testTheColumnOfButtonsCanBeOnEitherSide() {
        let inWindow = fold(455.5, 0, 40, 669)
        func widths(columnOnTheLeft left: CGFloat) -> [CGFloat] {
            pages(867, 635, .openFlat, inWindow.moved(by: CGPoint(x: -left, y: 0))).map(\.width)
        }
        XCTAssertEqual(widths(columnOnTheLeft: 0), [475.5, 391.5])
        XCTAssertEqual(widths(columnOnTheLeft: 84), [391.5, 475.5])
    }

    /// While the phone turns, iOS reports the fold from before for a moment.
    func testAFoldFromAnotherDirectionIsNotUsed() {
        for wrong in [nil, fold(0, 373.5, 669, 40), fold(900, 0, 40, 669), fold(-60, 0, 40, 669)] {
            XCTAssertEqual(pages(800, 600, .openFlat, wrong).map(\.width), [400, 400])
        }
        XCTAssertEqual(pages(600, 800, .tabletop, fold(455.5, 0, 40, 669)).map(\.height), [400, 400])
    }

    /// Standing on a table with the keyboard up: both pages stay above it.
    func testBothPagesStayWhileTyping() {
        let typing = pages(669, 374, .tabletop, fold(0, 291.5, 669, 40, isBent: true))
        XCTAssertEqual(typing.map(\.height), [187, 187])
        XCTAssertEqual(pages(867, 323, .openFlat, fold(455.5, 0, 40, 669)).map(\.width), [475.5, 391.5], "Side by side, only the height changes")
    }

    func testTheSwitchesAreOff() {
        // On since 2.1, wherever iPhone Duo can run.
        if #available(iOS 27.0, *) {
            XCTAssertTrue(DuoFeatures.twoPages)
            XCTAssertTrue(DuoFeatures.openingAnimation)
        } else {
            XCTAssertFalse(DuoFeatures.twoPages)
            XCTAssertFalse(DuoFeatures.openingAnimation)
        }
    }

    // MARK: - What stays when the phone folds

    private struct Page: View {
        let name: String
        let log: Log
        @State private var identity = UUID()
        var body: some View {
            Color.clear
                .onAppear { log.shown[name, default: []].append(identity) }
                .onDisappear { log.hidden.append(name) }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { log.frames[name] = $0 }
        }
    }

    private final class Log {
        nonisolated deinit { }
        var shown: [String: [UUID]] = [:]
        var hidden: [String] = []
        var frames: [String: CGRect] = [:]
    }

    /// Folding and unfolding must never replace the first page: that is where
    /// people type.
    func testTheFirstPageStaysTheSameViewInEveryPosture() async throws {
        let log = Log()
        func panes(_ posture: DevicePosture) -> some View {
            FoldAwarePanes { Page(name: "first", log: log) } secondary: { Page(name: "second", log: log) }
                .environment(\.devicePosture, posture)
                .ignoresSafeArea()
        }
        let host = UIHostingController(rootView: panes(.compact))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 700)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        func settle() async throws {
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
        }
        try await settle()
        XCTAssertEqual(log.frames["first"]?.width, 390)
        XCTAssertNil(log.shown["second"])

        for posture in [DevicePosture.openFlat, .tabletop, .openFlat, .compact, .openFlat] {
            host.rootView = panes(posture)
            try await settle()
            let first = try XCTUnwrap(log.frames["first"])
            switch posture {
            case .compact: XCTAssertEqual(first.size, CGSize(width: 390, height: 700))
            case .openFlat: XCTAssertEqual([first.width, log.frames["second"]?.minX], [195, 195])
            case .tabletop: XCTAssertEqual([first.height, log.frames["second"]?.minY], [350, 350])
            }
        }
        XCTAssertEqual(log.shown["first"]?.count, 1, "Shown once, never replaced")
        XCTAssertEqual(log.hidden, ["second"])
        XCTAssertEqual(Set(log.shown["second"] ?? []).count, 2, "The second page starts anew after the compact layout")
    }

    /// Settings keeps its second page instead, with what is open on it.
    func testTheSecondPageCanBeTheOneThatStays() async throws {
        final class Opened { var path = [1, 2]; nonisolated deinit { } }
        let log = Log(), opened = Opened()
        func panes(_ posture: DevicePosture) -> some View {
            FoldAwarePanes(lasting: .second) { Page(name: "first", log: log) } secondary: {
                NavigationStack(path: Binding { opened.path } set: { opened.path = $0 }) {
                    Page(name: "root", log: log).navigationDestination(for: Int.self) { Page(name: "opened \($0)", log: log) }
                }
            }
            .environment(\.devicePosture, posture)
            .ignoresSafeArea()
        }
        let host = UIHostingController(rootView: panes(.openFlat))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 800, height: 700)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        for posture in [DevicePosture.openFlat, .compact, .openFlat, .tabletop, .compact] {
            host.rootView = panes(posture)
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertEqual(opened.path, [1, 2], "\(posture)")
            XCTAssertEqual(log.frames["opened 2"]?.width, posture == .openFlat ? 400 : 800, "\(posture)")
        }
        XCTAssertEqual(Set(log.shown["opened 2"] ?? []).count, 1, "Never replaced")
        XCTAssertEqual(Set(log.shown["first"] ?? []).count, 2, "Away while the phone is closed")
    }

    // MARK: - The outer screen

    func testOnlyAClosedDuoHasAColumnOnOneSide() throws {
        func screen(_ leading: CGFloat, _ trailing: CGFloat, _ width: CGFloat, _ height: CGFloat, _ posture: DevicePosture = .compact) -> OuterScreen? {
            OuterScreen(leading: leading, trailing: trailing, window: CGSize(width: width, height: height), posture: posture)
        }
        let closed = try XCTUnwrap(screen(0, 84, 466, 678))
        XCTAssertEqual(closed.column, 84)
        XCTAssertEqual(closed.middle, 233)
        XCTAssertNil(screen(0, 0, 390, 844), "iPhone 17e")
        XCTAssertNil(screen(62, 62, 956, 440), "A large iPhone on its side")
        XCTAssertNil(screen(0, 62, 956, 440), "Even if only one side were kept free")
        XCTAssertNil(screen(0, 0, 834, 1_194), "iPad")
        XCTAssertNil(screen(0, 84, 951, 669, .openFlat), "Open, the pages have their own layout")
        XCTAssertNil(screen(0, 0, 669, 951, .tabletop))
        XCTAssertNil(screen(0, 0, 669, 951), "Open and upright")
    }

    /// iOS reports the folding and the end of typing in either order.
    func testTypingGoesOnOnlyAfterFolding() {
        let now = Date()
        XCTAssertNil(FoldedWhileTyping().moment)
        XCTAssertNil(FoldedWhileTyping(folded: now).moment, "Nobody was typing")
        XCTAssertNil(FoldedWhileTyping(stopped: now).moment, "The keypad was put away by hand")
        XCTAssertEqual(FoldedWhileTyping(folded: now, stopped: now.addingTimeInterval(0.4)).moment, now.addingTimeInterval(0.4))
        XCTAssertEqual(FoldedWhileTyping(folded: now, stopped: now.addingTimeInterval(-0.4)).moment, now)
        XCTAssertNil(FoldedWhileTyping(folded: now, stopped: now.addingTimeInterval(-30)).moment, "Put away long before")
    }

    func testTheAmountIsAloneOnlyOnTheOuterScreen() {
        let screen = OuterScreen(leading: 0, trailing: 84, window: CGSize(width: 466, height: 678), posture: .compact)
        XCTAssertTrue(OuterForm(screen: screen, isTypingAmount: true).isAmountAlone)
        XCTAssertFalse(OuterForm(screen: screen, isTypingAmount: false).isAmountAlone)
        XCTAssertFalse(OuterForm(screen: nil, isTypingAmount: true).isAmountAlone)
    }
}
