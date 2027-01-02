import UIKit
import XCTest
@testable import DailySpend

/// The receipt without the table it lies on, for the pages of an open iPhone
/// Duo.
@MainActor
final class ReceiptCutoutTests: XCTestCase {
    private let wood = UIColor(red: 0.2, green: 0.17, blue: 0.15, alpha: 1)

    /// A table with sheets of paper on it. Each has lines of print, and a red
    /// bar at the same place.
    private func photo(size: CGSize = CGSize(width: 1500, height: 2000), papers: [(frame: CGRect, angle: CGFloat)]) throws -> CGImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return try XCTUnwrap(UIGraphicsImageRenderer(size: size, format: format).image { context in
            wood.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            for (frame, angle) in papers {
                context.cgContext.saveGState()
                context.cgContext.translateBy(x: frame.midX, y: frame.midY)
                context.cgContext.rotate(by: angle)
                context.cgContext.translateBy(x: -frame.width / 2, y: -frame.height / 2)
                UIColor(red: 0.93, green: 0.9, blue: 0.84, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: frame.size))
                UIColor.darkGray.setFill()
                for line in stride(from: 0.06, to: 0.94, by: 0.04) {
                    context.fill(CGRect(x: frame.width * 0.1, y: frame.height * line, width: frame.width * 0.45, height: frame.height * 0.012))
                    context.fill(CGRect(x: frame.width * 0.75, y: frame.height * line, width: frame.width * 0.15, height: frame.height * 0.012))
                }
                UIColor.red.setFill()
                context.fill(bar(in: frame.size))
                context.cgContext.restoreGState()
            }
        }.cgImage)
    }

    private func bar(in paper: CGSize) -> CGRect { CGRect(x: paper.width * 0.1, y: paper.height * 0.7, width: paper.width * 0.8, height: paper.height * 0.03) }

    /// Where the bar is in the photo.
    private func bar(on paper: CGRect, angle: CGFloat) -> ReceiptPlace {
        let bar = bar(in: paper.size), x = bar.midX - paper.width / 2, y = bar.midY - paper.height / 2
        let middle = CGPoint(x: paper.midX + x * cos(angle) - y * sin(angle), y: paper.midY + x * sin(angle) + y * cos(angle))
        return ReceiptPlace(page: 0, frame: CGRect(x: middle.x - bar.width / 2, y: middle.y - bar.height / 2, width: bar.width, height: bar.height), angle: angle)
    }

    private struct Pixels {
        let image: CGImage
        private let data: [UInt8]

        init(_ picture: UIImage) throws {
            image = try XCTUnwrap(picture.cgImage)
            var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
            let context = try XCTUnwrap(CGContext(data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            self.data = data
        }

        /// Red, green, blue, and alpha, at parts of the width and height.
        func at(_ x: CGFloat, _ y: CGFloat) -> [Int] {
            let column = min(max(Int(x * CGFloat(image.width)), 0), image.width - 1), row = min(max(Int(y * CGFloat(image.height)), 0), image.height - 1)
            return (0..<4).map { Int(data[(row * image.width + column) * 4 + $0]) }
        }

        /// How much of it is dark and not clear.
        func dark(inRows rows: ClosedRange<CGFloat>, columns: ClosedRange<CGFloat>) -> Int {
            var count = 0
            for y in stride(from: rows.lowerBound, through: rows.upperBound, by: 0.002) {
                for x in stride(from: columns.lowerBound, through: columns.upperBound, by: 0.002) {
                    let pixel = at(x, y)
                    if pixel[3] > 200, pixel[0] < 110 { count += 1 }
                }
            }
            return count
        }
    }

    /// In the simulator iOS can't find paper, and so these tests do: what is
    /// bright, and between it, is paper.
    private nonisolated static func bright(in picture: CGImage) -> PaperFinding? {
        let columns = 144, rows = 256, width = picture.width, height = picture.height
        var pixels = [UInt8](repeating: 0, count: width * height)
        guard let context = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: width, height: height))
        var inside = [Bool](repeating: false, count: width * height), ends: [CGPoint] = []
        for y in 0..<height {
            let row = pixels[(y * width)..<((y + 1) * width)]
            guard let first = row.firstIndex(where: { $0 > 150 }), let last = row.lastIndex(where: { $0 > 150 }) else { continue }
            for index in first...last { inside[index] = true }
            ends += [CGPoint(x: first - y * width, y: height - y), CGPoint(x: last - y * width + 1, y: height - y)]
        }
        guard !ends.isEmpty else { return nil }
        // Of 16 points of a cell, how many are on the paper.
        let cells = (0..<(rows * columns)).map { cell in
            let hits = (0..<16).count { part in
                let x = (CGFloat(cell % columns) + (CGFloat(part % 4) + 0.5) / 4) / CGFloat(columns), y = (CGFloat(cell / columns) + (CGFloat(part / 4) + 0.5) / 4) / CGFloat(rows)
                return inside[Int(y * CGFloat(height)) * width + Int(x * CGFloat(width))]
            }
            return UInt8(hits * 255 / 16)
        }
        func far(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            let end = ends.max { $0.x * x + $0.y * y < $1.x * x + $1.y * y } ?? .zero
            return CGPoint(x: end.x / CGFloat(width), y: end.y / CGFloat(height))
        }
        return PaperFinding(corners: [far(-1, -1), far(1, -1), far(-1, 1), far(1, 1)], cells: cells, columns: columns)
    }

    private func sheet(_ photo: CGImage, orientation: CGImagePropertyOrientation = .up, finder: @escaping ReceiptCutout.Finder = { ReceiptCutoutTests.bright(in: $0) }) async throws -> ReceiptSheet {
        let made = await ReceiptSheet.make(of: [ReceiptPage(image: photo, orientation: orientation)], finder: finder)
        return try XCTUnwrap(made)
    }

    func testTheTableIsGoneAndRowsAreWhereTheyWere() async throws {
        let paper = CGRect(x: 420, y: 200, width: 660, height: 1560)
        for angle in [0, 0.06, -0.12, 0.3] as [CGFloat] {
            let sheet = try await sheet(photo(papers: [(paper, angle)]))
            XCTAssertTrue(sheet.isCut, "\(angle)")
            // As wide as the paper, not as the photo.
            XCTAssertEqual(sheet.height, paper.height / paper.width, accuracy: 0.08, "\(angle)")
            let pixels = try Pixels(sheet.picture)
            XCTAssertEqual(pixels.dark(inRows: 0...1, columns: 0...0.05), 0, "Table on the left at \(angle)")
            XCTAssertEqual(pixels.dark(inRows: 0...1, columns: 0.95...1), 0, "Table on the right at \(angle)")
            XCTAssertEqual(pixels.dark(inRows: 0...0.03, columns: 0...1), 0, "Table above at \(angle)")
            XCTAssertEqual(pixels.dark(inRows: 0.97...1, columns: 0...1), 0, "Table below at \(angle)")
            // The bar is under its place, and level.
            let bar = try XCTUnwrap(sheet.place(bar(on: paper, angle: angle)))
            XCTAssertEqual(bar.angle, 0, accuracy: 0.012, "\(angle)")
            XCTAssertEqual(bar.frame.width, 0.8, accuracy: 0.03)
            for x in [0.03, 0.5, 0.97] as [CGFloat] {
                let pixel = pixels.at(bar.frame.minX + bar.frame.width * x, bar.frame.midY / sheet.height)
                XCTAssertTrue(pixel[0] > 180 && pixel[1] < 120, "\(pixel) at \(x), \(angle)")
            }
            XCTAssertTrue(sheet.has([self.bar(on: paper, angle: angle)]))
        }
    }

    /// Photos are often stored on their side.
    func testASidewaysPhoto() async throws {
        let paper = CGRect(x: 420, y: 200, width: 660, height: 1560), upright = try photo(papers: [(paper, 0)])
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // Turned left, so that it is upright once it is turned right.
        let stored = UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 1500), format: format).image { context in
            context.cgContext.translateBy(x: 0, y: 1500)
            context.cgContext.rotate(by: -.pi / 2)
            UIImage(cgImage: upright).draw(at: .zero)
        }
        let sheet = try await sheet(XCTUnwrap(stored.cgImage), orientation: .right)
        XCTAssertTrue(sheet.isCut)
        XCTAssertEqual(sheet.height, paper.height / paper.width, accuracy: 0.08)
        let bar = try XCTUnwrap(sheet.place(bar(on: paper, angle: 0))), pixel = try Pixels(sheet.picture).at(0.5, bar.frame.midY / sheet.height)
        XCTAssertTrue(pixel[0] > 180 && pixel[1] < 120, "\(pixel)")
    }

    func testSmallPaperOnALargeTable() async throws {
        let paper = CGRect(x: 1400, y: 1100, width: 560, height: 1300)
        let sheet = try await sheet(photo(size: CGSize(width: 3000, height: 4000), papers: [(paper, 0.05)]))
        XCTAssertTrue(sheet.isCut)
        XCTAssertEqual(sheet.picture.size.width, 560, accuracy: 30, "No larger than it is in the photo")
        XCTAssertEqual(try Pixels(sheet.picture).dark(inRows: 0...1, columns: 0...0.05), 0)
    }

    /// One sheet, or the whole photo: never half of what is read.
    func testWhereNoSinglePaperIsSureThePhotoStaysWhole() async throws {
        func finding(_ corners: [CGPoint], paper: [CGRect]) -> PaperFinding {
            PaperFinding(corners: corners, cells: (0..<(144 * 256)).map { cell in
                let middle = CGPoint(x: (CGFloat(cell % 144) + 0.5) / 144, y: 1 - (CGFloat(cell / 144) + 0.5) / 256)
                return paper.contains { $0.contains(middle) } ? 255 : 0
            }, columns: 144)
        }
        func corners(_ paper: CGRect) -> [CGPoint] { [paper.minY, paper.maxY].flatMap { y in [paper.minX, paper.maxX].map { CGPoint(x: $0, y: y) } } }
        let one = CGRect(x: 0.06, y: 0.1, width: 0.4, height: 0.8), other = CGRect(x: 0.55, y: 0.1, width: 0.4, height: 0.8)
        let photo = try photo(papers: [(CGRect(x: 90, y: 200, width: 600, height: 1600), 0), (CGRect(x: 825, y: 200, width: 600, height: 1600), 0)])
        let sure = finding(corners(one), paper: [one]), isSure = try await sheet(photo, finder: { _ in sure })
        XCTAssertTrue(isSure.isCut, "Otherwise this test says nothing")
        // iOS points at one of two receipts, at paper with a hole, at one with
        // an end that leans too much, and at none.
        let hole = [CGRect(x: 0.06, y: 0.1, width: 0.4, height: 0.5), CGRect(x: 0.06, y: 0.7, width: 0.4, height: 0.2)]
        let leaning = [CGPoint(x: 0.06, y: 0.1), CGPoint(x: 0.46, y: 0.1), CGPoint(x: 0.06, y: 0.9), CGPoint(x: 0.46, y: 0.7)]
        let unsure: [(String, PaperFinding?)] = [("Two", finding(corners(one), paper: [one, other])), ("A hole", finding(corners(one), paper: hole)),
                                                 ("Leaning", finding(leaning, paper: [one])), ("None", nil), ("Empty", finding(corners(one), paper: [])),
                                                 ("A point", finding([.zero, .zero, .zero, .zero], paper: [one]))]
        for (name, finding) in unsure {
            let sheet = try await sheet(photo, finder: { _ in finding })
            XCTAssertFalse(sheet.isCut, name)
            XCTAssertEqual(sheet.height, 2000.0 / 1500, accuracy: 0.01, name)
            let place = try XCTUnwrap(sheet.place(ReceiptPlace(page: 0, frame: CGRect(x: 150, y: 300, width: 300, height: 30), angle: 0.1)))
            XCTAssertEqual(place.frame.minX, 0.1, accuracy: 0.002, name)
            XCTAssertEqual(place.frame.minY, 0.2, accuracy: 0.002, name)
            XCTAssertEqual(place.angle, 0.1, accuracy: 0.002, name)
        }
    }

    private struct Reader: ReceiptReading {
        let rows: [ReceiptPlace]
        func read(_ pages: [ReceiptPage]) async throws -> ReceiptDraft { ReceiptDraft(total: Money(minorUnits: 100), source: .textRecognition) }
        func read(_ pages: [ReceiptPage], onRecognized: @escaping @Sendable (ReceiptReadingPlaces) -> Void) async throws -> ReceiptDraft {
            onRecognized(ReceiptReadingPlaces(items: rows))
            // Until it is cancelled: how fast the picture is depends on the Mac.
            try await Task.sleep(for: .seconds(120))
            return try await read(pages)
        }
    }

    /// With two receipts in one photo, iOS can point at the one that isn't read.
    func testWhatIsReadIsAlwaysInSight() async throws {
        let paper = CGRect(x: 420, y: 200, width: 660, height: 1560), page = ReceiptPage(image: try photo(papers: [(paper, 0)]), orientation: .up)
        for (rows, isCut) in [([bar(on: paper, angle: 0)], true), ([ReceiptPlace(page: 0, frame: CGRect(x: 1200, y: 900, width: 250, height: 30), angle: 0)], false)] {
            let scan = ReceiptScanController(reader: Reader(rows: rows), showsPhoto: true, finder: { Self.bright(in: $0) })
            scan.read([page])
            XCTAssertNil(scan.sheet)
            for _ in 0..<1_200 where scan.sheet?.isCut != isCut { try await Task.sleep(for: .milliseconds(25)) }
            XCTAssertTrue(scan.isReading)
            XCTAssertEqual(scan.sheet?.isCut, isCut)
            scan.cancel()
            XCTAssertNil(scan.sheet)
        }
    }

    /// Nothing is kept on phones without a page for it.
    func testOnlyIPhoneDuoCutsAnythingOut() async throws {
        let page = ReceiptPage(image: try photo(papers: [(CGRect(x: 420, y: 200, width: 660, height: 1560), 0)]), orientation: .up)
        let scan = ReceiptScanController(reader: Reader(rows: []), finder: { _ in XCTFail("Looked"); return nil })
        scan.read([page])
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertNil(scan.sheet)
        scan.cancel()
    }

    /// The marks go to the same rows as on the photo they were read from.
    func testSampleReceipts() async throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(path: "docs/test-receipts")
        for name in ["01-restaurant-suggested-tip", "31-wrapped-names-per-serving"] {
            let photo = try XCTUnwrap(UIImage(contentsOfFile: folder.appending(path: "\(name).jpg").path)?.cgImage)
            let sheet = try await sheet(photo)
            XCTAssertTrue(sheet.isCut, name)
            let places = ReceiptReadingPlaces(try await ReceiptReader.recognize([ReceiptPage(image: photo, orientation: .up)]))
            XCTAssertGreaterThan(places.items.count, 2, name)
            XCTAssertTrue(sheet.has(places.all), name)
            XCTAssertLessThan(abs(try XCTUnwrap(places.total.flatMap(sheet.place)).angle), 0.03, "\(name): its rows are level")
        }
    }
}
