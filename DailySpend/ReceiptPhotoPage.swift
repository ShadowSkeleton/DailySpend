import SwiftUI
import UIKit

/// A scanned receipt on a page of an open iPhone Duo: the receipt itself, cut
/// out of its photo, and what the reader says about it. It is only ever in
/// memory.
struct ReceiptPhotoPage<Details: View>: View {
    let sheet: ReceiptSheet?
    var total: ReceiptPlace?
    var totalColor = Color.green
    let themeColor: Color
    @ViewBuilder let details: Details
    /// How much of the page the keyboard of the form beside it covers.
    @State private var covered: CGFloat = 0
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
                    ReceiptPhotoView(sheet: sheet, total: total, totalColor: UIColor(totalColor))
                        // As it was while the receipt was read.
                        .background(themeColor.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        // While an amount is typed, what is said about it stays
                        // in sight.
                        .frame(height: max(160, (page.size.height - covered) * 0.5))
                        .modifier(Arrival(isThere: appeared, isStill: reduceMotion))
                    details
                        .padding(.horizontal, 4)
                        .modifier(Arrival(isThere: appeared, isStill: reduceMotion))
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
        .onAppear { withAnimation(.smooth(duration: 0.4).delay(0.12)) { appeared = true } }
    }

    /// The title was there while the receipt was read and stays as it is. The
    /// rest settles in once the reading has faded.
    private struct Arrival: ViewModifier {
        let isThere: Bool
        let isStill: Bool

        func body(content: Content) -> some View {
            content
                .opacity(isThere ? 1 : 0)
                .scaleEffect(isThere || isStill ? 1 : 0.97)
        }
    }
}

/// The receipt as wide as its page, with the total in sight. It moves and zooms
/// like any photo.
private struct ReceiptPhotoView: UIViewRepresentable {
    let sheet: ReceiptSheet?
    let total: ReceiptPlace?
    let totalColor: UIColor

    func makeUIView(context: Context) -> ReceiptPhotoScrollView { ReceiptPhotoScrollView() }

    func updateUIView(_ view: ReceiptPhotoScrollView, context: Context) {
        view.show(sheet)
        view.point(to: total, color: totalColor)
    }
}

final class ReceiptPhotoScrollView: UIScrollView, UIScrollViewDelegate {
    nonisolated deinit { }

    /// The paper is this wide inside; zooming does the rest.
    private static let paperWidth: CGFloat = 1_000

    private let paper = UIImageView()
    private let outline = CAShapeLayer()
    private var sheet: ReceiptSheet?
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
        paper.accessibilityIgnoresInvertColors = true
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

    func show(_ sheet: ReceiptSheet?) {
        guard sheet != self.sheet else { return }
        self.sheet = sheet
        paper.image = sheet?.picture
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
        guard fitted == bounds.size, zoomScale == wide, totalPlace != nil else { return }
        setContentOffset(startingPoint, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// What is free around a receipt without its table. A whole photo needs none.
    private var margin: CGFloat { sheet?.isCut == true ? bounds.width * 0.04 : 0 }

    /// The zoom that makes the receipt as wide as the page.
    private var wide: CGFloat { (bounds.width - 2 * margin) / Self.paperWidth }

    /// With the total in the middle, as far as the receipt reaches.
    private var startingPoint: CGPoint {
        let middle = (totalPlace?.frame.midY ?? 0) * wide - bounds.height / 2
        return CGPoint(x: -contentInset.left, y: min(max(-contentInset.top, middle), max(-contentInset.top, contentSize.height + contentInset.bottom - bounds.height)))
    }

    /// The total in the coordinates of the paper.
    private var totalPlace: ReceiptPlace? {
        guard let total, var place = sheet?.place(total) else { return nil }
        let frame = place.frame.applying(CGAffineTransform(scaleX: Self.paperWidth, y: Self.paperWidth))
        place.frame = frame.insetBy(dx: -frame.height * 0.35, dy: -frame.height * 0.18)
            .intersection(CGRect(x: Self.paperWidth * 0.012, y: -.infinity, width: Self.paperWidth * 0.976, height: .infinity))
        return place
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
        center()
    }

    /// Smaller than the page, the receipt stays in the middle.
    private func center() {
        let inset = UIEdgeInsets(top: max(margin, (bounds.height - contentSize.height) / 2), left: max(0, (bounds.width - contentSize.width) / 2), bottom: margin, right: 0)
        if contentInset != inset { contentInset = inset }
    }

    private func fit() {
        guard fitted != bounds.size, bounds.width > 0, bounds.height > 0, let sheet else { return }
        fitted = bounds.size
        zoomScale = 1
        paper.frame = CGRect(x: 0, y: 0, width: Self.paperWidth, height: sheet.height * Self.paperWidth)
        contentSize = paper.bounds.size
        minimumZoomScale = min(wide, (bounds.height - 2 * margin) / paper.bounds.height)
        maximumZoomScale = wide * 5
        zoomScale = wide
        center()
        contentOffset = startingPoint
        drawOutline()
    }

    private func drawOutline() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        outline.path = totalPlace.map { place in
            let frame = place.frame
            var turn = CGAffineTransform(translationX: frame.midX, y: frame.midY).rotated(by: place.angle)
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
