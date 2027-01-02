import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit
import Vision
import simd

/// Where iOS sees a sheet of paper in a picture.
nonisolated struct PaperFinding: Codable, Equatable {
    /// The ends of its sides, in parts of the picture from the bottom left:
    /// first the two at the bottom, left to right, then those at the top.
    var corners: [CGPoint]
    /// A coarse picture of it, top row first: 255 where there is paper.
    var cells: [UInt8]
    var columns: Int
    var rows: Int { cells.count / max(columns, 1) }

    init(corners: [CGPoint], cells: [UInt8], columns: Int) {
        (self.corners, self.cells, self.columns) = (corners, cells, columns)
    }

    /// Nil when iOS isn't sure.
    init?(in picture: CGImage) {
        #if targetEnvironment(simulator)
        // There iOS gives every picture the same answer, the bottom quarter of
        // it. Screenshots can use answers that were written down on a Mac.
        guard let folder = UserDefaults.standard.string(forKey: "ui-test-paper-findings"),
              let data = FileManager.default.contents(atPath: "\(folder)/\(picture.width)x\(picture.height).json"),
              let finding = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = finding
        #else
        let request = VNDetectDocumentSegmentationRequest()
        try? VNImageRequestHandler(cgImage: picture).perform([request])
        guard let result = request.results?.first, result.confidence > 0.8, let mask = result.globalSegmentationMask?.pixelBuffer else { return nil }
        let coarse = CIImage(cvPixelBuffer: mask, options: [.colorSpace: NSNull()])
        columns = Int(coarse.extent.width)
        cells = [UInt8](repeating: 0, count: columns * Int(coarse.extent.height))
        CIContext(options: [.workingColorSpace: NSNull()]).render(coarse, toBitmap: &cells, rowBytes: columns, bounds: coarse.extent, format: .R8, colorSpace: nil)
        corners = [result.bottomLeft, result.bottomRight, result.topLeft, result.topRight]
        #endif
    }
}

/// A receipt without the table it lies on, for the pages of an open iPhone
/// Duo: cut out along its own edges, upright, and in even light. Only its looks
/// change; what is read is read from the photo itself.
nonisolated struct ReceiptCutout {
    /// Clear around the paper.
    let picture: UIImage
    /// Not where one sheet of paper can't be told for sure. Then this is the
    /// whole photo.
    let isCut: Bool
    /// From the upright photo to the picture, in pixels from the top left.
    private let way: simd_double3x3

    static let mostWidth: CGFloat = 1_500, mostHeight: CGFloat = 8_000
    private static let mostPixels: CGFloat = 16_000_000

    typealias Finder = @Sendable (CGImage) -> PaperFinding?

    /// Nil when there is no paper to cut out.
    init?(cutting page: ReceiptPage, finder: Finder) {
        let photo = CGRect(origin: .zero, size: page.uprightSize)
        guard photo.width >= 1, photo.height >= 1, let found = Found(in: photo, of: page, finder: finder) else { return nil }
        // A second look at small paper finds its edges more exactly.
        let near = found.bounds.insetBy(dx: -found.bounds.width * 0.06, dy: -found.bounds.height * 0.06).intersection(photo)
        let isSmall = near.width * near.height < photo.width * photo.height * 0.6
        guard let cut = (isSmall ? Found(in: near, of: page, finder: finder) : nil)?.cutOut(of: page) ?? found.cutOut(of: page) else { return nil }
        (picture, way, isCut) = (cut.picture, cut.way, true)
    }

    /// The whole photo, with round corners.
    init?(whole page: ReceiptPage) {
        let size = page.uprightSize
        let scale = min(1, Self.mostWidth / max(size.width, 1), Self.mostHeight / max(size.height, 1))
        guard let photo = Self.upright(page, region: CGRect(origin: .zero, size: size), scale: scale) else { return nil }
        let frame = CGRect(x: 0, y: 0, width: photo.width, height: photo.height)
        picture = UIGraphicsImageRenderer(size: frame.size, format: Self.format(isOpaque: false)).image { _ in
            UIBezierPath(roundedRect: frame, cornerRadius: min(frame.width, frame.height) * 0.04).addClip()
            UIImage(cgImage: photo).draw(in: frame)
        }
        way = simd_double3x3(diagonal: SIMD3(Double(frame.width / size.width), Double(frame.height / size.height), 1))
        isCut = false
    }

    /// Where a row of the photo is in the picture.
    func place(_ place: ReceiptPlace) -> ReceiptPlace {
        let middle = CGPoint(x: place.frame.midX, y: place.frame.midY)
        let x = cos(place.angle) / 2, y = sin(place.angle) / 2
        func moved(_ dx: CGFloat, _ dy: CGFloat) -> CGPoint { way.moved(CGPoint(x: middle.x + dx, y: middle.y + dy)) }
        let left = moved(-x * place.frame.width, -y * place.frame.width), right = moved(x * place.frame.width, y * place.frame.width)
        let above = moved(y * place.frame.height, -x * place.frame.height), below = moved(-y * place.frame.height, x * place.frame.height)
        let size = CGSize(width: left.distance(to: right), height: above.distance(to: below)), center = way.moved(middle)
        return ReceiptPlace(page: place.page, frame: CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2, width: size.width, height: size.height),
                            angle: atan2(right.y - left.y, right.x - left.x))
    }

    fileprivate static func format(isOpaque: Bool) -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = isOpaque
        format.preferredRange = .standard
        return format
    }

    /// A part of the photo, turned upright.
    private static func upright(_ page: ReceiptPage, region: CGRect, scale: CGFloat) -> CGImage? {
        let size = CGSize(width: max(1, (region.width * scale).rounded()), height: max(1, (region.height * scale).rounded()))
        let whole = page.uprightSize, x = size.width / region.width, y = size.height / region.height
        return UIGraphicsImageRenderer(size: size, format: format(isOpaque: true)).image { context in
            context.cgContext.interpolationQuality = .high
            UIImage(cgImage: page.image, scale: 1, orientation: UIImage.Orientation(page.orientation))
                .draw(in: CGRect(x: -region.minX * x, y: -region.minY * y, width: whole.width * x, height: whole.height * y))
        }.cgImage
    }
}

// MARK: - Finding it

private extension ReceiptCutout {
    /// One sheet of paper in a part of a photo.
    nonisolated struct Found {
        /// The part of the upright photo that was looked at.
        let region: CGRect
        /// Around the paper, in the photo.
        let bounds: CGRect
        private let finding: PaperFinding

        init?(in region: CGRect, of page: ReceiptPage, finder: Finder) {
            guard let photo = ReceiptCutout.upright(page, region: region, scale: min(1, 1_024 / max(region.width, region.height))),
                  let finding = finder(photo), finding.corners.count == 4, finding.rows > 0 else { return nil }
            (self.region, self.finding) = (region, finding)
            let cells = finding.cells, columns = finding.columns, rows = finding.rows
            let size = region.size
            let ends = finding.corners.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            guard Self.isSheet(ends) else { return nil }
            let filled = cells.indices.filter { cells[$0] > 127 }
            // The corners and the picture speak of the same paper: not of one
            // of two, and not of paper with a part missing.
            let area = Self.area([ends[0], ends[1], ends[3], ends[2]]) / (size.width * size.height)
            let share = CGFloat(filled.count) / CGFloat(max(cells.count, 1))
            guard area > 0.02, (0.9...1.15).contains(share / area) else { return nil }
            let x = filled.map { $0 % columns }, y = filled.map { $0 / columns }
            guard let left = x.min(), let right = x.max(), let top = y.min(), let bottom = y.max() else { return nil }
            let width = size.width / CGFloat(columns), height = size.height / CGFloat(rows)
            bounds = CGRect(x: region.minX + CGFloat(left) * width, y: region.minY + CGFloat(top) * height,
                            width: CGFloat(right - left + 1) * width, height: CGFloat(bottom - top + 1) * height)
        }

        /// Upright enough, with sides that go the same way and ends that go
        /// across.
        private static func isSheet(_ ends: [CGPoint]) -> Bool {
            let left = ends[0].direction(to: ends[2]), right = ends[1].direction(to: ends[3])
            let bottom = ends[0].direction(to: ends[1]), top = ends[2].direction(to: ends[3])
            guard let left, let right, let bottom, let top else { return false }
            let up = CGVector(dx: left.dx + right.dx, dy: left.dy + right.dy).unit
            guard let up, up.dy > cos(.pi / 4) else { return false }
            let isStraight = left.dx * right.dx + left.dy * right.dy > cos(.pi / 9)
            return isStraight && [bottom, top].allSatisfy { abs($0.dx * up.dx + $0.dy * up.dy) < sin(.pi / 10) }
        }

        private static func area(_ corners: [CGPoint]) -> CGFloat {
            abs(zip(corners, corners.dropFirst() + corners.prefix(1)).reduce(0) { $0 + $1.0.x * $1.1.y - $1.1.x * $1.0.y }) / 2
        }

        // MARK: Cutting it out

        func cutOut(of page: ReceiptPage) -> (picture: UIImage, way: simd_double3x3)? {
            let straight = straightCorners(in: region.size)
            let paper = CGSize(width: (straight[0].distance(to: straight[1]) + straight[2].distance(to: straight[3])) / 2,
                               height: (straight[0].distance(to: straight[2]) + straight[1].distance(to: straight[3])) / 2)
            let scale = min(1, ReceiptCutout.mostWidth / paper.width, ReceiptCutout.mostHeight / paper.height,
                            (ReceiptCutout.mostPixels / (region.width * region.height)).squareRoot())
            guard let drawn = ReceiptCutout.upright(page, region: region, scale: scale) else { return nil }
            let photo = CIImage(cgImage: drawn, options: [.colorSpace: CGColorSpace(name: CGColorSpace.sRGB) as Any]), size = photo.extent.size
            // In Core Image, up is up.
            guard let toPaper = simd_double3x3(from: straightCorners(in: size), to: CGSize(width: paper.width * scale, height: paper.height * scale)) else { return nil }

            var frame = CGRect.null
            let cells = finding.cells, columns = finding.columns, rows = finding.rows
            for index in cells.indices where cells[index] > 127 {
                let x = CGFloat(index % columns), y = CGFloat(rows - index / columns)
                for corner in [CGPoint(x: x, y: y), CGPoint(x: x + 1, y: y - 1)] {
                    let point = toPaper.moved(CGPoint(x: corner.x * size.width / CGFloat(columns), y: corner.y * size.height / CGFloat(rows)))
                    frame = frame.union(CGRect(origin: point, size: .zero))
                }
            }
            frame = frame.integral
            guard frame.width >= 1, frame.height >= 1, frame.width < 3 * ReceiptCutout.mostWidth, frame.height < 2 * ReceiptCutout.mostHeight else { return nil }

            let light = evenLight(photo)
            let blend = CIFilter.blendWithMask()
            blend.inputImage = light.moved(by: toPaper)
            blend.backgroundImage = CIImage(color: .clear).cropped(to: frame)
            blend.maskImage = edge(size: size, light: light).moved(by: toPaper)
            guard let output = blend.outputImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
                  let cut = CIContext(options: [.cacheIntermediates: false]).createCGImage(output, from: frame, format: .RGBA8, colorSpace: space) else { return nil }

            // The same way for places, which are measured from the top left.
            let toRegion = simd_double3x3(rows: [SIMD3(size.width / region.width, 0, -region.minX * size.width / region.width),
                                                 SIMD3(0, -size.height / region.height, size.height + region.minY * size.height / region.height),
                                                 SIMD3(0, 0, 1)])
            let toFrame = simd_double3x3(rows: [SIMD3(1, 0, -frame.minX), SIMD3(0, -1, frame.maxY), SIMD3(0, 0, 1)])
            return (UIImage(cgImage: cut), toFrame * toPaper * toRegion)
        }

        /// The corners the paper would have with straight ends. Its real ends
        /// are torn or curled, and following them would make the rows lean.
        private func straightCorners(in size: CGSize) -> [CGPoint] {
            let ends = finding.corners.map { CGPoint(x: $0.x * size.width, y: $0.y * size.height) }
            guard let left = ends[0].direction(to: ends[2]), let right = ends[1].direction(to: ends[3]),
                  let up = CGVector(dx: left.dx + right.dx, dy: left.dy + right.dy).unit else { return ends }
            func height(_ point: CGPoint) -> CGFloat { point.x * up.dx + point.y * up.dy }
            func point(on side: CGVector, from start: CGPoint, at level: CGFloat) -> CGPoint {
                let way = (level - height(start)) / (side.dx * up.dx + side.dy * up.dy)
                return CGPoint(x: start.x + side.dx * way, y: start.y + side.dy * way)
            }
            let bottom = (height(ends[0]) + height(ends[1])) / 2, top = (height(ends[2]) + height(ends[3])) / 2
            return [point(on: left, from: ends[0], at: bottom), point(on: right, from: ends[1], at: bottom),
                    point(on: left, from: ends[0], at: top), point(on: right, from: ends[1], at: top)]
        }

        /// Half the photo and half what iOS makes of a document: shadows and
        /// yellow light are gone, and folds still show that it is real paper.
        private func evenLight(_ photo: CIImage) -> CIImage {
            let enhancer = CIFilter.documentEnhancer()
            enhancer.inputImage = photo
            enhancer.amount = 1
            let mix = CIFilter.dissolveTransition()
            mix.inputImage = photo
            mix.targetImage = enhancer.outputImage
            mix.time = 0.5
            return mix.outputImage?.cropped(to: photo.extent) ?? photo
        }

        /// White on the paper and black around it, with a smooth edge that stays
        /// a little inside.
        private func edge(size: CGSize, light: CIImage) -> CIImage {
            let extent = CGRect(origin: .zero, size: size)
            /// The coarse picture as large as the photo.
            func large(_ cells: [UInt8], blur: Double) -> CIImage {
                let coarse = CIImage(bitmapData: Data(cells), bytesPerRow: finding.columns, size: CGSize(width: finding.columns, height: finding.rows), format: .R8, colorSpace: nil)
                let x = size.width / coarse.extent.width, y = size.height / coarse.extent.height
                let larger = CIFilter.bicubicScaleTransform()
                larger.inputImage = coarse.clampedToExtent().applyingGaussianBlur(sigma: blur).cropped(to: coarse.extent.insetBy(dx: -4, dy: -4))
                larger.scale = Float(y)
                larger.aspectRatio = Float(x / y)
                larger.parameterB = 1 / 3
                larger.parameterC = 1 / 3
                return larger.outputImage?.cropped(to: extent) ?? coarse
            }
            let paper = large(finding.cells, blur: 1.3).steep(from: 0.7, by: 11)
            // In a thin band along the edge, what is dark is the table seen past
            // a fold. Further in it is print.
            let inside = large(finding.cells.map { $0 > 127 ? 255 : 0 }, blur: 1).steep(from: 0.93, by: 12)
            let bright = light.clampedToExtent().applyingGaussianBlur(sigma: 2).cropped(to: extent).steep(from: 0.45, by: 5)
            let sure = CIFilter.maximumCompositing()
            sure.inputImage = inside
            sure.backgroundImage = bright
            let edge = CIFilter.minimumCompositing()
            edge.inputImage = paper
            edge.backgroundImage = sure.outputImage
            return edge.outputImage?.cropped(to: extent) ?? paper
        }
    }
}

private extension CIImage {
    /// Gray at `middle`, and black and white close to it.
    nonisolated func steep(from middle: CGFloat, by slope: CGFloat) -> CIImage {
        let matrix = CIFilter.colorMatrix(), red = CIVector(x: slope, y: 0, z: 0, w: 0), start = 0.5 - slope * middle
        matrix.inputImage = self
        (matrix.rVector, matrix.gVector, matrix.bVector) = (red, red, red)
        matrix.aVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        matrix.biasVector = CIVector(x: start, y: start, z: start, w: 1)
        let clamp = CIFilter.colorClamp()
        clamp.inputImage = matrix.outputImage
        return clamp.outputImage?.cropped(to: extent) ?? self
    }

    nonisolated func moved(by way: simd_double3x3) -> CIImage {
        let filter = CIFilter.perspectiveTransform()
        filter.inputImage = self
        filter.bottomLeft = way.moved(CGPoint(x: extent.minX, y: extent.minY))
        filter.bottomRight = way.moved(CGPoint(x: extent.maxX, y: extent.minY))
        filter.topLeft = way.moved(CGPoint(x: extent.minX, y: extent.maxY))
        filter.topRight = way.moved(CGPoint(x: extent.maxX, y: extent.maxY))
        return filter.outputImage ?? self
    }
}

private extension simd_double3x3 {
    /// Takes four corners, those at the bottom first and each from left to
    /// right, to those of an upright rectangle.
    nonisolated init?(from corners: [CGPoint], to size: CGSize) {
        // From the unit square to the corners, and back.
        let (a, b, d, c) = (corners[0], corners[1], corners[2], corners[3])
        let one = CGPoint(x: b.x - c.x, y: b.y - c.y), two = CGPoint(x: d.x - c.x, y: d.y - c.y)
        let sum = CGPoint(x: a.x - b.x + c.x - d.x, y: a.y - b.y + c.y - d.y), whole = one.x * two.y - two.x * one.y
        guard abs(whole) > 1, size.width > 0, size.height > 0 else { return nil }
        let g = (sum.x * two.y - two.x * sum.y) / whole, h = (one.x * sum.y - sum.x * one.y) / whole
        let square = simd_double3x3(rows: [SIMD3(b.x - a.x + g * b.x, d.x - a.x + h * d.x, a.x), SIMD3(b.y - a.y + g * b.y, d.y - a.y + h * d.y, a.y), SIMD3(g, h, 1)])
        guard abs(square.determinant) > 1e-6 else { return nil }
        self = simd_double3x3(diagonal: SIMD3(Double(size.width), Double(size.height), 1)) * square.inverse
    }

    nonisolated func moved(_ point: CGPoint) -> CGPoint {
        let moved = self * SIMD3(Double(point.x), Double(point.y), 1)
        return CGPoint(x: moved.x / moved.z, y: moved.y / moved.z)
    }
}

private extension CGPoint {
    nonisolated func distance(to other: CGPoint) -> CGFloat { hypot(other.x - x, other.y - y) }
    nonisolated func direction(to other: CGPoint) -> CGVector? { CGVector(dx: other.x - x, dy: other.y - y).unit }
}

private extension CGVector {
    nonisolated var unit: CGVector? {
        let length = hypot(dx, dy)
        return length > 0 ? CGVector(dx: dx / length, dy: dy / length) : nil
    }
}

// MARK: - All of it

/// The photos of a receipt as one sheet of paper that is 1 wide.
nonisolated struct ReceiptSheet: Equatable {
    let picture: UIImage
    /// How tall it is.
    let height: CGFloat
    /// Whether any of it was cut out of its photo.
    let isCut: Bool
    private let papers: [(paper: ReceiptCutout, top: CGFloat)]

    static func == (one: ReceiptSheet, other: ReceiptSheet) -> Bool { one.picture === other.picture }

    private init?(_ papers: [ReceiptCutout]) {
        var bottom: CGFloat = 0
        self.papers = papers.map { paper in
            defer { bottom += paper.picture.size.height / paper.picture.size.width }
            return (paper, bottom)
        }
        guard let first = papers.first, bottom > 0 else { return nil }
        height = bottom
        isCut = papers.contains(where: \.isCut)
        guard papers.count > 1 else {
            picture = first.picture
            return
        }
        // Small enough to move smoothly, and for any graphics chip.
        let widest = papers.map(\.picture.size.width).max() ?? 1
        let width = max(1, min(widest, ReceiptCutout.mostWidth, ReceiptCutout.mostHeight / height).rounded(.down)), tops = self.papers.map(\.top)
        picture = UIGraphicsImageRenderer(size: CGSize(width: width, height: max(1, (height * width).rounded())), format: ReceiptCutout.format(isOpaque: false)).image { _ in
            for (paper, top) in zip(papers, tops) {
                let size = paper.picture.size
                paper.picture.draw(in: CGRect(x: 0, y: top * width, width: width, height: size.height / size.width * width))
            }
        }
    }

    /// `cutting` leaves out what is around the paper.
    @concurrent
    static func make(of photo: [ReceiptPage], cutting: Bool = true, finder: @escaping ReceiptCutout.Finder = { PaperFinding(in: $0) }) async -> ReceiptSheet? {
        ReceiptSheet(photo.compactMap { page in (cutting ? ReceiptCutout(cutting: page, finder: finder) : nil) ?? ReceiptCutout(whole: page) })
    }

    /// A row of the photos on this sheet.
    func place(_ place: ReceiptPlace) -> ReceiptPlace? {
        guard papers.indices.contains(place.page) else { return nil }
        let (paper, top) = papers[place.page], scale = 1 / paper.picture.size.width
        var moved = paper.place(place)
        moved.frame = moved.frame.applying(CGAffineTransform(scaleX: scale, y: scale)).offsetBy(dx: 0, dy: top)
        return moved
    }

    /// With two receipts in one photo, the rows can be on the one that was left
    /// out.
    func has(_ places: [ReceiptPlace]) -> Bool {
        let sheet = CGRect(x: 0, y: 0, width: 1, height: height)
        return places.allSatisfy { place($0).map { sheet.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) } ?? true }
    }
}
