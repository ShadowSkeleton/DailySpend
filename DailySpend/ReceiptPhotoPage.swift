import SwiftUI
import UIKit

/// A scanned receipt on a page of an open iPhone Duo: its photo, and what the
/// reader says about it. The photo is only ever in memory.
struct ReceiptPhotoPage<Details: View>: View {
    let photo: [ReceiptPage]
    let isReading: Bool
    var total: ReceiptPlace?
    var totalColor = Color.green
    let themeColor: Color
    @ViewBuilder let details: Details
    /// How much of the page the keyboard of the form beside it covers.
    @State private var covered: CGFloat = 0

    var body: some View {
        GeometryReader { page in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.isZh ? "收据" : "Receipt")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Text(L10n.isZh ? "只在核对时显示，照片不会保存。" : "Shown only while you check it. The picture is not saved.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 4)
                    ReceiptPhotoView(photo: photo, total: total, totalColor: UIColor(totalColor))
                        .overlay { if isReading { ReceiptReadingBeam(themeColor: themeColor) } }
                        .background(Color(uiColor: .tertiarySystemFill))
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        // The same while it is read and after, so it stays put.
                        // While an amount is typed, what is said about it stays
                        // in sight.
                        .frame(height: max(160, (page.size.height - covered) * 0.5))
                    details
                        .padding(.horizontal, 4)
                }
                .padding(.horizontal, 16)
                .padding(.top, InsightsPages.top)
                .padding(.bottom, InsightsPages.bottom + covered)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) { note in
                guard let keyboard = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
                let bottom = page.frame(in: .global).maxY
                withAnimation(.snappy) { covered = keyboard.height > 0 ? min(max(0, bottom - keyboard.minY), page.size.height * 0.6) : 0 }
            }
        }
        // The keyboard belongs to the other page.
        .ignoresSafeArea(edges: .bottom)
    }
}

/// The beam of the scanning picture, over the real receipt.
private struct ReceiptReadingBeam: View {
    let themeColor: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date()

    var body: some View {
        GeometryReader { photo in
            TimelineView(.animation(paused: reduceMotion)) { context in
                let time = reduceMotion ? 0 : context.date.timeIntervalSince(start)
                LinearGradient(colors: [themeColor.opacity(0), themeColor.opacity(0.32)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 72)
                    .overlay(alignment: .bottom) {
                        Rectangle()
                            .fill(themeColor)
                            .frame(height: 2)
                            .shadow(color: themeColor, radius: 4)
                    }
                    .offset(y: (1 - cos(time * 2.4)) / 2 * photo.size.height - 72)
            }
        }
        .opacity(reduceMotion ? 0 : 1)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The photo as wide as its page, with the total in sight. It moves and zooms
/// like any photo.
private struct ReceiptPhotoView: UIViewRepresentable {
    let photo: [ReceiptPage]
    let total: ReceiptPlace?
    let totalColor: UIColor

    func makeUIView(context: Context) -> ReceiptPhotoScrollView { ReceiptPhotoScrollView() }

    func updateUIView(_ view: ReceiptPhotoScrollView, context: Context) {
        view.show(photo)
        view.point(to: total, color: totalColor)
    }
}

final class ReceiptPhotoScrollView: UIScrollView, UIScrollViewDelegate {
    /// Every page is this wide inside; zooming does the rest.
    private static let pageWidth: CGFloat = 1_000

    private let paper = UIView()
    private let outline = CAShapeLayer()
    private var photo: [ReceiptPage] = []
    private var pages: [CGRect] = []
    private var total: ReceiptPlace?
    /// The size the photo was last fitted to. Nil fits it again.
    private var fitted: CGSize?

    init() {
        super.init(frame: .zero)
        delegate = self
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        addSubview(paper)
        paper.layer.addSublayer(outline)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(zoomInOrOut))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        paper.isAccessibilityElement = true
        paper.accessibilityTraits = .image
        paper.accessibilityIdentifier = "receipt-photo"
        paper.accessibilityLabel = L10n.isZh ? "收据照片" : "Photo of the receipt"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(_ photo: [ReceiptPage]) {
        guard !self.photo.elementsEqual(photo, by: { $0.image === $1.image }) else { return }
        self.photo = photo
        paper.subviews.forEach { $0.removeFromSuperview() }
        pages = []
        var bottom: CGFloat = 0
        for page in photo {
            let size = page.uprightSize
            let frame = CGRect(x: 0, y: bottom, width: Self.pageWidth, height: Self.pageWidth * size.height / max(size.width, 1))
            let view = UIImageView(image: UIImage(cgImage: page.image, scale: 1, orientation: UIImage.Orientation(page.orientation)))
            view.frame = frame
            view.accessibilityIgnoresInvertColors = true
            paper.addSubview(view)
            pages.append(frame)
            bottom = frame.maxY
        }
        paper.layer.addSublayer(outline)
        fitted = nil
        setNeedsLayout()
    }

    func point(to total: ReceiptPlace?, color: UIColor) {
        outline.strokeColor = color.resolvedColor(with: traitCollection).cgColor
        outline.fillColor = color.resolvedColor(with: traitCollection).withAlphaComponent(0.14).cgColor
        guard total != self.total else { return }
        self.total = total
        drawOutline()
        // Already in sight and not moved by hand, it goes there by itself.
        guard fitted == bounds.size, zoomScale == wide, totalFrame != nil else { return }
        setContentOffset(startingPoint, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// The zoom that makes the photo as wide as the page.
    private var wide: CGFloat { bounds.width / Self.pageWidth }

    /// With the total in the middle, as far as the photo reaches.
    private var startingPoint: CGPoint {
        let middle = (totalFrame?.midY ?? 0) * wide - bounds.height / 2
        return CGPoint(x: -contentInset.left, y: min(max(-contentInset.top, middle), max(-contentInset.top, contentSize.height - bounds.height)))
    }

    /// The total in the coordinates of the paper.
    private var totalFrame: CGRect? {
        guard let total, pages.indices.contains(total.page) else { return nil }
        let page = pages[total.page]
        let scale = page.width / max(photo[total.page].uprightSize.width, 1)
        let frame = total.frame.applying(CGAffineTransform(scaleX: scale, y: scale)).offsetBy(dx: page.minX, dy: page.minY)
        return frame.insetBy(dx: -frame.height * 0.35, dy: -frame.height * 0.18)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
        center()
    }

    /// Smaller than the page, the photo stays in the middle.
    private func center() {
        let inset = UIEdgeInsets(top: max(0, (bounds.height - contentSize.height) / 2), left: max(0, (bounds.width - contentSize.width) / 2), bottom: 0, right: 0)
        if contentInset != inset { contentInset = inset }
    }

    private func fit() {
        guard fitted != bounds.size, bounds.width > 0, bounds.height > 0, let last = pages.last else { return }
        fitted = bounds.size
        zoomScale = 1
        paper.frame = CGRect(x: 0, y: 0, width: Self.pageWidth, height: last.maxY)
        contentSize = paper.bounds.size
        minimumZoomScale = min(wide, bounds.height / last.maxY)
        maximumZoomScale = wide * 5
        zoomScale = wide
        center()
        contentOffset = startingPoint
        drawOutline()
    }

    private func drawOutline() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outline.path = totalFrame.map { frame in
            var turn = CGAffineTransform(translationX: frame.midX, y: frame.midY).rotated(by: total?.angle ?? 0)
            let centered = CGRect(x: -frame.width / 2, y: -frame.height / 2, width: frame.width, height: frame.height)
            return CGPath(roundedRect: centered, cornerWidth: frame.height / 4, cornerHeight: frame.height / 4, transform: &turn)
        }
        // As thin on a large photo as on a small one.
        outline.lineWidth = 2 / zoomScale
        CATransaction.commit()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { paper }

    func scrollViewDidZoom(_ scrollView: UIScrollView) { drawOutline() }

    @objc private func zoomInOrOut(_ tap: UITapGestureRecognizer) {
        if zoomScale > wide * 1.05 {
            setZoomScale(wide, animated: true)
        } else {
            let point = tap.location(in: paper), size = CGSize(width: bounds.width / wide / 2.5, height: bounds.height / wide / 2.5)
            zoom(to: CGRect(x: point.x - size.width / 2, y: point.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }
}

extension UIImage.Orientation {
    init(_ orientation: CGImagePropertyOrientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        }
    }
}
