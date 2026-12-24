import SwiftUI

/// What the second of two pages shows in By Item. A row on the first opens it.
nonisolated enum SplitPage: Hashable {
    case people
    case scan
    case item(UUID)
    case total
}

extension SplitSession {
    /// The first item to share out, or the people when there is none yet.
    var firstPage: SplitPage { items.first.map { .item($0.id) } ?? .people }

    /// The page asked for, or the closest one when that is gone.
    func page(_ page: SplitPage, hasScan: Bool) -> SplitPage {
        switch page {
        case .item(let id) where !items.contains { $0.id == id }: firstPage
        case .scan where !hasScan: firstPage
        default: page
        }
    }

    /// Where Next leads: through the items one by one, then to tip and total.
    func page(after page: SplitPage) -> SplitPage {
        guard case .item(let id) = page, let index = items.firstIndex(where: { $0.id == id }) else { return firstPage }
        return index + 1 < items.count ? .item(items[index + 1].id) : .total
    }

    /// Whether the page is an item nobody shares yet.
    func isUnshared(_ page: SplitPage) -> Bool {
        guard case .item(let id) = page, let item = items.first(where: { $0.id == id }) else { return false }
        return peopleIncluded(in: item).isEmpty
    }

    /// Where to go when an item is deleted: to the one that takes its place.
    func page(removing id: UUID) -> SplitPage {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return firstPage }
        let rest = items.filter { $0.id != id }
        return rest.isEmpty ? .people : .item(rest[min(index, rest.count - 1)].id)
    }
}

/// By Item on an open iPhone Duo: the bill on one page, the people on the
/// other. Standing on a table, the bill is on the half that faces you and the
/// people are on the half under your hand.
struct SplitItemPages<Finish: Gesture>: View {
    @ObservedObject var session: SplitSession
    @Binding var page: SplitPage
    let draft: ReceiptDraft?
    let scanStatus: ReceiptIntelligenceStatus
    let scanner: ReceiptScanController
    @Binding var expandedPersonID: UUID?
    @Binding var newItemName: String
    @Binding var newItemPrice: Double?
    var focusedField: FocusState<SplitBasketFocusField?>.Binding
    let canAddItem: Bool
    let isPreparingShare: Bool
    let headerHeight: CGFloat
    let themeColor: Color
    let onAddItem: () -> Void
    let onAddPerson: () -> Void
    let onRename: (SplitPerson) -> Void
    let onRemoveItem: (SplitItem) -> Void
    let onDismissDraft: () -> Void
    let onRecord: (SplitPerson) -> Void
    let onShare: () -> Void
    /// Adds the item being typed when the person taps somewhere else.
    let finishItem: Finish
    let question: ScannedItemsQuestion

    @Environment(\.devicePosture) private var posture

    var body: some View {
        let shown = session.page(page, hasScan: draft != nil)
        let isPropped = posture == .tabletop
        FoldAwarePanes {
            VStack(spacing: 8) {
                if isPropped && shown == .total {
                    SplitTotalsBoard(session: session, expandedPersonID: $expandedPersonID, themeColor: themeColor, onRecord: onRecord)
                        .simultaneousGesture(finishItem)
                } else {
                    SplitBillPage(session: session, page: $page, shown: shown, draft: draft, scanStatus: scanStatus, scanner: scanner,
                                  newItemName: $newItemName, newItemPrice: $newItemPrice, focusedField: focusedField, canAddItem: canAddItem,
                                  themeColor: themeColor, onAddItem: onAddItem, onDismissDraft: onDismissDraft, finishItem: finishItem, question: question)
                }
                if !isPropped {
                    SplitTotalRow(session: session, isShown: shown == .total, themeColor: themeColor) { page = .total }
                        .simultaneousGesture(finishItem)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, headerHeight)
            .padding(.bottom, isPropped ? 20 : InsightsPages.bottom)
            .ignoresSafeArea(.container, edges: isPropped ? [] : .bottom)
        } secondary: {
            GeometryReader { half in
                let isTyping = isPropped && half.size.height < DevicePosture.typingPage
                VStack(spacing: 12) {
                    SplitAnswerPage(session: session, shown: shown, draft: draft, expandedPersonID: $expandedPersonID, focusedField: focusedField,
                                    themeColor: themeColor, onAddPerson: onAddPerson, onRename: onRename, onRemoveItem: onRemoveItem, onRecord: onRecord)
                    if !isTyping {
                        HStack(spacing: 12) {
                            // Next says the same when it leads there.
                            if isPropped, shown == .total {
                                SplitItemsRow(session: session, themeColor: themeColor) { page = session.firstPage }
                            } else if isPropped, session.items.isEmpty || session.page(after: shown) != .total || session.isUnshared(shown) {
                                SplitTotalRow(session: session, isShown: false, themeColor: themeColor) { page = .total }
                            }
                            if shown == .total {
                                SplitShareButton(session: session, isPreparing: isPreparingShare, themeColor: themeColor, onShare: onShare)
                            } else if !session.items.isEmpty {
                                SplitNextButton(session: session, shown: shown, themeColor: themeColor) { page = session.page(after: shown) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, isTyping ? 0 : isPropped ? 20 : InsightsPages.top)
                .padding(.bottom, isPropped ? 8 : InsightsPages.bottom)
            }
            .ignoresSafeArea(.container, edges: isPropped ? [] : .bottom)
            .simultaneousGesture(finishItem)
            .opensAsPage()
        }
        .animation(.snappy, value: shown)
    }
}

// MARK: - The bill

/// People, the scan, and the items, in the order they always had. Each row
/// opens on the other page.
private struct SplitBillPage<Finish: Gesture>: View {
    @ObservedObject var session: SplitSession
    @Binding var page: SplitPage
    let shown: SplitPage
    let draft: ReceiptDraft?
    let scanStatus: ReceiptIntelligenceStatus
    let scanner: ReceiptScanController
    @Binding var newItemName: String
    @Binding var newItemPrice: Double?
    var focusedField: FocusState<SplitBasketFocusField?>.Binding
    let canAddItem: Bool
    let themeColor: Color
    let onAddItem: () -> Void
    let onDismissDraft: () -> Void
    let finishItem: Finish
    let question: ScannedItemsQuestion

    private static var addRow: String { "add-row" }

    var body: some View {
        ScrollViewReader { list in
            ScrollView {
                VStack(spacing: 8) {
                    SplitPageRow(isShown: shown == .people, themeColor: themeColor) { page = .people } content: {
                        Label(L10n.isZh ? "参与者" : "People", systemImage: "person.2.fill")
                            .font(.headline)
                        Text("\(session.people.count)")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        Spacer(minLength: 8)
                        PersonFaces(people: session.people, themeColor: themeColor)
                    }
                    .accessibilityIdentifier("split-row-people")
                    .simultaneousGesture(finishItem)

                    if let draft {
                        SplitScanRow(draft: draft, isShown: shown == .scan, themeColor: themeColor, onOpen: { page = .scan }, onDismiss: onDismissDraft)
                            .simultaneousGesture(finishItem)
                    } else if session.items.isEmpty || !scanStatus.canReadItems {
                        SplitScanPrompt(status: scanStatus, scanner: scanner, themeColor: themeColor)
                            .simultaneousGesture(finishItem)
                    }

                    VStack(spacing: 0) {
                        HStack(spacing: 8) {
                            Label(L10n.isZh ? "项目" : "Items", systemImage: "list.bullet.rectangle.portrait.fill")
                                .font(.headline)
                                // Here it stays clear of the fold.
                                .modifier(question)
                            if !session.items.isEmpty {
                                Text(session.sessionSubtotal.formatted(.currency(code: L10n.currencyCode)))
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            Spacer(minLength: 8)
                            if scanStatus.canReadItems, !session.items.isEmpty || draft != nil {
                                ReceiptScanButton(controller: scanner, themeColor: themeColor, title: L10n.isZh ? "扫描" : "Scan")
                            }
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: 50)
                        .simultaneousGesture(finishItem)

                        ForEach(session.items) { item in
                            SplitBillRow(item: item, session: session, isShown: shown == .item(item.id), themeColor: themeColor) { page = .item(item.id) }
                                .simultaneousGesture(finishItem)
                                .id(item.id)
                        }

                        Divider()
                        SplitAddItemRow(name: $newItemName, price: $newItemPrice, focusedField: focusedField, canAdd: canAddItem, themeColor: themeColor, onAdd: onAddItem)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                            .background(Color(uiColor: .tertiarySystemGroupedBackground).opacity(0.3))
                            .id(Self.addRow)
                    }
                    .background(SplitPageStyle.card)
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            // The whole row someone types in stays in sight, not only its text.
            // Not before the keyboard is up: scrolling while it moves counts as
            // dragging it away.
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                guard focusedField.wrappedValue == .itemName || focusedField.wrappedValue == .itemPrice else { return }
                withAnimation(.snappy(duration: 0.2)) { list.scrollTo(Self.addRow, anchor: .bottom) }
            }
            .onChange(of: shown) { _, shown in
                // Next can lead to an item that is out of sight. While someone
                // types, the row they type in stays.
                guard case .item(let id) = shown else { return }
                withAnimation { focusedField.wrappedValue == nil ? list.scrollTo(id) : list.scrollTo(Self.addRow, anchor: .bottom) }
            }
        }
    }
}

private enum SplitPageStyle {
    static let card = Color(uiColor: .secondarySystemGroupedBackground)
}

/// A card on the first page that opens something on the second.
private struct SplitPageRow<Content: View>: View {
    let isShown: Bool
    let themeColor: Color
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                content
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(themeColor.opacity(isShown ? 0.1 : 0))
            .background(SplitPageStyle.card)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}

private struct SplitTotalRow: View {
    @ObservedObject var session: SplitSession
    let isShown: Bool
    let themeColor: Color
    let action: () -> Void

    var body: some View {
        SplitPageRow(isShown: isShown, themeColor: themeColor, action: action) {
            Text(L10n.isZh ? "小费与总计" : "Tip & Total").font(.headline)
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Text(session.grandTotal.formatted(.currency(code: L10n.currencyCode)))
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(themeColor)
                .contentTransition(.numericText())
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityIdentifier("split-row-total")
    }
}

/// Back to the items while the phone stands on a table and shows the totals.
private struct SplitItemsRow: View {
    @ObservedObject var session: SplitSession
    let themeColor: Color
    let action: () -> Void

    var body: some View {
        SplitPageRow(isShown: false, themeColor: themeColor, action: action) {
            Label(L10n.isZh ? "项目" : "Items", systemImage: "list.bullet.rectangle.portrait.fill").font(.headline)
                .lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Text(session.sessionSubtotal.formatted(.currency(code: L10n.currencyCode)))
                .font(.headline)
                .monospacedDigit()
                .foregroundStyle(themeColor)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityIdentifier("split-row-items")
    }
}

private struct SplitBillRow: View {
    let item: SplitItem
    @ObservedObject var session: SplitSession
    let isShown: Bool
    let themeColor: Color
    let action: () -> Void

    var body: some View {
        let sharers = session.peopleIncluded(in: item)
        Button(action: action) {
            VStack(spacing: 0) {
                Divider().padding(.leading, 16)
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name.isEmpty ? (L10n.isZh ? "项目" : "Item") : item.name)
                            .fontWeight(.medium)
                            .lineLimit(1)
                        Text(session.sharing(of: item))
                            .font(.caption)
                            .foregroundStyle(sharers.isEmpty ? Color.orange : Color.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer(minLength: 8)
                    PersonFaces(people: sharers, themeColor: themeColor)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
                .frame(minHeight: 50)
            }
            .background(themeColor.opacity(isShown ? 0.1 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isShown ? .isSelected : [])
        .accessibilityIdentifier("split-row-item")
    }
}

/// The initials of a few people, one over the edge of the next.
private struct PersonFaces: View {
    let people: [SplitPerson]
    let themeColor: Color

    var body: some View {
        HStack(spacing: -7) {
            ForEach(people.prefix(people.count > 6 ? 5 : 6)) { person in
                PersonAvatar(name: person.displayName, color: themeColor.opacity(0.85), size: 22)
                    .padding(2)
                    .background(SplitPageStyle.card, in: Circle())
            }
            if people.count > 6 {
                Text("+\(people.count - 5)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22)
                    .background(Color(uiColor: .tertiarySystemFill), in: Circle())
                    .padding(2)
                    .background(SplitPageStyle.card, in: Circle())
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - The scan

/// Asks for a receipt while the bill is empty, or says why it can't be read.
struct SplitScanPrompt: View {
    let status: ReceiptIntelligenceStatus
    let scanner: ReceiptScanController
    let themeColor: Color

    var body: some View {
        if status.canReadItems {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.title3)
                    .foregroundStyle(themeColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.isZh ? "扫描收据" : "Scan a receipt")
                        .font(.subheadline.weight(.semibold))
                    Text(L10n.isZh ? "自动填写项目、税和小费" : "Fill in items, tax, and tip automatically")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                ReceiptScanButton(controller: scanner, themeColor: themeColor, title: L10n.isZh ? "扫描" : "Scan")
            }
            .padding(16)
            .background(SplitPageStyle.card, in: RoundedRectangle(cornerRadius: 16))
        } else if status == .appleIntelligenceOff || status == .modelDownloading {
            Label(status == .appleIntelligenceOff
                  ? (L10n.isZh ? "开启 Apple 智能后，可扫描收据自动填写项目。" : "Turn on Apple Intelligence to scan receipts into items.")
                  : (L10n.isZh ? "Apple 智能下载完成后，即可扫描收据。" : "Receipt scanning will be ready when Apple Intelligence finishes downloading."),
                  systemImage: "sparkles")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 8)
        }
    }
}

private struct SplitScanRow: View {
    let draft: ReceiptDraft
    let isShown: Bool
    let themeColor: Color
    let onOpen: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        let words = ReceiptDraftWords(draft: draft, context: .split)
        HStack(spacing: 0) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    Image(systemName: words.symbol)
                        .font(.title3)
                        .foregroundStyle(words.color(themeColor))
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(words.title).font(.subheadline.weight(.semibold))
                        if !words.summary.isEmpty {
                            Text(words.summary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.leading, 16)
                .frame(minHeight: 56)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isShown ? .isSelected : [])
            .accessibilityIdentifier("split-row-scan")
            Button(action: onDismiss) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.tertiary)
                    .frame(width: 52, height: 56)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.isZh ? "关闭提示" : "Dismiss")
        }
        .background(themeColor.opacity(isShown ? 0.1 : 0))
        .background(SplitPageStyle.card)
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }
}

/// What a scan found, on the page itself instead of in a card: whether the
/// amounts are right is what this page is for.
struct ReceiptResultPage: View {
    let draft: ReceiptDraft
    let themeColor: Color

    private var amounts: [(name: String, value: Money, isTotal: Bool)] {
        [(L10n.isZh ? "小计" : "Subtotal", draft.subtotal, false),
         (L10n.isZh ? "折扣" : "Discount", draft.discount.map { Money(minorUnits: -$0.minorUnits) }, false),
         (L10n.isZh ? "税费" : "Tax", draft.tax, false),
         (L10n.isZh ? "小费" : "Tip", draft.tip, false),
         (L10n.total, draft.total, true)]
            .compactMap { name, value, isTotal in value.flatMap { $0 == .zero ? nil : (name, $0, isTotal) } }
    }

    var body: some View {
        let words = ReceiptDraftWords(draft: draft, context: .split)
        VStack(spacing: 20) {
            VStack(spacing: 8) {
                Image(systemName: words.symbol)
                    .font(.system(size: 64))
                    .foregroundStyle(words.color(themeColor))
                    .accessibilityHidden(true)
                Text(words.title)
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                if !words.summary.isEmpty {
                    Text(words.summary).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
            }
            if !amounts.isEmpty {
                VStack(spacing: 0) {
                    ForEach(amounts, id: \.name) { row in
                        Divider()
                        HStack {
                            Text(row.name)
                            Spacer()
                            Text(row.value.amount.formatted(.currency(code: L10n.currencyCode))).monospacedDigit()
                        }
                        .fontWeight(row.isTotal ? .semibold : .regular)
                        .padding(.vertical, 12)
                        .accessibilityElement(children: .combine)
                    }
                    Divider()
                }
            }
            ReceiptResultDetails(words: words)
        }
    }
}

/// The explanation, warnings, and notes of a scan.
struct ReceiptResultDetails: View {
    let words: ReceiptDraftWords

    var body: some View {
        let warnings = words.warnings
        VStack(alignment: warnings.isEmpty ? .center : .leading, spacing: 8) {
            if warnings.isEmpty && words.draft.isVerified {
                Text(ReceiptDraftWords.verified).foregroundStyle(.secondary)
            }
            ForEach(warnings, id: \.self) { message in
                Label(message, systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
            }
            if words.hasScanIssues {
                Label(ReceiptDraftWords.rescan, systemImage: "arrow.clockwise").foregroundStyle(.secondary)
            }
            ForEach(words.notes, id: \.self) { message in
                Label(message, systemImage: "info.circle").foregroundStyle(.secondary)
            }
            Text(words.disclaimer)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .accessibilityIdentifier("receipt-ai-disclaimer")
        }
        .font(.footnote)
        .multilineTextAlignment(warnings.isEmpty ? .center : .leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }
}

/// Under the total a scan filled in.
struct ScannedTotalNote: View {
    let draft: ReceiptDraft
    let themeColor: Color
    let onDismiss: () -> Void

    var body: some View {
        let words = ReceiptDraftWords(draft: draft, context: .split)
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: words.symbol).foregroundStyle(words.color(themeColor)).accessibilityHidden(true)
                Text(words.title).fontWeight(.semibold)
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary).frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.isZh ? "关闭提示" : "Dismiss")
                .padding(.vertical, -8)
                .padding(.horizontal, -6)
            }
            .font(.subheadline)
            // The button's room on the right would push the title to the left.
            .padding(.leading, 32)
            if !words.summary.isEmpty {
                Text(words.summary).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            ReceiptResultDetails(words: words)
        }
        .padding(.horizontal, 24)
    }
}

// MARK: - The people

/// What the row picked on the bill asks: who is there, who shares this item,
/// whether the scan is right, or what it all comes to.
private struct SplitAnswerPage: View {
    @ObservedObject var session: SplitSession
    let shown: SplitPage
    let draft: ReceiptDraft?
    @Binding var expandedPersonID: UUID?
    var focusedField: FocusState<SplitBasketFocusField?>.Binding
    let themeColor: Color
    let onAddPerson: () -> Void
    let onRename: (SplitPerson) -> Void
    let onRemoveItem: (SplitItem) -> Void
    let onRecord: (SplitPerson) -> Void

    @Environment(\.devicePosture) private var posture

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: posture == .tabletop ? 2 : 1)
    }

    var body: some View {
        VStack(spacing: 12) {
            switch shown {
            case .people:
                HStack {
                    Text(L10n.isZh ? "参与者" : "People").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Text("\(session.people.count)").font(.headline).foregroundStyle(.secondary).monospacedDigit()
                }
                .padding(.horizontal, 4)
            case .item(let id):
                if let item = session.items.first(where: { $0.id == id }) {
                    SplitItemTitle(item: item, session: session, themeColor: themeColor) { onRemoveItem(item) }
                }
            case .total where posture != .tabletop:
                Text(L10n.isZh ? "小费与总计" : "Tip & Total").font(.title3.bold()).accessibilityAddTraits(.isHeader)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 4)
            default:
                EmptyView()
            }

            GeometryReader { page in
                ScrollView {
                    Group {
                        switch shown {
                        case .people:
                            VStack(spacing: 16) {
                                LazyVGrid(columns: columns, spacing: 8) {
                                    ForEach(session.people) { person in
                                        SplitPersonRow(person: person, canRemove: session.canRemovePerson, themeColor: themeColor,
                                                       onRename: { onRename(person) },
                                                       onRemove: { withAnimation { session.removePerson(id: person.id) } })
                                    }
                                }
                                SplitAddPersonButton(themeColor: themeColor, action: onAddPerson)
                            }
                        case .item(let id):
                            VStack(spacing: 16) {
                                LazyVGrid(columns: columns, spacing: 8) {
                                    ForEach(session.people) { person in
                                        SplitSharerRow(person: person, session: session, itemID: id, themeColor: themeColor)
                                    }
                                }
                                SplitAddPersonButton(themeColor: themeColor, action: onAddPerson)
                            }
                        case .scan:
                            if let draft {
                                ReceiptResultPage(draft: draft, themeColor: themeColor)
                                    .padding(.horizontal, 4)
                                    .frame(minHeight: page.size.height)
                            }
                        case .total:
                            VStack(spacing: 20) {
                                SplitTotalsCard(session: session, focusedField: focusedField, themeColor: themeColor,
                                                showsTotal: posture != .tabletop, tipColumns: posture == .tabletop ? session.tipCalculator.percentages.count + 2 : 3,
                                                isLow: posture == .tabletop)
                                if posture != .tabletop {
                                    SplitPeopleTotals(session: session, expandedPersonID: $expandedPersonID, themeColor: themeColor, onRecord: onRecord)
                                }
                            }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
    }
}

private struct SplitItemTitle: View {
    let item: SplitItem
    @ObservedObject var session: SplitSession
    let themeColor: Color
    let onDelete: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name.isEmpty ? (L10n.isZh ? "项目" : "Item") : item.name)
                    .font(.title3.bold())
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                    .accessibilityAddTraits(.isHeader)
                Text(session.sharing(of: item))
                    .font(.caption)
                    .foregroundStyle(session.peopleIncluded(in: item).isEmpty ? Color.orange : Color.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            if session.people.count > 1 {
                Button(session.isEveryoneIncluded(in: item) ? (L10n.isZh ? "清除" : "Clear") : (L10n.isZh ? "全选" : "Select All")) {
                    session.toggleEveryone(inItem: item.id)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(themeColor)
                .buttonStyle(.plain)
                .frame(minHeight: 44)
                .fixedSize()
                .accessibilityIdentifier("item-select-all")
            }
            Button(action: onDelete) {
                Image(systemName: "trash").foregroundStyle(.red.opacity(0.6)).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.isZh ? "删除项目" : "Delete item")
            // Its picture ends where the cards end.
            .padding(.trailing, -10)
        }
        .padding(.horizontal, 4)
    }
}

/// Someone at the table, with what can be done about them.
private struct SplitPersonRow: View {
    @ObservedObject var person: SplitPerson
    let canRemove: Bool
    let themeColor: Color
    let onRename: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            PersonAvatar(name: person.displayName, color: themeColor.opacity(0.85), size: 36)
            Text(person.displayName).font(.headline).lineLimit(1)
            Spacer(minLength: 0)
            Menu {
                Button(action: onRename) {
                    Label(L10n.isZh ? "修改名字" : "Rename", systemImage: "pencil")
                }
                Button(role: .destructive, action: onRemove) {
                    Label(L10n.isZh ? "移除" : "Remove", systemImage: "person.badge.minus")
                }
                .disabled(!canRemove)
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(.secondary).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .tint(.primary)
            .accessibilityLabel(person.displayName)
            .accessibilityHint(L10n.isZh ? "修改名字或移除" : "Rename or remove")
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(minHeight: 68)
        .background(SplitPageStyle.card, in: RoundedRectangle(cornerRadius: 16))
    }
}

/// Whether someone shares the item, and what they pay so far.
private struct SplitSharerRow: View {
    @ObservedObject var person: SplitPerson
    @ObservedObject var session: SplitSession
    let itemID: UUID
    let themeColor: Color

    var body: some View {
        let shares = session.items.first { $0.id == itemID }?.involvedPersonIDs.contains(person.id) == true
        Button {
            session.togglePerson(person.id, inItem: itemID)
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        } label: {
            HStack(spacing: 12) {
                PersonAvatar(name: person.displayName, color: shares ? themeColor : Color(uiColor: .systemGray3), size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(person.displayName).font(.headline).lineLimit(1)
                    Text(session.finalTotal(for: person).formatted(.currency(code: L10n.currencyCode)))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 0)
                Image(systemName: shares ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(shares ? AnyShapeStyle(themeColor) : AnyShapeStyle(.tertiary))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 68)
            .background(SplitPageStyle.card, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(RoundedRectangle(cornerRadius: 16))
            .animation(.snappy(duration: 0.2), value: shares)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("share-chip-\(person.displayName)")
        .accessibilityAddTraits(shares ? .isSelected : [])
    }
}

/// Through the bill item by item. It waits until someone is chosen.
private struct SplitNextButton: View {
    @ObservedObject var session: SplitSession
    let shown: SplitPage
    let themeColor: Color
    let action: () -> Void

    var body: some View {
        let isWaiting = session.isUnshared(shown)
        Button(action: action) {
            Text(session.page(after: shown) == .total ? (L10n.isZh ? "小费与总计" : "Tip & Total") : (L10n.isZh ? "下一项" : "Next Item"))
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
        }
        .buttonStyle(.borderedProminent)
        .tint(themeColor)
        .disabled(isWaiting)
        .opacity(isWaiting ? 0.45 : 1)
        .accessibilityIdentifier("split-next")
    }
}

/// What everyone pays, on the half of a propped phone that everyone can see.
private struct SplitTotalsBoard: View {
    @ObservedObject var session: SplitSession
    @Binding var expandedPersonID: UUID?
    let themeColor: Color
    let onRecord: (SplitPerson) -> Void

    var body: some View {
        VStack(spacing: 8) {
            ScrollView {
                SplitPeopleTotals(session: session, expandedPersonID: $expandedPersonID, themeColor: themeColor, columns: 2, onRecord: onRecord)
            }
            .scrollBounceBehavior(.basedOnSize)
            SplitGrandTotal(session: session, themeColor: themeColor)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(SplitPageStyle.card, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
