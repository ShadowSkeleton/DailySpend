import XCTest
@testable import DailySpend

final class ReceiptReadingStepTests: XCTestCase {
    private let duration = ReceiptReadingStep.duration

    func testTheStepsComeInOrderAndTheLastOneStays() {
        let middles = (0..<4).map { ReceiptReadingStep.at((Double($0) + 0.5) * duration) }
        XCTAssertEqual(middles, [.reading, .items, .total, .math])
        XCTAssertEqual(ReceiptReadingStep.at(-1), .reading, "A clock that is a little behind")
        XCTAssertEqual(ReceiptReadingStep.at(60), .math, "A long receipt")
    }

    /// The picture shows the same step as the words under it.
    func testThePictureShowsTheStepOfTheWords() {
        for time in stride(from: 0.0, through: 12, by: 0.05) {
            let presences = ReceiptReadingStep.allCases.map { $0.presence(at: time) }
            XCTAssertTrue(presences.allSatisfy { (0...1).contains($0) }, "\(time)")
            let sinceChange = time - Double(ReceiptReadingStep.at(time).rawValue) * duration
            guard sinceChange > 0.31 else { continue }
            XCTAssertEqual(presences[ReceiptReadingStep.at(time).rawValue], 1, accuracy: 0.001, "\(time)")
            XCTAssertEqual(presences.reduce(0, +), 1, accuracy: 0.001, "Only that one at \(time)")
        }
    }
}
