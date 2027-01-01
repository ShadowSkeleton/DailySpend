import SwiftUI
import XCTest
@testable import DailySpend

/// A long bill once came out as a black picture: it was taller than the
/// graphics chip of an iPhone can hold.
@MainActor
final class ReceiptExportTests: XCTestCase {
    private func bill(people: Int, dishes: Int) -> SplitSession {
        let session = SplitSession()
        session.people[0].name = "Alex"
        for name in ["Jamie", "Sam", "Taylor", "Jordan", "Casey", "Riley", "Morgan", "Quinn", "Avery"].prefix(people - 1) {
            session.addPerson(name: name)
        }
        let names = ["Sesame Cold Noodles 麻酱凉面", "A Bowl of Steamed Brown Rice 一碗糙米饭", "Stir-Fried Cauliflower with Smoked Pork 熏肉炒花菜"]
        for index in 0..<dishes { session.addSharedItem(name: names[index % names.count], price: Double(11 + index)) }
        session.taxAmount = 21.48
        session.tipSelection = 20
        return session
    }

    /// Goes through the picture row by row. Each has paper or background in
    /// it, which is light, and somewhere there is ink.
    private func checkPixels(_ picture: CGImage, _ what: String) throws {
        let gray = try XCTUnwrap(CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8, bytesPerRow: picture.width,
                                           space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        gray.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        let values = UnsafeBufferPointer(start: try XCTUnwrap(gray.data).assumingMemoryBound(to: UInt8.self), count: picture.width * picture.height)
        var darkRows = 0, darkest = UInt8.max
        for row in stride(from: 0, to: picture.height, by: 5) {
            var lightest = UInt8.min
            for column in stride(from: 0, to: picture.width, by: 7) {
                let value = values[row * picture.width + column]
                lightest = max(lightest, value)
                darkest = min(darkest, value)
            }
            if lightest < 200 { darkRows += 1 }
        }
        XCTAssertEqual(darkRows, 0, "\(what): light from top to bottom")
        XCTAssertLessThan(darkest, 90, "\(what): with something on it")
    }

    private func check(_ image: UIImage, _ what: String) throws {
        let picture = try XCTUnwrap(image.cgImage, what)
        XCTAssertLessThanOrEqual(max(picture.width, picture.height), 16_384, "\(what): no iPhone can show more")
        XCTAssertLessThanOrEqual(picture.width * picture.height, 24_100_000, what)
        XCTAssertEqual(picture.bitsPerComponent, 8, "\(what): every app opens this")
        try checkPixels(picture, what)
    }

    func testALongBillIsNeverABlackPicture() throws {
        for (people, dishes) in [(5, 14), (6, 16), (10, 30), (1, 200)] {
            let what = "\(people) people, \(dishes) dishes"
            let data = bill(people: people, dishes: dishes).makeReceiptData()
            let image = try XCTUnwrap(ReceiptImageExporter.image(data: data, scale: 3), what)
            try check(image, what)
            // What is small on the receipt is 11 points high.
            XCTAssertGreaterThan(image.scale, 1.4, "\(what): still readable")
            // The apps it is shared to get one of these.
            for copy in [image.pngData(), image.jpegData(compressionQuality: 0.8)] {
                let shared = try XCTUnwrap(copy.flatMap(UIImage.init(data:))?.cgImage, what)
                XCTAssertEqual(shared.height, image.cgImage?.height, what)
                try checkPixels(shared, "\(what), shared")
            }
        }
    }

    func testAnOrdinaryBillKeepsItsSizeAndOneColumn() throws {
        let data = bill(people: 4, dishes: 9).makeReceiptData()
        for scale: CGFloat in [2, 3] {
            let image = try XCTUnwrap(ReceiptImageExporter.image(data: data, scale: scale))
            XCTAssertEqual(image.scale, scale)
            XCTAssertEqual(image.size.width, 375)
            try check(image, "At \(scale)")
        }
    }

    func testOnlyAVeryLongBillHasPeopleSideBySide() throws {
        XCTAssertEqual(bill(people: 5, dishes: 14).makeReceiptData().peopleCount, 5)
        let long = try XCTUnwrap(ReceiptImageExporter.image(data: bill(people: 5, dishes: 14).makeReceiptData(), scale: 3))
        XCTAssertEqual(long.size.width, 375, accuracy: 1)
        XCTAssertGreaterThan(long.scale, 2)
        let longer = try XCTUnwrap(ReceiptImageExporter.image(data: bill(people: 6, dishes: 16).makeReceiptData(), scale: 3))
        XCTAssertEqual(longer.size.width, 750, accuracy: 1)
    }

    func testNobodyIsLeftOutOfTheColumns() {
        let heights: [CGFloat] = [100, 40, 60, 30, 80]
        for count in 1...4 {
            let frames = ReceiptColumns(count: count, spacing: 10).frames(width: 430) { _ in heights }
            XCTAssertEqual(frames.map(\.height), heights)
            XCTAssertEqual(Set(frames.map(\.minX)).count, count)
            for (index, frame) in frames.enumerated() {
                XCTAssertTrue(frame.minX >= 0 && frame.maxX <= 430.01)
                XCTAssertFalse(frames[..<index].contains { $0.intersects(frame) }, "Cards never cover each other")
            }
        }
        XCTAssertEqual(ReceiptColumns(count: 1, spacing: 10).frames(width: 300) { _ in heights }.map(\.minY), [0, 110, 160, 230, 270])
    }

    /// The printing on an open iPhone Duo lays the paper over the picture.
    func testThePaperOfALongBillMatchesItsPicture() throws {
        let data = bill(people: 5, dishes: 14).makeReceiptData()
        let whole = try XCTUnwrap(ReceiptImageExporter.image(data: data, scale: 3))
        let paper = try XCTUnwrap(ReceiptImageExporter.paper(data: data, scale: 3, accent: .teal))
        XCTAssertEqual(paper.image.size, whole.size)
        XCTAssertLessThan(paper.end, whole.size.height - ReceiptView.topMargin)
        XCTAssertGreaterThan(paper.end, whole.size.height * 0.95)
    }

    func testADraggedReceiptOfALongBillIsAPicture() throws {
        let session = bill(people: 2, dishes: 200)
        let png = try DraggedReceipt(data: session.makeReceiptData(for: session.people[0]), themeColor: .teal, scale: 3).png()
        try check(try XCTUnwrap(UIImage(data: png)), "One person's part")
    }
}
