import XCTest
@testable import DailySpend

/// In iOS 18 to 26.3, Swift's own deinit for a class of the main actor stops the
/// app when the object is released while a task-local value is set and no task
/// runs ("pointer being freed was not allocated"). Apple's frameworks can set
/// such a value around the app's code. Classes with an empty `nonisolated
/// deinit` don't go that way.
@MainActor
final class MainActorClassTests: XCTestCase {
    private enum Somewhere { @TaskLocal static var isSet = false }

    /// On the iOS versions above, this stops the app if one of them lacks it.
    func testTheyCanBeReleasedWhileATaskLocalValueIsSet() {
        weak var last: AnyObject?
        Somewhere.$isSet.withValue(true) {
            let make: [() -> AnyObject] = [
                { ReceiptScanController() }, { ExpenseFormLink() }, { TypedNumbers() }, { DuoOpeningMotion() }, { QuickEntryCategoryHelper() },
                { ReceiptDropView() }, { ReceiptPhotoScrollView() },
                { ReceiptScannerView.Coordinator(ReceiptScannerView(onCapture: { _ in }, onCancel: { }, onError: { _ in })) }
            ]
            for one in make {
                autoreleasepool {
                    let object = one()
                    last = object
                    XCTAssertNotNil(last)
                }
                XCTAssertNil(last, "Nothing else holds it")
            }
        }
    }

    /// Every class of the app is `nonisolated`, a model of SwiftData, or has a
    /// deinit of its own.
    func testNoClassIsForgotten() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let words = try NSRegularExpression(pattern: #"^[ \t]*((?:@\w+(?:\([^)]*\))?\s+|private |fileprivate |public |final |nonisolated )*)class (\w+)[^{\n]*\{"#, options: .anchorsMatchLines)
        var found = 0
        for folder in ["DailySpend", "DailySpendWidget"] {
            let files = try FileManager.default.contentsOfDirectory(at: root.appending(path: folder), includingPropertiesForKeys: nil).filter { $0.pathExtension == "swift" }
            XCTAssertFalse(files.isEmpty)
            for file in files {
                let source = try String(contentsOf: file, encoding: .utf8) as NSString
                for match in words.matches(in: source as String, range: NSRange(location: 0, length: source.length)) {
                    found += 1
                    let before = source.substring(with: match.range(at: 1)), name = source.substring(with: match.range(at: 2))
                    if before.contains("nonisolated") || before.contains("@Model") { continue }
                    let start = NSMaxRange(match.range), beginning = source.substring(with: NSRange(location: start, length: min(700, source.length - start)))
                    XCTAssertTrue(beginning.contains("nonisolated deinit"), "\(name) in \(file.lastPathComponent) needs `nonisolated deinit { }`")
                }
            }
        }
        XCTAssertGreaterThan(found, 12, "The search still finds classes")
    }
}
