import UIKit
import XCTest
@testable import DailySpend

/// What an open iPhone Duo shows while a receipt is read.
@MainActor
final class ReceiptReadingPageTests: XCTestCase {
    private let duration = ReceiptReadingStep.duration
    private let stages = [CGSize(width: 423, height: 430), CGSize(width: 350, height: 400), CGSize(width: 330, height: 250)]
    /// A card slip, a café, and two long restaurant receipts.
    private let heights: [CGFloat] = [0.8, 1.5, 2.9, 4.1]

    private func scene(_ time: TimeInterval, _ stage: CGSize, _ height: CGFloat, isStill: Bool = false) -> ReceiptReadingScene {
        ReceiptReadingScene(time: time, stage: stage, height: height, rows: [0.3, 0.38, 0.46, 0.54, 0.6].map { $0 * height }, total: 0.72 * height, isStill: isStill)
    }

    // MARK: - Time

    func testTheStoryWaitsUntilTheTextIsRecognized() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var clock = ReceiptReadingClock(start: start)
        XCTAssertEqual(clock.time(at: start + 1), 1, accuracy: 0.001)
        XCTAssertEqual(ReceiptReadingStep.at(clock.time(at: start + 3)), .reading, "Nothing to point at yet")
        clock.stopWaiting(at: start + 3)
        XCTAssertEqual(ReceiptReadingStep.at(clock.time(at: start + 3)), .reading)
        XCTAssertEqual(ReceiptReadingStep.at(clock.time(at: start + 3.1)), .items, "It goes on from there")
        clock.stopWaiting(at: start + 9)
        XCTAssertEqual(clock.time(at: start + 9), clock.time(at: start + 3) + 6, accuracy: 0.001, "Once is enough")
    }

    func testAQuickRecognitionChangesNothing() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var clock = ReceiptReadingClock(start: start)
        clock.stopWaiting(at: start + 0.6)
        XCTAssertEqual(clock.time(at: start + 2), 2, accuracy: 0.001)
    }

    func testAPhotoWithoutTextDoesNotHoldItUp() {
        let start = Date(timeIntervalSinceReferenceDate: 0), clock = ReceiptReadingClock(start: start)
        XCTAssertEqual(ReceiptReadingStep.at(clock.time(at: start + ReceiptReadingClock.longestWait + 0.1)), .items)
        var last = -1.0
        for tick in 0..<600 {
            let time = clock.time(at: start + Double(tick) / 60)
            XCTAssertGreaterThanOrEqual(time, last, "Never back")
            last = time
        }
    }

    // MARK: - The scene

    func testThePaperNeverJumpsAndNeverLeavesAGap() {
        for stage in stages {
            for height in heights {
                let edge = stage.height * ReceiptReadingScene.margin
                var last = scene(0, stage, height)
                for frame in 1..<600 {
                    let now = scene(Double(frame) / 60, stage, height), length = now.width * height
                    XCTAssertLessThan(abs(now.top - last.top), 45, "\(height) at \(frame)")
                    XCTAssertLessThan(abs(now.width - last.width), 15, "\(height) at \(frame)")
                    if length > stage.height - 2 * edge + 0.5 {
                        XCTAssertLessThanOrEqual(now.top, edge + 0.01)
                        XCTAssertGreaterThanOrEqual(now.top + length, stage.height - edge - 0.01)
                    } else {
                        XCTAssertEqual(now.top + length / 2, stage.height / 2, accuracy: 0.3, "In the middle")
                    }
                    last = now
                }
            }
        }
    }

    func testTheGlassAndTheTotalAreInSight() {
        for stage in stages {
            for height in heights {
                for time in stride(from: duration + 0.3, to: 2 * duration, by: 0.05) {
                    let now = scene(time, stage, height), y = now.top + now.glass.y * now.width
                    XCTAssertTrue((0...stage.height - min(95, stage.height * 0.39)).contains(y), "The glass and its handle at \(y), \(time)")
                    XCTAssertTrue((0.2...0.8).contains(now.glass.x))
                }
                let now = scene(2 * duration + 0.8, stage, height), y = now.top + 0.72 * height * now.width
                XCTAssertTrue((stage.height * 0.1...stage.height * 0.9).contains(y), "The total at \(y)")
            }
        }
    }

    func testAtTheEndAllOfItIsInSightAndEveryLineIsTicked() {
        for stage in stages {
            for height in heights {
                let now = scene(3 * duration + 1, stage, height)
                XCTAssertGreaterThanOrEqual(now.top, 0)
                XCTAssertLessThanOrEqual(now.top + now.width * height, stage.height)
                XCTAssertEqual(scene(3 * duration + 2.6, stage, height).ticked, 6, accuracy: 0.01, "Five dishes and the total")
                let still = scene(3.6 * duration, stage, height, isStill: true)
                XCTAssertEqual([still.ticked, still.ticks], [6, 1])
            }
        }
    }

    func testTicksNeverRunIntoEachOther() {
        XCTAssertEqual(ReceiptReadingStage.spread([10, 40, 70]), [10, 40, 70], "Each beside its line")
        let dense = ReceiptReadingStage.spread((0..<12).map { 100 + 5 * CGFloat($0) })
        XCTAssertEqual(dense.first, 100)
        XCTAssertEqual(dense.last, 155)
        XCTAssertTrue(zip(dense, dense.dropFirst()).allSatisfy { $1 - $0 >= 13 }, "\(dense)")
        XCTAssertEqual(ReceiptReadingStage.spread([5]), [5])
        XCTAssertEqual(ReceiptReadingStage.spread([]), [])
    }

    // MARK: - Places

    private func page(_ rows: [[String]], size: CGSize = CGSize(width: 1000, height: 2000)) throws -> ReceiptReader.RecognizedPage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = try XCTUnwrap(UIGraphicsImageRenderer(size: size, format: format).image { UIColor.white.setFill(); $0.fill(CGRect(origin: .zero, size: size)) }.cgImage)
        var lines: [ReceiptAmountParser.Line] = []
        for (index, row) in rows.enumerated() {
            for (column, text) in row.enumerated() {
                lines.append(.init(text: text, boundingBox: CGRect(x: column == 0 ? 0.1 : 0.8, y: 0.95 - 0.05 * CGFloat(index), width: column == 0 ? 0.4 : 0.1, height: 0.02)))
            }
        }
        return ReceiptReader.RecognizedPage(page: ReceiptPage(image: image, orientation: .up), lines: lines, angle: 0)
    }

    func testItPointsAtTheDishesAndTheTotal() async throws {
        let page = try page([["LANTERN PAVILION"], ["Table 4", "Guests 2"], ["Cold Noodles", "9.50"], ["Plum Soda", "6.00"], ["Subtotal", "15.50"], ["Tax", "1.38"], ["Total", "16.88"], ["Visa", "16.88"]])
        let places = ReceiptReadingPlaces([page]), made = await ReceiptSheet.make(of: [page.page]), sheet = try XCTUnwrap(made)
        let items = places.items.compactMap(sheet.place)
        XCTAssertEqual(items.count, 2)
        XCTAssertEqual(sheet.height, 2)
        // The third and fourth rows, from the top, on paper that is 1 wide.
        XCTAssertEqual(items.map { Double($0.frame.midY) }, [0.28, 0.38].map { $0 + 0 }, accuracy: 0.01)
        XCTAssertEqual(Double(try XCTUnwrap(places.total.flatMap(sheet.place)).frame.midY), 0.68, accuracy: 0.01)
        XCTAssertEqual(ReceiptReadingPlaces([]), ReceiptReadingPlaces())
    }

    func testTheDishesOfALongReceiptGoOnOverTwoPhotos() async throws {
        let one = try page([["Cold Noodles", "9.50"], ["Plum Soda", "6.00"]]), two = try page([["Fried Rice", "12.00"], ["Total", "27.50"], ["Visa", "27.50"]])
        let places = ReceiptReadingPlaces([one, two])
        XCTAssertEqual(places.items.map(\.page), [0, 0, 1])
        XCTAssertEqual(places.total?.page, 1)
        let made = await ReceiptSheet.make(of: [one.page, two.page]), sheet = try XCTUnwrap(made)
        XCTAssertEqual(sheet.height, 4)
        XCTAssertGreaterThan(try XCTUnwrap(places.total.flatMap(sheet.place)).frame.midY, 2)
    }

    /// The name of a row and its price are not at the same height on paper that
    /// is curled. Every row leans by itself.
    func testEachRowLeansAsItIsPrinted() throws {
        let photo = try page([["Total", "1.00"]]).page
        func line(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat) -> ReceiptAmountParser.Line { .init(text: text, boundingBox: CGRect(x: x, y: y, width: width, height: 0.02)) }
        let lines = [line("Cold Noodles", x: 0.1, y: 0.8, width: 0.4), line("9.50", x: 0.8, y: 0.795, width: 0.1), line("Plum Soda", x: 0.1, y: 0.7, width: 0.4), line("6.00", x: 0.8, y: 0.705, width: 0.1),
                     line("Total", x: 0.1, y: 0.5, width: 0.2), line("15.50", x: 0.8, y: 0.5, width: 0.1)]
        let places = ReceiptReadingPlaces([.init(page: photo, lines: lines, angle: 0)])
        // 10 of 2,000 pixels lower after 550 of 1,000, and as much higher.
        XCTAssertEqual(places.items.map { Double($0.angle) }, [10.0 / 550, -10.0 / 550], accuracy: 0.0005)
        XCTAssertEqual(places.items.map { Double($0.frame.height) }, [40, 40], accuracy: 0.5)
        XCTAssertEqual(places.total?.angle ?? 1, 0, accuracy: 0.0001)
        let leaning = ReceiptReadingPlaces([.init(page: photo, lines: lines, angle: 0.05)])
        XCTAssertEqual(leaning.total?.angle ?? 1, -0.05, accuracy: 0.0001, "With the whole photo")
    }

    func testTheSheetIsSmallEnoughToDraw() async throws {
        let long = try page([["Plum Soda", "6.00"]], size: CGSize(width: 2000, height: 12_000)).page
        let made = await ReceiptSheet.make(of: [long, long]), picture = try XCTUnwrap(made).picture
        XCTAssertLessThanOrEqual(max(picture.size.width, picture.size.height), 8_001)
        XCTAssertEqual(picture.size.height / picture.size.width, 12, accuracy: 0.02)
        let nothing = await ReceiptSheet.make(of: [])
        XCTAssertNil(nothing)
    }

    // MARK: - The controller

    private struct Reader: ReceiptReading {
        /// It reads until this says so: how fast it goes depends on the Mac.
        let end: AsyncStream<Void>
        func read(_ pages: [ReceiptPage]) async throws -> ReceiptDraft { ReceiptDraft(total: Money(minorUnits: 100), source: .textRecognition) }
        func read(_ pages: [ReceiptPage], onRecognized: @escaping @Sendable (ReceiptReadingPlaces) -> Void) async throws -> ReceiptDraft {
            onRecognized(ReceiptReadingPlaces(items: [ReceiptPlace(page: 0, frame: .zero, angle: 0)]))
            for await _ in end { break }
            try Task.checkCancellation()
            return try await read(pages)
        }
    }

    func testThePlacesComeWhileReadingAndGoWithIt() async throws {
        let (end, ending) = AsyncStream.makeStream(of: Void.self)
        let scan = ReceiptScanController(reader: Reader(end: end), showsPhoto: true)
        scan.read([try page([["Total", "1.00"]]).page])
        XCTAssertNil(scan.places)
        for _ in 0..<1_200 where scan.places == nil { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertTrue(scan.isReading)
        XCTAssertEqual(scan.places?.items.count, 1)
        ending.yield()
        for _ in 0..<1_200 where scan.isReading { try await Task.sleep(for: .milliseconds(25)) }
        XCTAssertFalse(scan.isReading)
        XCTAssertNil(scan.places)
        // Only iPhone Duo shows them.
        let other = ReceiptScanController(reader: Reader(end: AsyncStream { _ in }))
        other.read([try page([["Total", "1.00"]]).page])
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertNil(other.places)
        other.cancel()
    }

    func testACancelledReadingLeavesNoPlacesBehind() async throws {
        let scan = ReceiptScanController(reader: Reader(end: AsyncStream { _ in }), showsPhoto: true)
        scan.read([try page([["Total", "1.00"]]).page])
        scan.cancel()
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertNil(scan.places)
    }
}

private func XCTAssertEqual(_ values: [Double], _ others: [Double], accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(values.count, others.count, file: file, line: line)
    for (value, other) in zip(values, others) { XCTAssertEqual(value, other, accuracy: accuracy, file: file, line: line) }
}
