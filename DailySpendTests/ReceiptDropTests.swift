import PDFKit
import UniformTypeIdentifiers
import XCTest
@testable import DailySpend

/// What another app drops is not to be trusted, and nothing of it is kept.
@MainActor
final class ReceiptDropTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("ReceiptDropTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: folder) }

    private func file(_ name: String, _ data: Data) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func picture(_ size: CGSize, _ color: UIColor = .white) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { color.setFill(); $0.fill(CGRect(origin: .zero, size: size)) }
    }

    private func pdf(pages: [UIColor], options: [String: Any] = [:]) -> Data {
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = options
        return UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 200, height: 600), format: format).pdfData { context in
            for color in pages {
                context.beginPage()
                color.setFill()
                context.fill(CGRect(x: 0, y: 0, width: 200, height: 300))
            }
        }
    }

    private func refusal(_ url: URL, isPDF: Bool = false) -> DroppedReceipt.Refusal? {
        if case .failure(let refusal) = DroppedReceipt(file: url, isPDF: isPDF).page { return refusal }
        return nil
    }

    private func color(_ page: ReceiptPage, x: Double, y: Double) throws -> [Int] {
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let width = Double(page.image.width), height = Double(page.image.height)
        context.draw(page.image, in: CGRect(x: -x * width, y: -(1 - y) * height, width: width, height: height))
        return pixel.prefix(3).map(Int.init)
    }

    func testAPictureIsReadLikeAPickedPhoto() throws {
        let sideways = UIImage(cgImage: try XCTUnwrap(picture(CGSize(width: 300, height: 100)).cgImage), scale: 1, orientation: .right)
        let page = try DroppedReceipt(file: file("a.jpg", XCTUnwrap(sideways.jpegData(compressionQuality: 0.9))), isPDF: false).page.get()
        XCTAssertEqual([page.image.width, page.image.height], [300, 100])
        XCTAssertEqual(page.orientation, .right)
    }

    func testOnlyTheFirstPageOfAPDFIsDrawnAndUpright() throws {
        let page = try DroppedReceipt(file: file("a.pdf", pdf(pages: [.red, .blue])), isPDF: true).page.get()
        XCTAssertEqual([page.image.width, page.image.height], [600, 1800])
        XCTAssertEqual(page.orientation, .up)
        XCTAssertEqual(try color(page, x: 0.5, y: 0.1), [255, 0, 0], "The top of the first page")
        XCTAssertEqual(try color(page, x: 0.5, y: 0.9), [255, 255, 255], "Paper where nothing is printed")
    }

    func testATurnedPDFPageIsUpright() throws {
        let document = try XCTUnwrap(PDFDocument(data: pdf(pages: [.red])))
        document.page(at: 0)?.rotation = 90
        let page = try DroppedReceipt.firstPage(ofPDF: XCTUnwrap(document.dataRepresentation()))
        XCTAssertEqual([page.image.width, page.image.height], [1800, 600])
        // Turned clockwise, the top is on the right.
        XCTAssertEqual(try color(page, x: 0.9, y: 0.5), [255, 0, 0])
        XCTAssertEqual(try color(page, x: 0.1, y: 0.5), [255, 255, 255])
    }

    func testAGiantPDFPageStaysAReasonablePicture() throws {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 14_000, height: 14_000)).pdfData { $0.beginPage() }
        let page = try DroppedReceipt.firstPage(ofPDF: data)
        XCTAssertLessThanOrEqual(max(page.image.width, page.image.height), 6000)
        XCTAssertLessThanOrEqual(page.image.width * page.image.height, DroppedReceipt.mostPixels)
    }

    func testTooLargeAFileIsNeverOpened() throws {
        // Not a picture at all: opening it would call it unreadable.
        let url = folder.appendingPathComponent("big.jpg")
        FileManager.default.createFile(atPath: url.path, contents: nil)
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(DroppedReceipt.largestFile) + 1)
        try handle.close()
        XCTAssertEqual(refusal(url), .tooLarge)
        XCTAssertEqual(refusal(url, isPDF: true), .tooLarge)
    }

    func testASmallFileThatUnfoldsIntoAHugePictureIsRefused() throws {
        let context = try XCTUnwrap(CGContext(data: nil, width: 9000, height: 9000, bitsPerComponent: 8, bytesPerRow: 9000,
                                              space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        let data = try XCTUnwrap(UIImage(cgImage: XCTUnwrap(context.makeImage())).pngData())
        XCTAssertLessThan(data.count, DroppedReceipt.largestFile)
        XCTAssertEqual(refusal(try file("bomb.png", data)), .tooLarge)
    }

    func testWhatIsNoPictureOrPDFIsRefused() throws {
        let text = try file("note.jpg", Data("Total 12.50".utf8))
        XCTAssertEqual(refusal(text), .unreadable)
        XCTAssertEqual(refusal(text, isPDF: true), .unreadable)
        XCTAssertEqual(refusal(try file("empty.png", Data())), .unreadable)
        XCTAssertEqual(refusal(folder), .unreadable, "A folder")
        XCTAssertEqual(refusal(folder.appendingPathComponent("gone.jpg")), .unreadable)
        XCTAssertEqual(refusal(try XCTUnwrap(URL(string: "https://example.com/a.jpg"))), .unreadable, "No address is ever followed")
        let half = try XCTUnwrap(picture(CGSize(width: 400, height: 400)).pngData())
        XCTAssertEqual(refusal(try file("cut.pdf", half), isPDF: true), .unreadable)
    }

    func testALockedPDFIsRefused() throws {
        let document = try XCTUnwrap(PDFDocument(data: pdf(pages: [.red])))
        let url = folder.appendingPathComponent("locked.pdf")
        XCTAssertTrue(document.write(to: url, withOptions: [.userPasswordOption: "secret", .ownerPasswordOption: "secret"]))
        XCTAssertEqual(refusal(url, isPDF: true), .unreadable)
    }

    // MARK: As iOS hands it over

    private func load(_ provider: NSItemProvider) async throws -> DroppedReceipt {
        try await withCheckedThrowingContinuation { done in
            _ = provider.loadTransferable(type: DroppedReceipt.self) { done.resume(with: $0) }
        }
    }

    func testPicturesAndPDFsAreTakenAndNothingElse() async throws {
        let jpeg = try file("a.jpg", XCTUnwrap(picture(CGSize(width: 30, height: 60)).jpegData(compressionQuality: 0.9)))
        let paper = try file("a.pdf", pdf(pages: [.red]))
        let photo = try await load(XCTUnwrap(NSItemProvider(contentsOf: jpeg)))
        XCTAssertEqual(try photo.page.get().image.height, 60)
        let page = try await load(XCTUnwrap(NSItemProvider(contentsOf: paper)))
        XCTAssertEqual(try page.page.get().image.height, 1800)
        XCTAssertTrue(FileManager.default.fileExists(atPath: jpeg.path), "The original stays where it is")

        for other in [NSItemProvider(object: "Total 12.50" as NSString), NSItemProvider(object: URL(string: "https://example.com/a.jpg")! as NSURL)] {
            do {
                _ = try await load(other)
                XCTFail("Took \(other)")
            } catch {}
        }
    }

    // MARK: In front of the list on Home

    private final class Event: UIEvent {
        nonisolated deinit { }
        private let kind: EventType
        init(_ kind: EventType) { self.kind = kind }
        override var type: EventType { kind }
    }

    func testTheLayerInFrontOfTheListTakesOnlyDrags() throws {
        let list = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 600)), layer = ReceiptDropView(frame: list.frame)
        list.addSubview(layer)
        let point = CGPoint(x: 150, y: 300)
        // iOS has no public name for the event of a drag.
        let drag = Event(try XCTUnwrap(UIEvent.EventType(rawValue: 9)))
        XCTAssertNil(layer.hitTest(point, with: drag), "Off until it is allowed")
        layer.isEnabled = true
        XCTAssertIdentical(layer.hitTest(point, with: drag), layer)
        XCTAssertNil(layer.hitTest(CGPoint(x: 400, y: 300), with: drag))
        for kind in [UIEvent.EventType.touches, .motion, .remoteControl, .presses, .scroll, .hover, .transform] {
            XCTAssertNil(layer.hitTest(point, with: Event(kind)), "\(kind.rawValue)")
        }
        XCTAssertNil(layer.hitTest(point, with: nil), "VoiceOver")
        XCTAssertIdentical(list.hitTest(point, with: Event(.touches)), list)
    }

    // MARK: Into the scan

    private struct Reader: ReceiptReading {
        let read: @Sendable ([ReceiptPage]) -> Void
        func read(_ pages: [ReceiptPage]) async throws -> ReceiptDraft {
            read(pages)
            return ReceiptDraft(source: .textRecognition)
        }
    }

    private func dropped(_ name: String = "a.png") throws -> DroppedReceipt {
        DroppedReceipt(file: try file(name, XCTUnwrap(picture(CGSize(width: 20, height: 40)).pngData())), isPDF: false)
    }

    func testADroppedReceiptIsReadForReview() async throws {
        let reading = expectation(description: "read"), found = expectation(description: "draft")
        let controller = ReceiptScanController(reader: Reader { XCTAssertEqual($0.first?.image.height, 40); reading.fulfill() }, showsPhoto: true)
        controller.onDraft = { _ in found.fulfill() }
        controller.read(dropped: [try dropped()])
        XCTAssertTrue(controller.isReading)
        XCTAssertFalse(controller.canRead, "One at a time")
        await fulfillment(of: [reading, found], timeout: 5)
        XCTAssertTrue(controller.photo.isEmpty, "The picture is gone")
        XCTAssertNil(controller.errorMessage)
    }

    func testARefusedDropSaysWhyAndReadsNothing() throws {
        let controller = ReceiptScanController(reader: Reader { _ in XCTFail("Read") }, showsPhoto: true)
        controller.read(dropped: [])
        XCTAssertNil(controller.errorMessage)
        controller.read(dropped: [DroppedReceipt(file: folder, isPDF: false)])
        XCTAssertEqual(controller.errorMessage, DroppedReceipt.Refusal.unreadable.message)
        XCTAssertFalse(controller.isReading)
        controller.errorMessage = nil
        controller.read(dropped: [try dropped("a.png"), try dropped("b.png")])
        XCTAssertEqual(controller.errorMessage, DroppedReceipt.Refusal.several.message)
        XCTAssertFalse(controller.isReading)
        // Its question is still open.
        XCTAssertFalse(controller.canRead)
    }
}
