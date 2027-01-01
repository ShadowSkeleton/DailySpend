import SwiftUI
import Combine

enum SplitBasketFocusField: Hashable {
    case itemName, itemPrice, tax
}

/// Splits a bill item by item. Everyone's items live in one list; tapping
/// names on an item chooses who shares it, so a personal item is simply an
/// item with one name selected.
struct SplitBillBasketView: View {
    var themeColor: Color
    @Binding var resetTrigger: Bool
    var onUpdateReceiptData: ((ReceiptData) -> Void)?
    var onRequestShare: (() -> Void)?
    /// While a receipt is read.
    var onReading: ((Bool) -> Void)?
    var onRecord: ((SplitRecord) -> Void)?
    var isPreparingShare = false
    /// What the tab keeps free at the top of the first of two pages.
    var headerHeight: CGFloat = 0

    @Environment(\.devicePosture) private var posture
    /// What the second page shows.
    @State private var page = SplitPage.people
    @StateObject private var session = SplitSession()
    @State private var scanner = ReceiptScanController()
    @State private var scanStatus = ReceiptIntelligenceStatus.current
    @State private var scannedDraft: ReceiptDraft?
    @State private var draftAwaitingChoice: ReceiptDraft?

    // UI State
    @State private var expandedPersonID: UUID?
    @State private var personEditor: PersonEditor?
    @State private var personNameDraft = ""

    // New Item Input State
    @State private var newItemName = ""
    @State private var newItemPrice: Double?
    @FocusState private var focusedField: SplitBasketFocusField?
    /// iOS puts the keyboard away when the phone folds. That is not moving on,
    /// so the item being typed stays in its row.
    @State private var typing = FoldedWhileTyping()
    @State private var typedNumbers = TypedNumbers()
    @Environment(\.isDuo) private var isDuo
    @State private var addedByLeaving: (id: UUID, name: String, price: Double)?


    private enum PersonEditor: Identifiable {
        case add
        case rename(SplitPerson)

        var id: String {
            switch self {
            case .add: "add"
            case .rename(let person): person.id.uuidString
            }
        }
    }

    var body: some View {
        Group {
            if posture == .compact {
                ScrollView {
                    VStack(spacing: 20) {
                        scanSection.simultaneousGesture(finishItemOnTap)
                        peopleSection.simultaneousGesture(finishItemOnTap)
                        itemsSection
                        SplitTotalsCard(session: session, focusedField: $focusedField, themeColor: themeColor)
                            .padding(.horizontal)
                            .simultaneousGesture(finishItemOnTap)
                        SplitPeopleTotals(session: session, expandedPersonID: $expandedPersonID, themeColor: themeColor, onRecord: record)
                            .padding(.horizontal)
                            .simultaneousGesture(finishItemOnTap)
                        SplitShareButton(session: session, isPreparing: isPreparingShare, themeColor: themeColor, onShare: share)
                            .padding(.horizontal, 24)
                            .padding(.bottom, 50)
                    }
                    .padding(.top, 8)
                }
            } else {
                SplitItemPages(session: session, page: $page, draft: scannedDraft, scanStatus: scanStatus, scanner: scanner,
                               expandedPersonID: $expandedPersonID, newItemName: $newItemName, newItemPrice: $newItemPrice,
                               focusedField: $focusedField, canAddItem: hasPendingItem, isPreparingShare: isPreparingShare,
                               headerHeight: headerHeight, themeColor: themeColor,
                               onAddItem: addItem, onAddPerson: addPerson, onRename: rename, onRemoveItem: removeItem,
                               onDismissDraft: { withAnimation { scannedDraft = nil } }, onRecord: record, onShare: share,
                               finishItem: finishItemOnTap, question: ScannedItemsQuestion(draft: $draftAwaitingChoice, onChoose: apply))
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Color(uiColor: .systemGroupedBackground))
        .receiptScanning(scanner, themeColor: themeColor, progress: .firstPage)
        .onChange(of: scanner.isReading) { _, isReading in onReading?(isReading) }
        .receiptDropTarget(scanner, themeColor: themeColor, isEnabled: draftAwaitingChoice == nil && !isPreparingShare)
        .modifier(ScannedItemsQuestion(draft: $draftAwaitingChoice, isAsked: posture == .compact, onChoose: apply))
        .alert(personEditorTitle, isPresented: Binding(get: { personEditor != nil }, set: { if !$0 { personEditor = nil } })) {
            TextField(L10n.isZh ? "名字" : "Name", text: $personNameDraft)
                .textInputAutocapitalization(.words)
            Button(L10n.cancel, role: .cancel) { personEditor = nil }
            Button(L10n.save) { commitPersonEditor() }
        }
        .onChange(of: resetTrigger) { _, shouldReset in
            if shouldReset {
                withAnimation {
                    session.reset()
                    scannedDraft = nil
                    expandedPersonID = nil
                    page = .people
                    updateReceipt()
                }
                resetTrigger = false
            }
        }
        .onAppear {
            scanStatus = .current
            scanner.onDraft = handleScannedDraft
            updateReceipt()
        }
        .onChange(of: session.taxAmount) { _, _ in updateReceipt() }
        // A typed item is added when the person moves on, so forgetting the
        // + button never loses it.
        .onChange(of: focusedField) { oldField, newField in
            let wasEditingItem = oldField == .itemName || oldField == .itemPrice
            let isEditingItem = newField == .itemName || newField == .itemPrice
            if isEditingItem {
                typing.stopped = nil
                addedByLeaving = nil
            } else if wasEditingItem {
                typing.stopped = Date()
                guard typing.moment == nil, let price = newItemPrice else { return }
                let name = newItemName
                if commitPendingItem(), let item = session.items.last { addedByLeaving = (item.id, name, price) }
            }
        }
        .onChange(of: posture) { _, _ in
            typing.folded = Date()
            typedNumbers.folded = Date()
            if typing.moment != nil, let item = addedByLeaving {
                session.removeItem(id: item.id)
                (newItemName, newItemPrice) = (item.name, item.price)
                addedByLeaving = nil
            }
        }
        .modifier(TypingThroughFolding(field: focusedField) { focusedField = $0 })
        .environment(\.typedNumbers, isDuo ? typedNumbers : nil)
        .onReceive(session.objectWillChange) { _ in
            DispatchQueue.main.async { updateReceipt() }
        }
    }

    // MARK: - Sections

    private var cardBackground: some ShapeStyle {
        Color(uiColor: .secondarySystemGroupedBackground)
    }

    @ViewBuilder
    private var scanSection: some View {
        if let draft = scannedDraft {
            ReceiptDraftBanner(draft: draft, context: .split, themeColor: themeColor) {
                withAnimation { scannedDraft = nil }
            }
            .padding(.horizontal)
        } else {
            SplitScanPrompt(status: scanStatus, scanner: scanner, themeColor: themeColor)
                .padding(.horizontal)
        }
    }

    private var peopleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label(L10n.isZh ? "参与者" : "People", systemImage: "person.2.fill")
                    .font(.headline)
                Spacer()
                Text("\(session.people.count)")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

            FlowLayout(spacing: 8) {
                ForEach(session.people) { person in
                    PersonMenuChip(person: person, themeColor: themeColor, canRemove: session.canRemovePerson,
                                   onRename: { rename(person) },
                                   onRemove: {
                                       withAnimation { session.removePerson(id: person.id) }
                                   })
                }
                SplitAddPersonButton(themeColor: themeColor, action: addPerson)
            }
        }
        .padding(16)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }

    private var itemsSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Label(L10n.isZh ? "项目" : "Items", systemImage: "list.bullet.rectangle.portrait.fill")
                        .font(.headline)
                    Spacer()
                    if !session.items.isEmpty {
                        Text(session.sessionSubtotal.formatted(.currency(code: L10n.currencyCode)))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }
                Text(L10n.isZh ? "点选名字来选择谁分摊每一项。只选一人即为个人项目。" : "Tap names to choose who shares each item. One name makes it personal.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)

            ForEach(session.items) { item in
                Divider().padding(.leading, 16)
                SplitItemRow(item: item, session: session, themeColor: themeColor) {
                    withAnimation { session.removeItem(id: item.id) }
                }
                .simultaneousGesture(finishItemOnTap)
            }

            Divider()
            SplitAddItemRow(name: $newItemName, price: $newItemPrice, focusedField: $focusedField, canAdd: hasPendingItem, themeColor: themeColor, onAdd: addItem)
            .padding(16)
            .background(Color(uiColor: .tertiarySystemGroupedBackground).opacity(0.3))
        }
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .padding(.horizontal)
    }

    // MARK: - Logic Methods

    private func addPerson() {
        personNameDraft = ""
        personEditor = .add
    }

    private func rename(_ person: SplitPerson) {
        personNameDraft = person.name
        personEditor = .rename(person)
    }

    private func removeItem(_ item: SplitItem) {
        withAnimation {
            page = session.page(removing: item.id)
            session.removeItem(id: item.id)
        }
    }

    private func record(_ person: SplitPerson) {
        commitPendingItem()
        UIApplication.dismissKeyboard()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            // Use the freshest computed value when the sheet opens.
            onRecord?(SplitRecord(amount: session.finalTotal(for: person), note: session.generateNote(for: person),
                                  category: "Food", date: scannedDraft?.date))
        }
    }

    private func share() {
        commitPendingItem()
        // At once: the item just added belongs on the receipt, too.
        updateReceipt()
        onRequestShare?()
    }

    /// Tapping anywhere outside the add row finishes the item being typed,
    /// like tapping outside a form closes its keyboard.
    private var finishItemOnTap: some Gesture {
        TapGesture().onEnded {
            if isEditingNewItem { focusedField = nil }
        }
    }

    private var isEditingNewItem: Bool {
        focusedField == .itemName || focusedField == .itemPrice
    }

    private var hasPendingItem: Bool {
        newItemPrice.map(ExpenseInputValidator.isValidLineItemAmount) ?? false
    }

    /// Adds the item and keeps the cursor in the add row for the next one.
    private func addItem() {
        guard commitPendingItem() else { return }
        focusedField = .itemName
        // Its people are asked for on the second page.
        if let item = session.items.last { page = .item(item.id) }
    }

    /// Adds the typed item, if it has a price, and clears the add row.
    @discardableResult
    private func commitPendingItem() -> Bool {
        guard let price = newItemPrice, hasPendingItem else { return false }
        withAnimation { session.addItem(name: newItemName.trimmingCharacters(in: .whitespacesAndNewlines), price: price) }
        newItemName = ""
        newItemPrice = nil
        return true
    }

    private var personEditorTitle: String {
        switch personEditor {
        case .rename: L10n.isZh ? "修改名字" : "Rename"
        default: L10n.isZh ? "添加参与者" : "Add Person"
        }
    }

    private func commitPersonEditor() {
        let name = personNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        switch personEditor {
        case .add:
            withAnimation { session.addPerson(name: name.isEmpty ? session.nextPersonPlaceholder : name) }
        case .rename(let person):
            if !name.isEmpty { session.renamePerson(id: person.id, to: name) }
        case nil:
            break
        }
        personEditor = nil
    }

    private func handleScannedDraft(_ draft: ReceiptDraft) {
        guard !draft.items.isEmpty else {
            scanner.errorMessage = L10n.isZh
                ? "没能从这张收据中读取项目。你可以用“快速平分”按总额分账，或手动添加项目。"
                : "Items couldn’t be read from this receipt. Use Quick Split with the total, or add items yourself."
            return
        }
        if session.items.isEmpty {
            apply(draft, replacingItems: true)
        } else {
            draftAwaitingChoice = draft
        }
    }

    private func apply(_ draft: ReceiptDraft, replacingItems: Bool) {
        // Two pages take it in under the receipt, and come back finished.
        withAnimation(scanner.isReading && posture != .compact ? nil : .default) {
            session.apply(draft, replacingItems: replacingItems)
            scannedDraft = draft
            page = .scan
        }
        draftAwaitingChoice = nil
    }

    // MARK: - Receipt Update (Detailed Version)

    private func updateReceipt() {
        onUpdateReceiptData?(session.makeReceiptData())
    }
}

// MARK: - Subcomponents

/// Asks what to do with a second receipt. It points at the view it belongs to.
struct ScannedItemsQuestion: ViewModifier {
    @Binding var draft: ReceiptDraft?
    var isAsked = true
    let onChoose: (_ draft: ReceiptDraft, _ replacingItems: Bool) -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            L10n.isZh ? "已有项目" : "This bill already has items",
            isPresented: Binding(get: { isAsked && draft != nil }, set: { if !$0 { draft = nil } }),
            titleVisibility: .visible
        ) {
            Button(L10n.isZh ? "替换现有项目" : "Replace Items", role: .destructive) {
                if let draft { onChoose(draft, true) }
            }
            Button(L10n.isZh ? "添加到现有项目" : "Add to Items") {
                if let draft { onChoose(draft, false) }
            }
            Button(L10n.cancel, role: .cancel) { draft = nil }
        } message: {
            Text(L10n.isZh ? "要用收据中的项目替换现有项目，还是添加到列表中？" : "Replace the current items with this receipt, or add its items to the list?")
        }
    }
}

struct SplitAddPersonButton: View {
    let themeColor: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(L10n.isZh ? "添加" : "Add", systemImage: "plus")
                .font(.footnote.weight(.semibold))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .foregroundStyle(themeColor)
                .overlay(Capsule().strokeBorder(themeColor.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4])))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.isZh ? "添加参与者" : "Add person")
        .accessibilityIdentifier("split-add-person")
    }
}

/// Adds an item by hand. A price is enough.
struct SplitAddItemRow: View {
    @Binding var name: String
    @Binding var price: Double?
    var focusedField: FocusState<SplitBasketFocusField?>.Binding
    let canAdd: Bool
    let themeColor: Color
    let onAdd: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            TextField(L10n.isZh ? "项目名称" : "Item name", text: $name)
                .submitLabel(canAdd ? .done : .next)
                .focused(focusedField, equals: .itemName)
                .onSubmit { canAdd ? onAdd() : (focusedField.wrappedValue = .itemPrice) }
                .accessibilityIdentifier("split-item-name")

            HStack(spacing: 2) {
                Text(L10n.currencySymbol).font(.caption).foregroundStyle(.secondary)
                NumberField("0", value: $price, keptAs: "item price")
                    .keyboardType(.decimalPad)
                    .focused(focusedField, equals: .itemPrice)
                    .frame(width: 64)
                    .accessibilityLabel(L10n.isZh ? "项目价格" : "Item price")
                    .accessibilityIdentifier("split-item-price")
            }
            .padding(8)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 8))

            Button(action: onAdd) {
                Image(systemName: "plus.circle.fill")
                    .font(.title)
                    .foregroundStyle(themeColor)
            }
            .disabled(!canAdd)
            .accessibilityLabel(L10n.isZh ? "添加项目" : "Add item")
            .accessibilityIdentifier("split-add-item")
        }
    }
}

/// Tax, tip, anything still missing, and what it all comes to.
struct SplitTotalsCard: View {
    @ObservedObject var session: SplitSession
    var focusedField: FocusState<SplitBasketFocusField?>.Binding
    let themeColor: Color
    var showsTotal = true
    var tipColumns = 3
    var isLow = false

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Label(L10n.isZh ? "税费" : "Tax", systemImage: "building.columns.fill")
                    .font(.headline)
                Spacer()
                HStack(spacing: 4) {
                    Text(L10n.currencySymbol).foregroundStyle(.secondary)
                    NumberField("0", value: $session.taxAmount, keptAs: "tax")
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .focused(focusedField, equals: .tax)
                        .accessibilityLabel(L10n.isZh ? "税费金额" : "Tax amount")
                }
                .frame(width: 110)
                .padding(8)
                .background(Color(uiColor: .tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
            }

            Divider()

            TipSelector(selection: $session.tipSelection,
                        customPercentage: $session.customTipPercentage,
                        fixedAmount: $session.customFixedTip,
                        tipAmount: session.totalTipAmount,
                        themeColor: themeColor,
                        calculator: session.tipCalculator,
                        columns: tipColumns,
                        isLow: isLow)

            if showsTotal || session.settlementValidationMessage != nil { Divider() }

            if let message = session.settlementValidationMessage {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel(message)
            }

            if showsTotal { SplitGrandTotal(session: session, themeColor: themeColor) }
        }
        .padding(20)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
    }
}

struct SplitGrandTotal: View {
    @ObservedObject var session: SplitSession
    let themeColor: Color

    var body: some View {
        HStack {
            Text(L10n.isZh ? "总计" : "Grand Total")
                .font(.title3).fontWeight(.bold)
            Spacer()
            Text(session.grandTotal.formatted(.currency(code: L10n.currencyCode)))
                .font(.title2).fontWeight(.heavy)
                .foregroundStyle(themeColor)
                .contentTransition(.numericText())
        }
    }
}

struct SplitPeopleTotals: View {
    @ObservedObject var session: SplitSession
    @Binding var expandedPersonID: UUID?
    let themeColor: Color
    var columns = 1
    let onRecord: (SplitPerson) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.isZh ? "每人应付" : "Each Person Pays")
                .font(.headline)
                .padding(.horizontal, 4)
            if columns == 1 {
                cards
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: columns), spacing: 12) { cards }
            }
        }
    }

    private var cards: some View {
        ForEach(session.people) { person in
            PersonTotalCard(
                person: person,
                session: session,
                isExpanded: expandedPersonID == person.id,
                themeColor: themeColor,
                canRecord: session.isReadyToSettle,
                onToggle: {
                    withAnimation(.snappy) {
                        expandedPersonID = expandedPersonID == person.id ? nil : person.id
                    }
                },
                onRecord: { onRecord(person) }
            )
            .draggableReceipt(cornerRadius: 16, themeColor: themeColor) {
                session.isReadyToSettle ? session.makeReceiptData(for: person) : nil
            }
        }
    }
}

struct SplitShareButton: View {
    @ObservedObject var session: SplitSession
    let isPreparing: Bool
    let themeColor: Color
    let onShare: () -> Void

    var body: some View {
        Button(action: onShare) {
            HStack {
                Image(systemName: "square.and.arrow.up")
                Text(L10n.isZh ? "导出收据" : "Share Receipt")
            }
            .font(.headline)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
        }
        .buttonStyle(.borderedProminent)
        .tint(themeColor)
        .disabled(!session.isReadyToSettle || isPreparing)
        .opacity(session.isReadyToSettle && !isPreparing ? 1 : 0.45)
        .accessibilityLabel(L10n.isZh ? "分享分账收据" : "Share split receipt")
        .accessibilityHint(isPreparing
            ? (L10n.isZh ? "正在准备收据" : "Preparing receipt")
            : (session.settlementValidationMessage ?? "Shares the completed receipt."))
    }
}

private struct PersonMenuChip: View {
    @ObservedObject var person: SplitPerson
    let themeColor: Color
    let canRemove: Bool
    let onRename: () -> Void
    let onRemove: () -> Void

    var body: some View {
        Menu {
            Button(action: onRename) {
                Label(L10n.isZh ? "修改名字" : "Rename", systemImage: "pencil")
            }
            Button(role: .destructive, action: onRemove) {
                Label(L10n.isZh ? "移除" : "Remove", systemImage: "person.badge.minus")
            }
            .disabled(!canRemove)
        } label: {
            HStack(spacing: 6) {
                PersonAvatar(name: displayName, color: themeColor.opacity(0.85), size: 22)
                Text(displayName)
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
                    .foregroundStyle(.primary)
            }
            .padding(.leading, 4)
            .padding(.trailing, 12)
            .padding(.vertical, 4)
            .background(Color(uiColor: .tertiarySystemFill), in: Capsule())
        }
        .tint(.primary)
        .accessibilityLabel(displayName)
        .accessibilityHint(L10n.isZh ? "修改名字或移除" : "Rename or remove")
    }

    private var displayName: String {
        let trimmed = person.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (L10n.isZh ? "未命名" : "Guest") : trimmed
    }
}

struct SplitItemRow: View {
    let item: SplitItem
    @ObservedObject var session: SplitSession
    let themeColor: Color
    var onDelete: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name.isEmpty ? (L10n.isZh ? "项目" : "Item") : item.name)
                        .fontWeight(.medium)
                    Text(session.sharing(of: item))
                        .font(.caption)
                        .foregroundStyle(sharers.isEmpty ? Color.orange : Color.secondary)
                        .monospacedDigit()
                }
                Spacer()
                Button(action: onDelete) {
                    Image(systemName: "trash").foregroundStyle(.red.opacity(0.6))
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(L10n.isZh ? "删除项目" : "Delete item")
            }

            FlowLayout(spacing: 6) {
                ForEach(session.people) { person in
                    PersonToggleChip(title: person.displayName,
                                     isSelected: item.involvedPersonIDs.contains(person.id),
                                     themeColor: themeColor) {
                        session.togglePerson(person.id, inItem: item.id)
                    }
                }
                // A plain action, not another chip, so only people are ever
                // highlighted and "everyone" is never shown twice.
                if session.people.count > 1 {
                    Button(isEveryone ? (L10n.isZh ? "清除" : "Clear") : (L10n.isZh ? "全选" : "Select All")) {
                        session.toggleEveryone(inItem: item.id)
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(themeColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 7)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("item-select-all")
                }
            }
        }
        .padding(16)
    }

    private var sharers: [SplitPerson] { session.peopleIncluded(in: item) }

    private var isEveryone: Bool { session.isEveryoneIncluded(in: item) }
}

extension SplitPerson {
    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (L10n.isZh ? "未命名" : "Guest") : trimmed
    }
}

extension SplitSession {
    /// Who shares the item, in words: "Everyone · $10.00 each", "Alex only".
    func sharing(of item: SplitItem) -> String {
        let sharers = peopleIncluded(in: item)
        let price = item.price.formatted(.currency(code: L10n.currencyCode))
        let count = sharers.count
        guard count > 0 else {
            return L10n.isZh ? "\(price) · 请选择谁分摊" : "\(price) · Choose who shares this"
        }
        guard count > 1 else {
            let name = sharers[0].displayName
            return people.count > 1 ? (L10n.isZh ? "\(price) · 仅\(name)" : "\(price) · \(name) only") : price
        }
        let shares = Money.splitEvenly(Money(item.price), among: count)
        let each = shares[0].amount.formatted(.currency(code: L10n.currencyCode))
        // When cents don't divide evenly the first share is one cent larger.
        let prefix = shares.first == shares.last ? "" : "~"
        let who: String
        if isEveryoneIncluded(in: item) {
            who = L10n.isZh ? "所有人" : "Everyone"
        } else if count == 2 {
            who = L10n.isZh ? "\(sharers[0].displayName)和\(sharers[1].displayName)"
                            : "\(sharers[0].displayName) & \(sharers[1].displayName)"
        } else {
            who = L10n.isZh ? "\(count) 人" : "\(count) people"
        }
        return L10n.isZh ? "\(price) · \(who) · 每人 \(prefix)\(each)" : "\(price) · \(who) · \(prefix)\(each) each"
    }
}

struct PersonTotalCard: View {
    @ObservedObject var person: SplitPerson
    @ObservedObject var session: SplitSession
    var isExpanded: Bool
    var themeColor: Color
    var canRecord: Bool
    var onToggle: () -> Void
    var onRecord: () -> Void

    var body: some View {
        let shares = session.itemShares(for: person.id)
        VStack(spacing: 0) {
            // Header
            Button(action: onToggle) {
                HStack(spacing: 12) {
                    PersonAvatar(name: displayName, color: themeColor.opacity(0.85), size: 36)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(displayName)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        Text(shares.isEmpty
                             ? (L10n.isZh ? "暂无项目" : "No items yet")
                             : (L10n.isZh ? "\(shares.count) 项" : "\(shares.count) \(shares.count == 1 ? "item" : "items")"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text(session.finalTotal(for: person).formatted(.currency(code: L10n.currencyCode)))
                        .font(.headline)
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .contentTransition(.numericText())

                    Image(systemName: "chevron.right")
                        .font(.caption).foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                }
                .padding(16)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L10n.isZh ? "显示明细" : "Shows this person’s items")

            // Expanded
            if isExpanded {
                Divider()
                VStack(spacing: 0) {
                    ForEach(shares) { share in
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(share.name.isEmpty ? (L10n.isZh ? "项目" : "Item") : share.name)
                                    .font(.subheadline)
                                if share.isShared {
                                    Text(L10n.isZh ? "\(share.peopleCount) 人分摊" : "Shared by \(share.peopleCount)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                            Text(share.share.amount.formatted(.currency(code: L10n.currencyCode)))
                                .font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }

                    let extras = session.taxAndTip(for: person)
                    if extras > 0 {
                        HStack {
                            Text(TipPreset.extrasLabel(hasTip: session.hasTip))
                                .font(.subheadline).italic()
                                .foregroundStyle(themeColor)
                            Spacer()
                            Text(extras.formatted(.currency(code: L10n.currencyCode)))
                                .font(.subheadline).monospacedDigit().foregroundStyle(themeColor)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }

                    Divider().padding(.top, 4)

                    HStack {
                        Spacer()
                        Button(action: onRecord) {
                            HStack {
                                Image(systemName: "square.and.pencil")
                                Text(L10n.isZh ? "记录为支出" : "Record as Expense")
                            }
                            .font(.subheadline).fontWeight(.bold)
                            .padding(.vertical, 8)
                            .padding(.horizontal, 16)
                            .background(themeColor.opacity(0.1))
                            .foregroundStyle(themeColor)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .disabled(!canRecord)
                        .opacity(canRecord ? 1 : 0.4)
                    }
                    .padding(12)
                }
            }
        }
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 16))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var displayName: String {
        let trimmed = person.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? (L10n.isZh ? "未命名" : "Guest") : trimmed
    }
}
