import SwiftUI
import XCTest
@testable import DailySpend

final class SplitPagesTests: XCTestCase {
    private func session(people: Int, prices: [Double]) -> SplitSession {
        let session = SplitSession()
        for number in 1..<max(people, 1) { session.addPerson(name: "Person \(number + 1)") }
        for (index, price) in prices.enumerated() { session.addItem(name: "Item \(index)", price: price) }
        return session
    }

    func testNextGoesThroughTheItemsAndThenToTheTotal() {
        let bill = session(people: 2, prices: [5, 6, 7])
        var page = SplitPage.people, seen: [SplitPage] = []
        for _ in 0..<4 { page = bill.page(after: page); seen.append(page) }
        XCTAssertEqual(seen, bill.items.map { .item($0.id) } + [.total])
        XCTAssertEqual(bill.page(after: .scan), .item(bill.items[0].id), "After a scan, the first item")
        XCTAssertEqual(session(people: 2, prices: []).page(after: .people), .people, "An empty bill has nowhere to go")
    }

    func testAPageThatIsGoneGivesWay() {
        let bill = session(people: 2, prices: [5, 6])
        let gone = SplitPage.item(UUID())
        XCTAssertEqual(bill.page(gone, hasScan: true), .item(bill.items[0].id))
        XCTAssertEqual(bill.page(.scan, hasScan: false), .item(bill.items[0].id))
        XCTAssertEqual(bill.page(.scan, hasScan: true), .scan)
        XCTAssertEqual(bill.page(.total, hasScan: false), .total)
        XCTAssertEqual(session(people: 1, prices: []).page(gone, hasScan: false), .people)
    }

    func testDeletingAnItemShowsTheOneThatTakesItsPlace() {
        let bill = session(people: 2, prices: [5, 6, 7])
        let ids = bill.items.map(\.id)
        XCTAssertEqual(bill.page(removing: ids[0]), .item(ids[1]))
        XCTAssertEqual(bill.page(removing: ids[1]), .item(ids[2]))
        XCTAssertEqual(bill.page(removing: ids[2]), .item(ids[1]), "The last one leads back")
        let single = session(people: 2, prices: [5])
        XCTAssertEqual(single.page(removing: single.items[0].id), .people, "Without items, the people")
    }

    func testNextWaitsForAnItemNobodyShares() {
        let bill = session(people: 3, prices: [9])
        let page = SplitPage.item(bill.items[0].id)
        XCTAssertFalse(bill.isUnshared(page))
        bill.toggleEveryone(inItem: bill.items[0].id)
        XCTAssertTrue(bill.isUnshared(page))
        bill.togglePerson(bill.people[1].id, inItem: bill.items[0].id)
        XCTAssertFalse(bill.isUnshared(page))
        XCTAssertFalse(bill.isUnshared(.total))
    }

    /// Both layouts show the same session, so what everyone pays is the bill,
    /// to the cent.
    func testWhatEveryonePaysIsTheBill() {
        for people in [2, 4, 8] {
            let bill = session(people: people, prices: [16.50, 18, 7.55, 4.49, 6.01])
            bill.taxAmount = 4.73
            bill.tipSelection = 18
            // Each item with other people.
            for (index, item) in bill.items.enumerated() where index % 2 == 0 { bill.togglePerson(bill.people[index % people].id, inItem: item.id) }
            let paid = bill.people.reduce(Money.zero) { $0 + Money(bill.finalTotal(for: $1)) }
            XCTAssertEqual(paid, Money(bill.grandTotal), "\(people) people")
            XCTAssertNil(bill.settlementValidationMessage)
        }
    }

    func testTheReceiptComesOutOnceAndNeverGoesBack() {
        var last = ReceiptPrint(at: 0)
        XCTAssertEqual(last.fed, 0)
        XCTAssertEqual(last.settled, 0)
        for step in 1...260 {
            let now = ReceiptPrint(at: Double(step) / 100)
            XCTAssertGreaterThanOrEqual(now.fed, last.fed - 0.0001, "At \(step)")
            XCTAssertGreaterThanOrEqual(now.settled, last.settled)
            for value in [now.fed, now.settled, now.background, now.slot, now.bar, now.glow, now.stars, now.lean, now.tilt] {
                XCTAssertTrue((0...1).contains(value), "\(value) at \(step)")
            }
            if now.settled > 0 { XCTAssertEqual(now.fed, 1, "It is torn off when it is all out") }
            last = now
        }
        // The finished picture has nothing of the printer left.
        let done = ReceiptPrint(at: ReceiptPrint.done)
        XCTAssertEqual([done.fed, done.settled, done.background], [1, 1, 1])
        XCTAssertEqual([done.slot, done.bar, done.glow, done.stars, done.lean, done.tilt], [0, 0, 0, 0, 0, 0])
        XCTAssertLessThan(ReceiptPrint.sharing, ReceiptPrint.done)
    }

    @MainActor
    func testThePaperAloneIsTheSamePicture() throws {
        let bill = session(people: 2, prices: [16.50, 18])
        let data = bill.makeReceiptData()
        let whole = try XCTUnwrap(ReceiptImageExporter.image(data: data, scale: 2))
        let paper = try XCTUnwrap(ReceiptImageExporter.paper(data: data, scale: 2, accent: .teal))
        XCTAssertEqual(paper.image.size, whole.size)
        XCTAssertGreaterThan(paper.end, whole.size.height * 0.75)
        XCTAssertLessThan(paper.end, whole.size.height - ReceiptView.topMargin, "The line under the paper is not part of it")
    }

    func testAKeyboardWithoutAHeightIsNoKeyboard() {
        XCTAssertFalse(KeyboardVisibilityReader.isUp(in: CGRect(x: 0, y: 669, width: 951, height: 0)), "What iOS reports after a turn")
        XCTAssertTrue(KeyboardVisibilityReader.isUp(in: CGRect(x: 0, y: 633, width: 669, height: 318)))
        XCTAssertTrue(KeyboardVisibilityReader.isUp(in: nil))
    }

    /// Folding changes the layout inside, never the view that holds the bill:
    /// a new one would start with an empty bill. Each new view reports its
    /// receipt once when it appears.
    @MainActor
    func testFoldingKeepsTheViewThatHoldsTheBill() async throws {
        final class Phone: ObservableObject { @Published var posture = DevicePosture.compact; nonisolated deinit { } }
        struct Host: View {
            @ObservedObject var phone: Phone
            let isByItem: Bool
            let onReport: () -> Void
            var body: some View {
                Group {
                    if isByItem {
                        SplitBillBasketView(themeColor: .teal, resetTrigger: .constant(false), onUpdateReceiptData: { _ in onReport() })
                    } else {
                        SplitBillEvenlyView(themeColor: .teal, resetTrigger: .constant(false), onUpdateReceiptData: { _ in onReport() })
                    }
                }
                .environment(\.devicePosture, phone.posture)
            }
        }
        for isByItem in [false, true] {
            let phone = Phone()
            var reports = 0
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 951, height: 669))
            window.rootViewController = UIHostingController(rootView: Host(phone: phone, isByItem: isByItem) { reports += 1 })
            window.isHidden = false
            defer { window.isHidden = true }
            try await Task.sleep(for: .milliseconds(400))
            let atFirst = reports
            XCTAssertGreaterThan(atFirst, 0)
            for posture in [DevicePosture.openFlat, .tabletop, .compact, .openFlat] {
                phone.posture = posture
                try await Task.sleep(for: .milliseconds(250))
            }
            XCTAssertEqual(reports, atFirst, isByItem ? "By Item" : "Quick Split")
        }
    }
}
