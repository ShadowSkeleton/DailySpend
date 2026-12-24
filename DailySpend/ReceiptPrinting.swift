import SwiftUI

/// A receipt to share, drawn twice: the whole picture, and only its paper at
/// the same place.
struct PrintedReceipt: Identifiable {
    let id = UUID()
    let image: UIImage
    let paper: UIImage
    /// Where the paper ends, as a part of the picture's height.
    let paperEnd: CGFloat
    let paperStart: CGFloat
    let start = Date()
}

/// Where everything is, so many seconds after the tap on Share Receipt.
nonisolated struct ReceiptPrint: Equatable {
    static let slotOpen: TimeInterval = 0.26
    static let torn: TimeInterval = 1.5
    static let lifted: TimeInterval = 1.61
    static let done: TimeInterval = 2.15
    /// The share sheet comes when the paper has all but settled. Opening it
    /// takes iOS a moment, in which nothing moves.
    static let sharing: TimeInterval = 2.05

    /// How much of the paper is out of the slot.
    let fed: Double
    /// From the slot to its place in the middle of the page.
    let settled: Double
    /// The tinted background around the paper.
    let background: Double
    /// The slot, from closed to as wide as the paper.
    let slot: Double
    /// The bar the slot is in.
    let bar: Double
    /// The light of the fresh print at the slot.
    let glow: Double
    /// Stars at the tear.
    let stars: Double
    /// The paper leans back while it is still held, and tips a little when it
    /// comes off.
    let lean: Double
    let tilt: Double

    init(at time: TimeInterval) {
        func part(_ from: TimeInterval, _ to: TimeInterval) -> Double { min(1, max(0, (time - from) / (to - from))) }
        func soft(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
        let feed = part(Self.slotOpen, Self.torn)
        // Line by line: it slows down between them and never goes back.
        let lines = 9.0, pull = 0.82
        fed = feed >= 1 ? 1 : max(0, feed - pull * sin(2 * .pi * lines * feed) / (2 * .pi * lines))
        let settling = part(Self.lifted, Self.done)
        settled = soft(settling)
        background = soft(part(Self.lifted, Self.lifted + 0.33))
        slot = soft(part(0.07, Self.slotOpen)) * (1 - part(Self.lifted, Self.lifted + 0.16))
        bar = part(0, 0.2) * (1 - part(Self.lifted, Self.lifted + 0.26))
        glow = part(Self.slotOpen - 0.04, Self.slotOpen + 0.06) * (1 - part(Self.torn - 0.04, Self.torn + 0.26))
        let sparkling = part(Self.torn, Self.torn + 0.52)
        stars = sparkling == 0 || sparkling == 1 ? 0 : sin(.pi * sparkling)
        lean = 1 - soft(feed)
        tilt = part(Self.torn, Self.lifted) * (1 - settled)
    }
}

/// The first page of an open iPhone Duo while a receipt is shared: it comes out
/// of the bar at the bottom, is torn off, and stays while the share sheet is
/// on the other page.
struct PrintedReceiptPage: View {
    let receipt: PrintedReceipt
    let isStill: Bool
    let themeColor: Color
    let onSkip: () -> Void

    var body: some View {
        GeometryReader { page in
            TimelineView(.animation(paused: isStill)) { context in
                let time = isStill ? ReceiptPrint.done : context.date.timeIntervalSince(receipt.start)
                PrintedReceiptMoment(receipt: receipt, print: ReceiptPrint(at: time), page: page.size, themeColor: themeColor)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .contentShape(Rectangle())
        .onTapGesture(perform: onSkip)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.isZh ? "分账收据" : "Split receipt")
        .accessibilityAddTraits(.isImage)
        .accessibilityIdentifier("printed-receipt")
    }
}

private struct PrintedReceiptMoment: View {
    let receipt: PrintedReceipt
    let print: ReceiptPrint
    let page: CGSize
    let themeColor: Color

    var body: some View {
        // The bar lies where Tip & Total was.
        let bar = CGRect(x: 16, y: page.height - InsightsPages.bottom - 56, width: page.width - 32, height: 56)
        let slot = bar.minY + 11
        let full = receipt.image.size
        // The whole picture fits the page, and its paper fits above the slot.
        let scale = min(1, (page.width - 48) / full.width, (page.height - 48) / full.height, (slot - 24) / (full.height * (receipt.paperEnd - receipt.paperStart)))
        let size = CGSize(width: full.width * scale, height: full.height * scale)
        let paperHeight = size.height * (receipt.paperEnd - receipt.paperStart)
        // Torn off, the picture's middle goes from above the slot to the middle
        // of the page.
        let printing = slot - size.height * receipt.paperEnd + size.height / 2
        let middle = printing + (page.height / 2 - printing) * print.settled - 16 * sin(.pi * print.settled) - 16 * print.tilt
        let isHeld = print.fed < 1

        ZStack {
            barView(bar: bar, slot: slot, paperWidth: size.width * 0.9)
                .opacity(print.bar)

            ZStack {
                Image(uiImage: receipt.image).resizable()
                    .clipShape(RoundedRectangle(cornerRadius: 20 * scale))
                    .shadow(color: .black.opacity(0.1), radius: 20, y: 10)
                    .scaleEffect(0.94 + 0.06 * print.background)
                    .opacity(print.background)
                paper(size: size, paperHeight: paperHeight)
                    .opacity(print.background < 1 ? 1 : 0)
            }
            .frame(width: size.width, height: size.height)
            .rotation3DEffect(.degrees(24 * print.lean), axis: (1, 0, 0), anchor: UnitPoint(x: 0.5, y: receipt.paperEnd), perspective: 0.4)
            .rotationEffect(.degrees(-1.5 * print.tilt), anchor: UnitPoint(x: 0.5, y: receipt.paperEnd))
            .position(x: page.width / 2, y: middle)
            .mask(alignment: .top) {
                // Below the slot there is no paper yet.
                Rectangle().frame(height: isHeld ? max(0, slot) : page.height + 80)
            }

            if print.glow > 0 {
                Capsule().fill(themeColor)
                    .frame(width: size.width * 0.9, height: 2)
                    .shadow(color: themeColor, radius: 5)
                    .opacity(print.glow)
                    .position(x: page.width / 2, y: slot - 1)
            }
            stars(size: size, slot: slot)
        }
        .frame(width: page.width, height: page.height)
        .clipped()
    }

    /// The part of the paper that is out, with its last lines still in teal.
    private func paper(size: CGSize, paperHeight: CGFloat) -> some View {
        let hidden = paperHeight * (1 - print.fed)
        let sheet = Image(uiImage: receipt.paper).resizable().frame(width: size.width, height: size.height).offset(y: hidden)
        return sheet
            .overlay(alignment: .top) {
                LinearGradient(colors: [themeColor.opacity(0), themeColor], startPoint: .top, endPoint: .bottom)
                    .frame(height: 170)
                    .offset(y: size.height * receipt.paperEnd - 170)
                    // Dark ink becomes teal, and white paper stays white.
                    .blendMode(.lighten)
                    .opacity(print.glow)
            }
            .mask(sheet)
            .compositingGroup()
            .shadow(color: Color(red: 0, green: 0.27, blue: 0.25).opacity(0.2 * (1 - print.background)), radius: 9, y: 4)
    }

    private func barView(bar: CGRect, slot: CGFloat, paperWidth: CGFloat) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16)
                .fill(themeColor.opacity(0.1))
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
                .frame(width: bar.width, height: bar.height)
                .position(x: bar.midX, y: bar.midY)
            Capsule()
                .fill(themeColor)
                .brightness(-0.35)
                .frame(width: (paperWidth + 26) * print.slot, height: 5)
                .shadow(color: themeColor.opacity(0.34), radius: 11)
                .position(x: bar.midX, y: slot)
            Text(L10n.isZh ? "正在准备收据…" : "Preparing receipt…")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(themeColor)
                .opacity(print.slot)
                .position(x: bar.midX, y: bar.maxY - 20)
        }
    }

    private func stars(size: CGSize, slot: CGFloat) -> some View {
        let edge = size.width * 0.45
        let places: [(x: CGFloat, y: CGFloat, size: CGFloat)] = [(edge + 22, -size.height * 0.62, 22), (-edge - 24, -size.height * 0.42, 15), (edge + 26, -70, 18)]
        return ForEach(places.indices, id: \.self) { index in
            Image(systemName: "sparkle")
                .font(.system(size: places[index].size))
                .foregroundStyle(themeColor)
                .scaleEffect(0.3 + 0.8 * print.stars)
                .rotationEffect(.degrees(40 * print.stars - 20))
                .opacity(print.stars)
                .position(x: page.width / 2 + places[index].x, y: max(30, slot + places[index].y))
        }
    }
}
