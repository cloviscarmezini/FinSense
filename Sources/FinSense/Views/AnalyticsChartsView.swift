import SwiftUI
import Charts

// MARK: - Multidimensional Financial Analytics Center

public struct AnalyticsChartsView: View {
    @ObservedObject public var store: FinancialDataStore
    public var llmService: LocalLLMService?
    @Environment(\.colorScheme) private var colorScheme

    @State private var filter = AnalyticsFilterState()
    @State private var activeTab: AnalyticsLensTab = .cashFlow
    @State private var drillDownPayload: AnalyticsDrillDownPayload? = nil
    @State private var editingTransaction: FinancialTransaction? = nil
    @State private var showCategoryFilterPopover: Bool = false
    @State private var showSourceFilterPopover: Bool = false

    public init(store: FinancialDataStore, llmService: LocalLLMService? = nil) {
        self.store = store
        self.llmService = llmService
    }

    public var body: some View {
        let range = MultidimensionalAnalyticsEngine.resolveDateRange(
            for: filter,
            referenceDate: store.selectedMonth,
            store: store
        )
        let currentTxs = MultidimensionalAnalyticsEngine.filteredTransactions(
            in: (range.start, range.end),
            filter: filter,
            store: store
        )
        let compRange = MultidimensionalAnalyticsEngine.resolveComparisonRange(
            for: (range.start, range.end),
            mode: filter.comparisonMode,
            calendar: store.calendar
        )
        let comparisonTxs = compRange.map {
            MultidimensionalAnalyticsEngine.filteredTransactions(in: $0, filter: filter, store: store)
        }
        let kpis = MultidimensionalAnalyticsEngine.buildKPIs(
            for: activeTab,
            filter: filter,
            currentTxs: currentTxs,
            comparisonTxs: comparisonTxs,
            range: range,
            store: store
        )
        let synthesisChips = MultidimensionalAnalyticsEngine.buildSynthesisChips(
            filter: filter,
            currentTxs: currentTxs,
            comparisonTxs: comparisonTxs,
            referenceDate: range.end,
            store: store
        )

        HStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Header
                    HStack(alignment: .center, spacing: 14) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 10) {
                                Text("Gráficos & Analytics")
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                ProfileContextPillView(store: store)
                            }
                            Text("Central investigativa multidimensional • \(BRLFormatters.shortDate(range.start)) a \(BRLFormatters.shortDate(range.end))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        MonthNavigatorBar(store: store)
                    }

                    // 1. Global Persistent Filter Bar
                    globalFilterBar

                    // 2. 5 Analytical Lens Tabs
                    lensTabBar

                    // 3. 4 Contextual KPIs with Comparative Deltas
                    HStack(spacing: 12) {
                        ForEach(kpis) { kpi in
                            contextualKPICard(kpi)
                        }
                    }

                    // 4. Dynamic Synthesis Chips
                    if !synthesisChips.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(synthesisChips) { chip in
                                    HStack(spacing: 6) {
                                        Image(systemName: chip.icon)
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(Color(hex: chip.tintHex))
                                        Text(chip.text)
                                            .font(.system(size: 11.5, weight: .medium))
                                            .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.85) : .primary)
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 6)
                                    .background(
                                        Capsule()
                                            .fill(FinSenseTheme.nestedSurface(for: colorScheme))
                                    )
                                    .overlay(
                                        Capsule()
                                            .strokeBorder(Color(hex: chip.tintHex).opacity(0.28), lineWidth: 0.75)
                                    )
                                }
                            }
                        }
                    }

                    // 5. Active Lens Content
                    activeTabContent(
                        range: range,
                        currentTxs: currentTxs,
                        comparisonTxs: comparisonTxs
                    )
                }
                .padding(24)
                .animation(.snappy(duration: 0.22), value: activeTab)
                .animation(.snappy(duration: 0.22), value: filter)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // Right Drill-Down Inspector
            if let payload = drillDownPayload {
                AnalyticsDrillDownInspectorView(
                    store: store,
                    payload: payload,
                    onEditTransaction: { tx in
                        editingTransaction = tx
                    },
                    onClose: {
                        withAnimation(.snappy(duration: 0.2)) {
                            drillDownPayload = nil
                        }
                    }
                )
            }
        }
        .sheet(item: $editingTransaction) { tx in
            if let llmService {
                TransactionEditorSheet(store: store, llmService: llmService, initialType: tx.type, existingTransaction: tx)
            } else {
                TransactionEditorSheet(store: store, llmService: LocalLLMService(), initialType: tx.type, existingTransaction: tx)
            }
        }
        .onChange(of: store.activeProfileId) { _, _ in
            filter.selectedAccountIds.removeAll()
            filter.selectedCreditCardIds.removeAll()
            drillDownPayload = nil
            if !store.isActiveProfileMain && (activeTab == .creditCards || activeTab == .debts) {
                activeTab = .cashFlow
            }
        }
    }

    private func resetNarrowingFilters() {
        withAnimation(.snappy(duration: 0.18)) {
            filter.selectedCategoryIds.removeAll()
            filter.selectedAccountIds.removeAll()
            filter.selectedCreditCardIds.removeAll()
            filter.ignoreReimbursables = false
            filter.paidOnly = false
        }
    }

    // MARK: - Global Filter Bar

    private var globalFilterBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Row 1: Period Presets + Custom Dates + Regime Contábil
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    ForEach(AnalyticsPeriodPreset.allCases) { preset in
                        let isSelected = filter.periodPreset == preset
                        Button {
                            withAnimation(.snappy(duration: 0.18)) {
                                filter.periodPreset = preset
                            }
                        } label: {
                            Text(preset.rawValue)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(isSelected ? .white : (colorScheme == .dark ? Color.white.opacity(0.70) : .primary))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(isSelected ? FinSenseTheme.indigo : Color.clear)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(FinSenseTheme.elevatedSurface(for: colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(FinSenseTheme.cardBorder(for: colorScheme), lineWidth: 0.75)
                )

                if filter.periodPreset == .custom {
                    HStack(spacing: 6) {
                        DatePicker("De", selection: $filter.customStartDate, displayedComponents: .date)
                            .labelsHidden()
                        Text("até")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        DatePicker("Até", selection: $filter.customEndDate, displayedComponents: .date)
                            .labelsHidden()
                    }
                }

                Spacer()

                Picker("Regime", selection: $filter.accountingRegime) {
                    ForEach(AnalyticsAccountingRegime.allCases) { reg in
                        Text(reg.rawValue).tag(reg)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 210)
                .help("Competência: compras na data da compra • Caixa: pagamentos efetivos de conta e faturas")
            }

            // Row 2: Comparison Mode + Multi-selects + Noise Cleaning Toggles
            HStack(spacing: 10) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Picker("Comparar", selection: $filter.comparisonMode) {
                        ForEach(AnalyticsComparisonMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 185)
                }

                // Multi-select Categorias
                Button {
                    showCategoryFilterPopover.toggle()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "tag")
                        Text(filter.selectedCategoryIds.isEmpty ? "Categorias (Todas)" : "Categorias (\(filter.selectedCategoryIds.count))")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                }
                .buttonStyle(BentoGlassButtonStyle(
                    tint: filter.selectedCategoryIds.isEmpty ? nil : FinSenseTheme.indigo,
                    cornerRadius: 8,
                    verticalPadding: 5,
                    horizontalPadding: 10
                ))
                .popover(isPresented: $showCategoryFilterPopover, arrowEdge: .bottom) {
                    categoryMultiSelectPopover
                }

                // Multi-select Contas & Cartões
                Button {
                    showSourceFilterPopover.toggle()
                } label: {
                    let count = filter.selectedAccountIds.count + filter.selectedCreditCardIds.count
                    HStack(spacing: 5) {
                        Image(systemName: "building.columns")
                        Text(count == 0 ? "Contas & Cartões (Todos)" : "Origens (\(count))")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .bold))
                    }
                }
                .buttonStyle(BentoGlassButtonStyle(
                    tint: (filter.selectedAccountIds.isEmpty && filter.selectedCreditCardIds.isEmpty) ? nil : FinSenseTheme.indigo,
                    cornerRadius: 8,
                    verticalPadding: 5,
                    horizontalPadding: 10
                ))
                .popover(isPresented: $showSourceFilterPopover, arrowEdge: .bottom) {
                    sourceMultiSelectPopover
                }

                Toggle("Sem Amortizações Extra", isOn: $filter.ignoreExtraordinaryAmortizations)
                    .toggleStyle(.checkbox)
                    .font(.caption)

                Toggle("Sem Reembolsáveis", isOn: $filter.ignoreReimbursables)
                    .toggleStyle(.checkbox)
                    .font(.caption)

                Toggle("Só Efetivados", isOn: $filter.paidOnly)
                    .toggleStyle(.checkbox)
                    .font(.caption)

                Spacer()

                if filter.hasCustomNarrowingFilters {
                    Button {
                        withAnimation(.snappy(duration: 0.18)) {
                            filter.selectedCategoryIds.removeAll()
                            filter.selectedAccountIds.removeAll()
                            filter.selectedCreditCardIds.removeAll()
                            filter.ignoreReimbursables = false
                            filter.paidOnly = false
                        }
                    } label: {
                        Label("Limpar", systemImage: "xmark.circle")
                    }
                    .buttonStyle(BentoGlassButtonStyle(tint: FinSenseTheme.coral, cornerRadius: 8, verticalPadding: 4, horizontalPadding: 9))
                }
            }
        }
        .padding(13)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(FinSenseTheme.nestedSurface(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(FinSenseTheme.cardBorder(for: colorScheme), lineWidth: FinSenseTheme.hairlineWidth)
        )
    }

    // MARK: - 5 Lens Tabs

    private var lensTabBar: some View {
        HStack(spacing: 8) {
            ForEach(AnalyticsLensTab.allCases) { tab in
                let isSelected = activeTab == tab
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        activeTab = tab
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 12, weight: .semibold))
                        Text(tab.rawValue)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? .white : (colorScheme == .dark ? Color.white.opacity(0.68) : .secondary))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(isSelected ? FinSenseTheme.indigo.opacity(0.88) : FinSenseTheme.elevatedSurface(for: colorScheme))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? Color.white.opacity(0.18) : FinSenseTheme.cardBorder(for: colorScheme), lineWidth: 0.75)
                    )
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
    }

    // MARK: - Contextual KPI Card

    @ViewBuilder
    private func contextualKPICard(_ kpi: AnalyticsKPIItem) -> some View {
        let tint = Color(hex: kpi.tintHex)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(kpi.title)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(tint.opacity(0.14))
                        .frame(width: 26, height: 26)
                    Image(systemName: kpi.icon)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(tint)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(kpi.value)
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(colorScheme == .dark ? .white : .primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .numericCurrencyTransition(value: kpi.value)

                if let delta = kpi.deltaPercent {
                    let isGood = kpi.deltaIsPositiveGood ? (delta >= 0) : (delta <= 0)
                    let badgeColor = isGood ? FinSenseTheme.emerald : FinSenseTheme.coral
                    let sign = delta >= 0 ? "+" : ""
                    Text("\(sign)\(String(format: "%.1f%%", delta))")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(badgeColor.opacity(0.15)))
                        .foregroundStyle(badgeColor)
                        .monospacedDigit()
                }
            }

            Text(kpi.subtitle)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, minHeight: 96, alignment: .topLeading)
        .bentoCard(padding: 15)
    }

    // MARK: - Popovers

    private var categoryMultiSelectPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Filtrar Categorias")
                    .font(.headline)
                Spacer()
                if !filter.selectedCategoryIds.isEmpty {
                    Button("Todas") {
                        filter.selectedCategoryIds.removeAll()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(store.categories) { cat in
                        let isOn = filter.selectedCategoryIds.contains(cat.id)
                        Toggle(isOn: Binding(
                            get: { isOn },
                            set: { checked in
                                if checked { filter.selectedCategoryIds.insert(cat.id) }
                                else { filter.selectedCategoryIds.remove(cat.id) }
                            }
                        )) {
                            HStack(spacing: 6) {
                                Circle().fill(Color(hex: cat.colorHex)).frame(width: 8, height: 8)
                                Text(cat.name).font(.caption)
                            }
                        }
                        .toggleStyle(.checkbox)
                    }
                }
            }
            .frame(maxHeight: 260)
        }
        .padding(14)
        .frame(width: 260)
    }

    private var sourceMultiSelectPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Contas & Cartões")
                    .font(.headline)
                Spacer()
                if !filter.selectedAccountIds.isEmpty || !filter.selectedCreditCardIds.isEmpty {
                    Button("Todos") {
                        filter.selectedAccountIds.removeAll()
                        filter.selectedCreditCardIds.removeAll()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !store.activeAccounts.isEmpty {
                        Text("Contas Bancárias")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                        ForEach(store.activeAccounts) { acc in
                            Toggle(acc.name, isOn: Binding(
                                get: { filter.selectedAccountIds.contains(acc.id) },
                                set: { checked in
                                    if checked { filter.selectedAccountIds.insert(acc.id) }
                                    else { filter.selectedAccountIds.remove(acc.id) }
                                }
                            ))
                            .toggleStyle(.checkbox)
                            .font(.caption)
                        }
                    }
                    if !store.activeCreditCards.isEmpty {
                        Text("Cartões de Crédito")
                            .font(.caption2.bold())
                            .foregroundStyle(.secondary)
                            .padding(.top, 4)
                        ForEach(store.activeCreditCards) { card in
                            Toggle("💳 \(card.name)", isOn: Binding(
                                get: { filter.selectedCreditCardIds.contains(card.id) },
                                set: { checked in
                                    if checked { filter.selectedCreditCardIds.insert(card.id) }
                                    else { filter.selectedCreditCardIds.remove(card.id) }
                                }
                            ))
                            .toggleStyle(.checkbox)
                            .font(.caption)
                        }
                    }
                }
            }
            .frame(maxHeight: 260)
        }
        .padding(14)
        .frame(width: 260)
    }

    // MARK: - Active Tab Router (Populated in Commits 3 & 4)

    @ViewBuilder
    private func activeTabContent(
        range: (start: Date, end: Date, months: [Date]),
        currentTxs: [FinancialTransaction],
        comparisonTxs: [FinancialTransaction]?
    ) -> some View {
        switch activeTab {
        case .cashFlow:
            AnalyticsCashFlowTabView(
                store: store,
                filter: $filter,
                range: range,
                currentTxs: currentTxs,
                comparisonTxs: comparisonTxs,
                onSelectDrillDown: { payload in
                    withAnimation(.snappy(duration: 0.2)) { drillDownPayload = payload }
                },
                onClearFilters: resetNarrowingFilters
            )
        case .categories:
            AnalyticsCategoriesTabView(
                store: store,
                filter: $filter,
                range: range,
                currentTxs: currentTxs,
                onSelectDrillDown: { payload in
                    withAnimation(.snappy(duration: 0.2)) { drillDownPayload = payload }
                },
                onClearFilters: resetNarrowingFilters
            )
        case .creditCards:
            AnalyticsCreditCardsTabView(
                store: store,
                filter: filter,
                range: range,
                onSelectDrillDown: { payload in
                    withAnimation(.snappy(duration: 0.2)) { drillDownPayload = payload }
                }
            )
        case .debts:
            AnalyticsDebtsTabView(
                store: store,
                filter: filter,
                range: range,
                currentTxs: currentTxs,
                onSelectDrillDown: { payload in
                    withAnimation(.snappy(duration: 0.2)) { drillDownPayload = payload }
                }
            )
        case .netWorth:
            AnalyticsNetWorthTabView(
                store: store,
                filter: filter,
                range: range,
                currentTxs: currentTxs,
                onSelectDrillDown: { payload in
                    withAnimation(.snappy(duration: 0.2)) { drillDownPayload = payload }
                }
            )
        }
    }
}
