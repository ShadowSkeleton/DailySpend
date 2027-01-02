import SwiftUI

struct SplitBillEvenlyView: View {
    var themeColor: Color
    @Binding var resetTrigger: Bool
    // 新增：完成后的回调，用于跳转回首页
    var onFinish: (() -> Void)?
    var onUpdateReceiptData: ((ReceiptData) -> Void)?
    var onRequestShare: (() -> Void)?
    /// While a receipt is read.
    var onReading: ((Bool) -> Void)?
    var onRecord: ((SplitRecord) -> Void)?
    var isPreparingShare = false
    /// What the tab keeps free at the top of the first of two pages.
    var headerHeight: CGFloat = 0

    @Environment(\.devicePosture) private var posture
    @Environment(\.dynamicTypeSize) private var typeSize

    // FIXED: Use String for TextField to avoid number formatting commit issues
    @State private var totalAmountText: String = ""
    @State private var peopleCount: Int = 2
    
    // Tip States
    @State private var tipSelection: Int = TipPreset.defaultSelection
    @State private var customTipPercentage: Int?
    @State private var customFixedTip: Double?
    
    @FocusState private var isAmountFocused: Bool

    // Receipt scanning
    @State private var scanner = ReceiptScanController()
    @State private var scannedDraft: ReceiptDraft?
    /// The scanned bill and its printed tip table, used while the total is unchanged.
    @State private var scannedTip: (bill: Money, guide: ScannedTipGuide)?
    
    
    // MARK: - Computed Values (derived from String input)
    
    private var totalAmount: Double {
        MoneyTextInput.parse(totalAmountText) ?? 0
    }

    private var totalAmountDisplayLength: Int {
        max(1, totalAmountText.count)
    }

    private var totalAmountFontSize: CGFloat {
        switch totalAmountDisplayLength {
        case ...6: 64
        case ...9: 50
        case ...12: 38
        default: 26
        }
    }

    private var totalAmountFieldWidth: CGFloat {
        min(270, max(48, CGFloat(totalAmountDisplayLength) * totalAmountFontSize * 0.64 + 8))
    }

    private var totalMoney: Money { Money(totalAmount) }

    private var tipMoney: Money {
        if tipSelection == TipPreset.fixedAmount {
            return Money(customFixedTip ?? 0)
        }
        if tipSelection == TipPreset.undecided { return .zero }
        let percentage = tipSelection == TipPreset.customPercentage ? (customTipPercentage ?? 0) : tipSelection
        return tipCalculator.tip(percent: percentage)
    }

    private var tipCalculator: TipCalculator {
        guard let scannedTip, scannedTip.bill == totalMoney else {
            return TipCalculator(beforeTax: totalMoney, afterTax: totalMoney)
        }
        return TipCalculator(beforeTax: scannedTip.guide.beforeTax, afterTax: totalMoney,
                             suggestions: scannedTip.guide.suggestions,
                             receiptBasis: scannedTip.guide.basis)
    }

    private var tipAmount: Double {
        tipMoney.amount
    }

    private var grandTotalMoney: Money { totalMoney + tipMoney }

    private var grandTotal: Double { grandTotalMoney.amount }

    private var allocatedAmounts: [Money] {
        Money.splitEvenly(grandTotalMoney, among: peopleCount)
    }

    private var perPerson: Double {
        allocatedAmounts.first?.amount ?? 0
    }

    private var hasUnevenRemainder: Bool {
        Set(allocatedAmounts.map(\.minorUnits)).count > 1
    }

    private var allocationSummary: String {
        let groups = Dictionary(grouping: allocatedAmounts, by: \.minorUnits)
            .map { (amount: $0.key, count: $0.value.count) }
            .sorted { $0.amount > $1.amount }

        guard groups.count > 1 else {
            return L10n.isZh
                ? "每人支付 \(perPerson.formatted(.currency(code: L10n.currencyCode)))"
                : "Each pays \(perPerson.formatted(.currency(code: L10n.currencyCode)))"
        }

        return groups.map { group in
            let formatted = Money(minorUnits: group.amount).amount.formatted(.currency(code: L10n.currencyCode))
            return L10n.isZh
                ? "\(group.count) 人支付 \(formatted)"
                : "\(group.count) pay \(formatted)"
        }.joined(separator: " • ")
    }

    private var canSettle: Bool {
        guard ExpenseInputValidator.isValidLineItemAmount(totalAmount) else { return false }
        if tipSelection == TipPreset.fixedAmount {
            return customFixedTip.map(ExpenseInputValidator.isValidLineItemAmount) ?? false
        }
        return customTipPercentage.map { $0 >= 0 } ?? true
    }

    private var validationMessage: String? {
        guard totalAmountText.isEmpty || ExpenseInputValidator.isValidLineItemAmount(totalAmount) else {
            return L10n.isZh ? "请输入大于 0 的账单总额" : "Enter a bill total greater than zero."
        }
        if tipSelection == TipPreset.fixedAmount, !(customFixedTip.map(ExpenseInputValidator.isValidLineItemAmount) ?? false) {
            return L10n.isZh ? "请输入大于 0 的固定小费" : "Enter a fixed tip greater than zero."
        }
        if customTipPercentage.map({ $0 < 0 }) == true {
            return L10n.isZh ? "小费比例不能为负数" : "Tip percentage can’t be negative."
        }
        return nil
    }

    // New computed properties for record amount and note
    private var recordAmount: Double {
        allocatedAmounts.first?.amount ?? 0
    }
    
    private var recordNote: String {
        let summary = SplitNote.quick(total: grandTotalMoney, share: Money(recordAmount), people: peopleCount)
        guard let merchant = scannedDraft?.merchant, !merchant.isEmpty else { return summary }
        return "\(merchant)\n\(summary)"
    }
    
    var body: some View {
        Group {
            switch posture {
            case .compact:
                ScrollView {
                    VStack(spacing: 24) {
                        if let draft = scannedDraft {
                            ReceiptDraftBanner(draft: draft, context: .split, themeColor: themeColor) {
                                withAnimation { scannedDraft = nil }
                            }
                            .padding(.horizontal)
                        }
                        totalInputSection
                        controlsSection
                        resultSection
                    }
                }
            case .openFlat:
                FoldAwarePanes {
                    billPage
                } secondary: {
                    resultPage.padding(.top, InsightsPages.top).opensAsPage()
                }
            case .tabletop:
                // The result faces everyone; the bill is under the hand.
                FoldAwarePanes {
                    resultCard
                        .padding(.horizontal, 16)
                        .padding(.top, headerHeight)
                        .padding(.bottom, isAmountFocused ? 12 : 20)
                } secondary: {
                    proppedBill
                }
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .receiptScanning(scanner, themeColor: themeColor, progress: .firstPage)
        .onChange(of: scanner.isReading) { _, isReading in onReading?(isReading) }
        .receiptDropTarget(scanner, themeColor: themeColor, isEnabled: !isPreparingShare)
        .onChange(of: resetTrigger) { _, shouldReset in
            if shouldReset {
                withAnimation {
                    totalAmountText = ""
                    peopleCount = 2
                    tipSelection = TipPreset.defaultSelection
                    customTipPercentage = nil
                    customFixedTip = nil
                    scannedDraft = nil
                    scannedTip = nil
                    updateReceipt()
                }
                resetTrigger = false
            }
        }
        .onChange(of: tipSelection) { _, _ in updateReceipt() }
        .onChange(of: customTipPercentage) { _, _ in updateReceipt() }
        .onChange(of: customFixedTip) { _, _ in updateReceipt() }
        .onAppear {
            scanner.onDraft = applyScannedDraft
            updateReceipt()
        }
    }
    
    // MARK: - Subviews (Broken out to fix compiler timeout)
    
    /// The bill, its tip, and who shares it, on the first of two pages.
    private var billPage: some View {
        GeometryReader { page in
            ScrollView {
                VStack(spacing: 12) {
                    totalInputSection
                    controlsSection
                }
                .padding(.bottom, InsightsPages.bottom)
                // The total takes what the page has left. Larger text scrolls.
                .frame(minHeight: page.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(.top, headerHeight)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    /// The same on the lower half of a propped phone, with the buttons.
    private var proppedBill: some View {
        GeometryReader { half in
            let isTyping = half.size.height < DevicePosture.typingPage
            VStack(spacing: 12) {
                GeometryReader { page in
                    ScrollView {
                        HStack(alignment: .top, spacing: -20) {
                            totalInputSection.frame(maxHeight: .infinity)
                            controlsSection.frame(maxHeight: .infinity, alignment: .top)
                        }
                        .frame(minHeight: page.size.height, alignment: .top)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                if !isTyping { actionButtons.padding(.horizontal, 16) }
            }
            .padding(.top, isTyping ? 0 : 20)
            .padding(.bottom, 8)
        }
    }

    private var resultPage: some View {
        VStack(spacing: 16) {
            resultCard
            actionButtons
        }
        .padding(.horizontal, 16)
        .padding(.bottom, InsightsPages.bottom)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    /// What everyone pays, as large as a page of its own allows.
    private var resultCard: some View {
        VStack(spacing: 12) {
            resultAmount
            validationLabel
        }
        .padding(posture == .tabletop ? 12 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(themeColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 24))
        .draggableReceipt(cornerRadius: 24, themeColor: themeColor) { canSettle ? receiptData : nil }
    }

    /// On two pages, what a scan found is written under the total.
    private var hasNote: Bool { posture != .compact && scannedDraft != nil }

    private var totalInputSection: some View {
        VStack(spacing: posture == .tabletop || hasNote ? 10 : 16) {
            Text(L10n.isZh ? "账单总额" : "TOTAL BILL")
                .font(.caption).fontWeight(.bold).foregroundStyle(.secondary).tracking(2)
            
            HStack(alignment: .firstTextBaseline, spacing: 1) {
                Text(L10n.currencySymbol)
                    .font(.system(size: 34, weight: .semibold, design: .rounded))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("total-bill-currency")
                
                TextField("0", text: $totalAmountText)
                    .font(.system(size: totalAmountFontSize, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.leading)
                    .frame(width: totalAmountFieldWidth, alignment: .leading)
                    .keyboardType(.decimalPad)
                    .focused($isAmountFocused)
                    .foregroundStyle(themeColor)
                    .accessibilityLabel(L10n.isZh ? "账单总额" : "Total bill amount")
                    .accessibilityIdentifier("total-bill-amount")
                    .onChange(of: totalAmountText) { _, _ in
                        updateReceipt()
                    }
            }
            .frame(maxWidth: .infinity, alignment: .center)

            ReceiptScanButton(controller: scanner, themeColor: themeColor)

            // On two pages the scan's result belongs to the total it filled in.
            if hasNote, let draft = scannedDraft {
                ScannedTotalNote(draft: draft, themeColor: themeColor) {
                    withAnimation { scannedDraft = nil }
                }
            }
        }
        .padding(.vertical, posture == .tabletop || hasNote ? 14 : 24)
        .frame(maxWidth: .infinity, maxHeight: posture == .compact ? nil : .infinity)
        .background(
            RoundedRectangle(cornerRadius: 24)
                .fill(Color(uiColor: .systemBackground))
                .shadow(color: .black.opacity(0.04), radius: 10, x: 0, y: 3)
        )
        .padding(.horizontal)
    }
    
    private var controlsSection: some View {
        VStack(spacing: posture == .compact ? 24 : posture == .openFlat ? 14 : 10) {
            // People Count
            HStack {
                Label(L10n.isZh ? "参与人数" : "People", systemImage: "person.2.fill")
                    .font(.headline)
                Spacer()
                
                HStack(spacing: 16) {
                    Button(action: {
                        if peopleCount > 1 { peopleCount -= 1; updateReceipt() }
                    }) {
                        Image(systemName: "minus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(peopleCount > 1 ? .secondary : .tertiary)
                    }
                    .disabled(peopleCount <= 1)
                    .accessibilityLabel(L10n.isZh ? "减少参与者" : "Remove person")
                    
                    Text("\(peopleCount)")
                        .font(.title3)
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .frame(minWidth: 30)
                    
                    Button(action: {
                        peopleCount += 1; updateReceipt()
                    }) {
                        Image(systemName: "plus.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel(L10n.isZh ? "增加参与者" : "Add person")
                }
                .padding(8)
                .background(Color(uiColor: .tertiarySystemGroupedBackground))
                .cornerRadius(12)
            }
            
            Divider()
            
            TipSelector(selection: $tipSelection,
                        customPercentage: $customTipPercentage,
                        fixedAmount: $customFixedTip,
                        tipAmount: tipAmount,
                        themeColor: themeColor,
                        calculator: tipCalculator,
                        // One row leaves room for what the scan found.
                        columns: hasNote && posture == .openFlat && typeSize <= .large ? tipCalculator.percentages.count + 2 : 3,
                        isLow: posture == .tabletop)
        }
        .padding(posture == .compact ? 24 : posture == .openFlat ? 18 : 14)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .cornerRadius(24)
        .padding(.horizontal)
    }
    
    private var resultSection: some View {
        VStack(spacing: 20) {
            resultAmount
                .draggableReceipt(cornerRadius: 16, margin: 12, themeColor: themeColor) { canSettle ? receiptData : nil }
            validationLabel
            actionButtons
        }
        .padding(24)
        .padding(.bottom, 50)
    }

    /// Everyone reads it when the phone stands in the middle of the table.
    private var resultSize: CGFloat {
        switch posture {
        case .compact: 48
        case .openFlat: 60
        case .tabletop: 96
        }
    }

    private var resultAmount: some View {
        VStack(spacing: 8) {
            Text(hasUnevenRemainder ? (L10n.isZh ? "我的份额" : "YOUR SHARE") : (L10n.isZh ? "每人支付" : "PER PERSON"))
                .font(.caption).fontWeight(.bold).foregroundStyle(.secondary)
            
            Text(perPerson.formatted(.currency(code: L10n.currencyCode)))
                .font(.system(size: resultSize, weight: .black, design: .rounded))
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.4)

            Text(allocationSummary)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if posture != .compact, canSettle {
                Text(L10n.isZh ? "总计 \(grandTotal.formatted(.currency(code: L10n.currencyCode))) · \(peopleCount) 人"
                               : "Total \(grandTotal.formatted(.currency(code: L10n.currencyCode))) · \(peopleCount) \(peopleCount == 1 ? "person" : "people")")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if tipSelection == TipPreset.undecided {
                Text(L10n.isZh ? "未含小费" : "Before tip")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(themeColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(themeColor.opacity(0.12), in: Capsule())
            }
        }
    }

    @ViewBuilder
    private var validationLabel: some View {
        if let validationMessage {
            Label(validationMessage, systemImage: "exclamationmark.triangle.fill")
                .font(.footnote)
                .foregroundStyle(.orange)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var actionButtons: some View {
        HStack(spacing: 16) {
            // Share Button
            Button(action: { onRequestShare?() }) {
                if posture == .tabletop {
                    Label(L10n.isZh ? "导出收据" : "Share Receipt", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                } else {
                    Image(systemName: "square.and.arrow.up")
                        .frame(width: 60, height: 56)
                }
            }
            .buttonStyle(.bordered)
            .tint(themeColor)
            .disabled(!canSettle || isPreparingShare)
            .opacity(canSettle && !isPreparingShare ? 1 : 0.45)
            .accessibilityLabel(L10n.isZh ? "分享分账收据" : "Share split receipt")
            .accessibilityHint(isPreparingShare
                ? (L10n.isZh ? "正在准备收据" : "Preparing receipt")
                : (L10n.isZh ? "分享完整分账收据" : "Shares the completed split receipt."))
            
            // Record Button - opens the dedicated sheet
            Button(action: record) {
                HStack {
                    Image(systemName: "square.and.pencil")
                    Text(L10n.isZh ? "记录我的份额" : "Record My Share")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
            }
            .buttonStyle(.borderedProminent)
            .tint(themeColor)
            .disabled(!canSettle)
            .opacity(canSettle ? 1 : 0.45)
        }
    }

    private func record() {
        onRecord?(SplitRecord(amount: recordAmount, note: recordNote, category: scannedDraft?.category ?? "Food", date: scannedDraft?.date) {
            // 几乎立刻跳转回主页 (0.1秒只是为了等待Sheet关闭动画开始)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                onFinish?()
            }

            // 在跳转完成后（0.6秒后），在后台默默清空表单
            // 这样用户就完全看不到数字归零的过程了
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                resetTrigger = true
            }
        })
    }

    private func applyScannedDraft(_ draft: ReceiptDraft) {
        guard let bill = draft.billBeforeTip else {
            scanner.errorMessage = ReceiptReadingError.nothingFound.errorDescription
            return
        }
        // Two pages take it in under the receipt, and come back finished.
        withAnimation(scanner.isReading && posture != .compact ? nil : .default) {
            // Format with the person's own decimal separator, also one chosen in
            // Settings, so the parser reads the cents back exactly.
            totalAmountText = NumberField.text(for: bill.amount, minimumFractionDigits: 2, isGrouped: false)
            if let tip = draft.tip, tip > .zero {
                tipSelection = TipPreset.fixedAmount
                customFixedTip = tip.amount
            } else if let selection = TipPreset.selection(after: draft) {
                tipSelection = selection
            }
            scannedDraft = draft
            let tax = draft.tax.flatMap { $0 > .zero && bill - $0 > .zero ? $0 : nil } ?? .zero
            scannedTip = (bill, ScannedTipGuide(beforeTax: bill - tax, tax: tax,
                                                suggestions: draft.suggestedTips, basis: draft.suggestedTipBasis))
        }
        isAmountFocused = false
        updateReceipt()
    }

    private func updateReceipt() { onUpdateReceiptData?(receiptData) }

    private var receiptData: ReceiptData {
        ReceiptData(
            title: scannedDraft?.merchant ?? (L10n.isZh ? "平摊模式" : "Evenly Split"),
            // The headline already says what each person pays.
            items: [.integer(L10n.isZh ? "人数" : "People", peopleCount)],
            subtotal: totalAmount > 0 ? totalAmount : nil,
            tax: 0,
            tip: tipAmount,
            total: grandTotal,
            footer: "Split by \(peopleCount) • Generated by DailySpend",
            date: scannedDraft?.date,
            highlight: ReceiptHighlight(
                label: hasUnevenRemainder ? (L10n.isZh ? "我的份额" : "My share") : (L10n.isZh ? "每人支付" : "Each pays"),
                amount: perPerson,
                caption: hasUnevenRemainder ? allocationSummary : (L10n.isZh
                    ? "总计 \(grandTotal.formatted(.currency(code: L10n.currencyCode))) · \(peopleCount) 人"
                    : "Total \(grandTotal.formatted(.currency(code: L10n.currencyCode))) · \(peopleCount) \(peopleCount == 1 ? "person" : "people")"))
        )
    }
}
