import SwiftUI
import AppKit

public struct TransactionsView: View {
    @ObservedObject public var store: FinancialDataStore
    @ObservedObject public var llmService: LocalLLMService
    @Environment(\.colorScheme) private var colorScheme

    @State private var searchText: String = ""
    @State private var selectedTypeFilter: TransactionType? = nil
    @State private var selectedAccountFilter: UUID? = nil
    @State private var selectedCategoryFilter: UUID? = nil
    @State private var onlyPendingFilter: Bool = false
    @State private var onlyNeedsReviewFilter: Bool = false
    @State private var sortOrder: TransactionSortOrder = .dateDescending
    @State private var viewMode: TransactionsViewMode = .competence
    @State private var createdRuleBanner: String? = nil
    @AppStorage("transactions_group_by_day") private var groupByDay: Bool = false

    @State private var showCreateExpenseSheet: Bool = false
    @State private var showCreateIncomeSheet: Bool = false
    @State private var showImportSheet: Bool = false
    @State private var showProvisionsSheet: Bool = false
    @State private var editingTransaction: FinancialTransaction? = nil
    @State private var transactionPendingDeletion: FinancialTransaction? = nil
    @State private var recurringTransactionPendingCancellation: FinancialTransaction? = nil
    @State private var transactionPendingPaymentToggle: FinancialTransaction? = nil
    @State private var installmentPendingRealPaymentConfirmation: FinancialTransaction? = nil
    @State private var selectedTransactionIds: Set<UUID> = []
    @State private var showBulkPaymentConfirmation: Bool = false
    @State private var payingCreditCardInvoiceSummary: CreditCardInvoiceSummary? = nil

    public init(store: FinancialDataStore, llmService: LocalLLMService) {
        self.store = store
        self.llmService = llmService
    }

    private var isAnnual: Bool {
        store.dashboardPeriodMode == .annual
    }

    private var enforcedTypeFromSubmenu: TransactionType? {
        switch store.selectedTransactionsSubmenu {
        case .all:
            return selectedTypeFilter
        case .expenses:
            return .expense
        case .incomes:
            return .income
        case .receivables:
            return nil
        }
    }

    private var filteredMonthTransactions: [FinancialTransaction] {
        let baseTxs = isAnnual
            ? store.transactionsForYear(store.selectedMonth)
            : store.transactionsForMonth(store.selectedMonth)
        let filtered = baseTxs.filter { tx in
            guard store.isTransactionVisibleInCurrentScenario(tx) else {
                return false
            }
            if let typeFilter = enforcedTypeFromSubmenu, tx.type != typeFilter {
                return false
            }
            if let accFilter = selectedAccountFilter, tx.accountId != accFilter && tx.creditCardId != accFilter {
                return false
            }
            if let catFilter = selectedCategoryFilter, tx.categoryId != catFilter {
                return false
            }
            if onlyPendingFilter && tx.isPaid {
                return false
            }
            if onlyNeedsReviewFilter && tx.needsReview != true {
                return false
            }
            if viewMode == .cash && tx.isCreditCardExpense {
                return false
            }
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !q.isEmpty {
                let catName = store.category(for: tx.categoryId)?.name ?? ""
                let accName = store.account(for: tx.accountId)?.name ?? store.creditCard(for: tx.creditCardId)?.name ?? ""
                let matches = tx.name.localizedCaseInsensitiveContains(q) ||
                              tx.details.localizedCaseInsensitiveContains(q) ||
                              catName.localizedCaseInsensitiveContains(q) ||
                              accName.localizedCaseInsensitiveContains(q)
                if !matches { return false }
            }
            return true
        }
        return sortOrder.sort(filtered)
    }

    /// Agrupa as transações filtradas por dia, respeitando a ordenação de datas selecionada
    /// (para ordenações por valor, os dias seguem a ordem decrescente e os itens de cada dia seguem a ordenação por valor).
    private var transactionsGroupedByDay: [(day: Date, items: [FinancialTransaction])] {
        let cal = Calendar.current
        let grouped = Dictionary(grouping: filteredMonthTransactions) { cal.startOfDay(for: $0.date) }
        let sortedDays = grouped.keys.sorted { a, b in
            sortOrder == .dateAscending ? a < b : a > b
        }
        return sortedDays.map { day in (day: day, items: sortOrder.sort(grouped[day] ?? [])) }
    }

    private var headerTitle: String {
        switch store.selectedTransactionsSubmenu {
        case .all:
            return isAnnual ? "Transações por Ano" : "Transações por Mês"
        case .expenses:
            return isAnnual ? "Despesas por Ano" : "Despesas por Mês"
        case .incomes:
            return isAnnual ? "Receitas por Ano" : "Receitas por Mês"
        case .receivables:
            return "A Receber & Reembolsos"
        }
    }

    private var headerSubtitle: String {
        switch store.selectedTransactionsSubmenu {
        case .all:
            return isAnnual
                ? "Visão consolidada anual de movimentações financeiras, parcelas e conciliação"
                : "Gerencie despesas, receitas, parcelamentos, recorrências e importação via IA Local"
        case .expenses:
            return isAnnual
                ? "Visão anual consolidada de despesas, fixas vs variáveis, tetos e compromissos"
                : "Visão mensal de despesas únicas, parceladas, repetidas e recorrentes (assinaturas/contas)"
        case .incomes:
            return isAnnual
                ? "Visão anual consolidada de receitas habituais, extraordinárias e concentração por fonte"
                : "Visão mensal de receitas únicas, repetidas e recebimentos recorrentes"
        case .receivables:
            return "Controle despesas reembolsáveis por devedor e registre recebimentos sem distorcer orçamentos"
        }
    }

    public var body: some View {
        let kpiSummary = store.buildUnifiedFinancialKPISummary(
            referenceDate: store.selectedMonth,
            isAnnual: isAnnual
        )
        let intraAnalysis: IntraMonthCashFlowAnalysis? = isAnnual ? nil : store.buildIntraMonthCashFlowAnalysis(for: store.selectedMonth)

        Group {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    Picker("Submenu", selection: $store.selectedTransactionsSubmenu) {
                        ForEach(TransactionsSubmenu.allCases) { sub in
                            Text(sub.title).tag(sub)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 420)
                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)

                if store.selectedTransactionsSubmenu == .receivables {
                    ReceivablesManagementView(store: store)
                } else {
                VStack(alignment: .leading, spacing: 18) {
            // MARK: - Header & Month Navigation
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 10) {
                        Text(headerTitle)
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                        ProfileContextPillView(store: store)
                    }
                    Text(headerSubtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                DashboardPeriodNavigatorBar(store: store)
            }

            // MARK: - Summary Cards (Equal-Height Grid Adaptado por Submenu: 5 Cards)
            switch store.selectedTransactionsSubmenu {
            case .all:
                let txRowCardHeight: CGFloat = (intraAnalysis != nil && !kpiSummary.isPast) ? 142 : MetricCardView.standardCardHeight
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        // Card 1 — Total de Entradas
                        MetricCardView(
                            title: isAnnual ? "Total de Entradas (Ano)" : "Total de Entradas",
                            value: BRLFormatters.currency(kpiSummary.consolidatedEntries),
                            subtitle: kpiSummary.isPast
                                ? "\(BRLFormatters.currency(kpiSummary.receivedIncome)) efetivadas"
                                : "\(BRLFormatters.currency(kpiSummary.receivedIncome)) efetivadas • \(BRLFormatters.currency(kpiSummary.pendingIncome)) pendentes",
                            icon: "arrow.down.left.circle.fill",
                            tint: Color(hex: "#10B981"),
                            cardHeight: txRowCardHeight
                        )
                        .frame(maxWidth: .infinity)

                        // Card 2 — Total de Saídas
                        let saídasSub = MetricCardView.despesasLancadasSubtitle(
                            paidExpense: kpiSummary.paidExpense,
                            pendingExpense: kpiSummary.pendingExpense,
                            isPast: kpiSummary.isPast,
                            isAnnual: isAnnual
                        )
                        MetricCardView(
                            title: isAnnual ? "Total de Saídas (Ano)" : "Total de Saídas",
                            value: BRLFormatters.currency(kpiSummary.consolidatedExits),
                            subtitle: saídasSub.text,
                            customSubtitle: saídasSub.styled,
                            icon: "arrow.up.right.circle.fill",
                            tint: Color(hex: "#EF4444"),
                            cardHeight: txRowCardHeight
                        )
                        .frame(maxWidth: .infinity)

                        // Card 3 — Saldo das Movimentações (Destaque visual da tela)
                        let movNetSubtitle: String = {
                            if kpiSummary.transactionsNetBalance > 0 {
                                return "Superávit de movimentações registradas"
                            } else if kpiSummary.transactionsNetBalance < 0 {
                                return "Déficit: saídas superam entradas"
                            } else {
                                return "Movimentações equilibradas (R$ 0)"
                            }
                        }()

                        let movNetTint: Color = {
                            if kpiSummary.transactionsNetBalance > 0 { return Color(hex: "#10B981") }
                            if kpiSummary.transactionsNetBalance < 0 { return Color(hex: "#EF4444") }
                            return Color(hex: "#64748B")
                        }()

                        MetricCardView(
                            title: isAnnual ? "Saldo das Movimentações (Ano)" : "Saldo das Movimentações",
                            value: BRLFormatters.currency(kpiSummary.transactionsNetBalance),
                            subtitle: movNetSubtitle,
                            icon: "equal.circle.fill",
                            tint: movNetTint,
                            footnote: "Exclusivo de transações registradas",
                            footnoteColor: movNetTint,
                            cardHeight: txRowCardHeight
                        )
                        .frame(maxWidth: .infinity)

                        // Card 4 — Saldo previsto para [data fim do mês selecionado] (com alerta em 2 níveis + sparkline)
                        let projectedBalanceValue = kpiSummary.isPast
                            ? kpiSummary.projectedAccountBalance
                            : kpiSummary.balanceIfAllBudgetsConsumed
                        let cardAlertLevel: IntraMonthAlertLevel = kpiSummary.isPast ? .none : (intraAnalysis?.alertLevel ?? .none)
                        let projectedBalanceTint: Color = {
                            if cardAlertLevel == .confirmedDeficit || projectedBalanceValue < 0 { return Color(hex: "#EF4444") }
                            if cardAlertLevel == .possibleRisk { return Color(hex: "#F59E0B") }
                            return Color(hex: "#10B981")
                        }()
                        let monthEndDateStr = BRLFormatters.shortDate(store.endOfMonth(for: store.selectedMonth))
                        let yearEndDateStr = "31/12/\(BRLFormatters.yearString(store.selectedMonth))"
                        let projectedCardTitle: String = {
                            if kpiSummary.isPast {
                                return isAnnual ? "Resultado Consolidado (Ano)" : "Saldo Final Realizado"
                            }
                            return isAnnual
                                ? "Saldo previsto para \(yearEndDateStr)"
                                : "Saldo previsto para \(monthEndDateStr)"
                        }()
                        let projectedSubtitleText: String = {
                            if kpiSummary.isPast {
                                return "Saldo final histórico conciliado"
                            }
                            if cardAlertLevel != .none, let alertMsg = intraAnalysis?.alertSummaryText {
                                return alertMsg
                            }
                            return "Se não usar o orçamento: \(BRLFormatters.currency(kpiSummary.projectedAccountBalance))"
                        }()
                        let projectedCustomSubtitle: Text? = {
                            if kpiSummary.isPast {
                                return Text("Saldo final histórico conciliado").foregroundColor(.secondary)
                            }
                            if cardAlertLevel == .confirmedDeficit, let alertMsg = intraAnalysis?.alertSummaryText {
                                return Text("⚠️ \(alertMsg)").fontWeight(.semibold).foregroundColor(Color(hex: "#EF4444"))
                            }
                            if cardAlertLevel == .possibleRisk, let alertMsg = intraAnalysis?.alertSummaryText {
                                return Text("⚠️ \(alertMsg)").fontWeight(.semibold).foregroundColor(Color(hex: "#D97706"))
                            }
                            let prefix = "Se não usar o orçamento: "
                            let valueStr = BRLFormatters.currency(kpiSummary.projectedAccountBalance)
                            let amountColor = kpiSummary.projectedAccountBalance >= 0 ? Color(hex: "#10B981") : Color(hex: "#EF4444")
                            return Text(prefix).foregroundColor(.secondary) + Text(valueStr).foregroundColor(amountColor)
                        }()
                        let projectedFootnote: String = {
                            if kpiSummary.isPast {
                                return "Resultado final registrado"
                            }
                            switch cardAlertLevel {
                            case .confirmedDeficit:
                                return intraAnalysis?.isTemporaryTrough == true
                                    ? "Vale intramês detectado"
                                    : "Falta de caixa confirmada"
                            case .possibleRisk:
                                return "Possível déficit por previsões"
                            case .none:
                                if projectedBalanceValue < 0 {
                                    return "Alerta: Risco de caixa negativo"
                                }
                                return "Saldo projetado no fechamento"
                            }
                        }()
                        let projectedFootnoteColor: Color = {
                            if kpiSummary.isPast { return .secondary }
                            switch cardAlertLevel {
                            case .confirmedDeficit: return Color(hex: "#EF4444")
                            case .possibleRisk: return Color(hex: "#D97706")
                            case .none: return projectedBalanceTint
                            }
                        }()
                        let projectedIcon: String = {
                            switch cardAlertLevel {
                            case .confirmedDeficit: return "exclamationmark.triangle.fill"
                            case .possibleRisk: return "exclamationmark.circle.fill"
                            case .none: return kpiSummary.isPast ? "checkmark.seal.fill" : "building.columns.fill"
                            }
                        }()

                        MetricCardView(
                            title: projectedCardTitle,
                            value: BRLFormatters.currency(projectedBalanceValue),
                            subtitle: projectedSubtitleText,
                            customSubtitle: projectedCustomSubtitle,
                            icon: projectedIcon,
                            tint: projectedBalanceTint,
                            footnote: projectedFootnote,
                            footnoteColor: projectedFootnoteColor,
                            intraMonthAnalysis: kpiSummary.isPast ? nil : intraAnalysis,
                            cardHeight: txRowCardHeight
                        )
                        .frame(maxWidth: .infinity)

                        // Card 5 — Quantidade de Transações
                        MetricCardView(
                            title: isAnnual ? "Volume de Lançamentos (Ano)" : "Volume de Lançamentos",
                            value: "\(kpiSummary.validTransactionsCount) transações",
                            subtitle: "\(kpiSummary.paidTransactionsCount) efetivadas • \(kpiSummary.pendingTransactionsCount) pendentes",
                            icon: "list.bullet.rectangle",
                            tint: Color(hex: "#64748B"),
                            footnote: "Sem canceladas ou transferências",
                            footnoteColor: .secondary,
                            cardHeight: txRowCardHeight
                        )
                        .frame(maxWidth: .infinity)
                    }
                }

            case .expenses:
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        // Card 1 — Despesas Lançadas
                        let expSub = MetricCardView.despesasLancadasSubtitle(
                            paidExpense: kpiSummary.paidExpense,
                            pendingExpense: kpiSummary.pendingExpense,
                            isPast: kpiSummary.isPast,
                            isAnnual: isAnnual
                        )
                        MetricCardView(
                            title: isAnnual ? "Despesas Lançadas (Ano)" : "Despesas Lançadas",
                            value: BRLFormatters.currency(kpiSummary.recordedExpense),
                            subtitle: expSub.text,
                            customSubtitle: expSub.styled,
                            icon: "arrow.up.right.circle.fill",
                            tint: Color(hex: "#EF4444")
                        )
                        .frame(maxWidth: .infinity)

                        // Card 2 — Orçamentos Restantes
                        let expBudgetSubtitle: String = {
                            if kpiSummary.isPast {
                                return "Mês já encerrado"
                            }
                            if kpiSummary.hasBudgetOverrun {
                                return "Estouro de orçamento: \(BRLFormatters.currency(kpiSummary.totalBudgetsOverrun)) excedente"
                            }
                            return "Tetos: \(BRLFormatters.currency(kpiSummary.categoryCeilingsRemaining)) • Cotas: \(BRLFormatters.currency(kpiSummary.specificQuotasRemaining))"
                        }()

                        MetricCardView(
                            title: isAnnual ? "Orçamentos Restantes (Ano)" : "Orçamentos Restantes",
                            value: BRLFormatters.currency(kpiSummary.remainingBudgetsAndQuotas),
                            subtitle: expBudgetSubtitle,
                            icon: "tray.full.fill",
                            tint: kpiSummary.hasBudgetOverrun ? Color(hex: "#EF4444") : Color(hex: "#3B82F6"),
                            footnote: kpiSummary.hasBudgetOverrun ? "Excedente acima do limite orçado" : "Valores reservados para gastar",
                            footnoteColor: kpiSummary.hasBudgetOverrun ? Color(hex: "#EF4444") : .secondary,
                            action: {
                                showProvisionsSheet = true
                            },
                            actionLabel: "Editar",
                            actionIcon: "pencil"
                        )
                        .frame(maxWidth: .infinity)

                        // Card 3 — Total de Gastos Planejados (Destaque visual da tela de Despesas)
                        MetricCardView(
                            title: isAnnual ? "Gastos Planejados (Ano)" : "Total de Gastos Planejados",
                            value: BRLFormatters.currency(kpiSummary.totalPlannedExpenses),
                            subtitle: kpiSummary.isPast
                                ? "Gastos consolidados do período"
                                : "Teto máximo: despesas lançadas + orçado",
                            icon: "chart.bar.doc.horizontal.fill",
                            tint: Color(hex: "#3B82F6"),
                            footnote: kpiSummary.isPast ? nil : "Pior cenário de consumo do período",
                            footnoteColor: .secondary
                        )
                        .frame(maxWidth: .infinity)

                        // Card 4 — Contas em Atraso
                        let overdueSubtitle: String = {
                            if kpiSummary.overdueExpenses > 0 {
                                return "\(BRLFormatters.currency(kpiSummary.overdueExpenses)) vencidas • \(BRLFormatters.currency(kpiSummary.onTimePendingExpenses)) no prazo"
                            } else {
                                return "Nenhuma conta vencida • \(BRLFormatters.currency(kpiSummary.onTimePendingExpenses)) no prazo"
                            }
                        }()

                        MetricCardView(
                            title: isAnnual ? "Contas em Atraso (Ano)" : "Contas em Atraso",
                            value: BRLFormatters.currency(kpiSummary.overdueExpenses),
                            subtitle: overdueSubtitle,
                            icon: kpiSummary.overdueExpenses > 0 ? "exclamationmark.circle.fill" : "checkmark.seal.fill",
                            tint: kpiSummary.overdueExpenses > 0 ? Color(hex: "#EF4444") : Color(hex: "#10B981"),
                            footnote: kpiSummary.overdueExpenses > 0 ? "Ação necessária: regularize pagamentos" : "Contas em dia",
                            footnoteColor: kpiSummary.overdueExpenses > 0 ? Color(hex: "#EF4444") : Color(hex: "#10B981")
                        )
                        .frame(maxWidth: .infinity)

                        // Card 5 — Divisão dos Gastos
                        let fixedFormatted = BRLFormatters.currency(kpiSummary.fixedExpenses)
                        let varFormatted = BRLFormatters.currency(kpiSummary.variableExpenses)
                        let fixedPctStr = String(format: "%.0f%%", kpiSummary.fixedExpensesPercentage)
                        let varPctStr = String(format: "%.0f%%", kpiSummary.variableExpensesPercentage)

                        MetricCardView(
                            title: isAnnual ? "Divisão dos Gastos (Ano)" : "Divisão dos Gastos",
                            value: "\(fixedFormatted) fixas (\(fixedPctStr))",
                            subtitle: "Variáveis: \(varFormatted) (\(varPctStr))",
                            icon: "chart.pie.fill",
                            tint: Color(hex: "#6366F1"),
                            footnote: "Classificação por recorrência e contratos",
                            footnoteColor: .secondary
                        )
                        .frame(maxWidth: .infinity)
                    }
                }

            case .incomes:
                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        // Card 1 — Receitas Previstas (Destaque visual da tela de Receitas)
                        MetricCardView(
                            title: isAnnual ? "Receitas Previstas (Ano)" : "Receitas Previstas",
                            value: BRLFormatters.currency(kpiSummary.projectedIncome),
                            subtitle: kpiSummary.isPast
                                ? "\(BRLFormatters.currency(kpiSummary.receivedIncome)) recebidos"
                                : "\(BRLFormatters.currency(kpiSummary.receivedIncome)) recebidos • \(BRLFormatters.currency(kpiSummary.pendingIncome)) a receber",
                            icon: "arrow.down.left.circle.fill",
                            tint: Color(hex: "#10B981"),
                            footnote: kpiSummary.extraordinaryIncome > 0
                                ? "Habitual: \(BRLFormatters.currency(kpiSummary.habitualIncome)) • Extra: \(BRLFormatters.currency(kpiSummary.extraordinaryIncome))"
                                : nil,
                            footnoteColor: Color(hex: "#8B5CF6")
                        )
                        .frame(maxWidth: .infinity)

                        // Card 2 — Total Recebido
                        MetricCardView(
                            title: isAnnual ? "Total Recebido (Ano)" : "Total Recebido",
                            value: BRLFormatters.currency(kpiSummary.receivedIncome),
                            subtitle: "Dinheiro efetivamente recebido em conta",
                            icon: "checkmark.circle.fill",
                            tint: Color(hex: "#10B981"),
                            footnote: "Valores já liquidados",
                            footnoteColor: .secondary
                        )
                        .frame(maxWidth: .infinity)

                        // Card 3 — A Receber
                        let receivableSubtitle: String = {
                            if kpiSummary.pendingIncomeOverdue > 0 {
                                return "\(BRLFormatters.currency(kpiSummary.pendingIncomeOnTime)) no prazo • \(BRLFormatters.currency(kpiSummary.pendingIncomeOverdue)) em atraso"
                            } else {
                                return "\(BRLFormatters.currency(kpiSummary.pendingIncomeOnTime)) no prazo • Nenhuma em atraso"
                            }
                        }()

                        MetricCardView(
                            title: isAnnual ? "A Receber (Ano)" : "A Receber",
                            value: BRLFormatters.currency(kpiSummary.pendingIncome),
                            subtitle: receivableSubtitle,
                            icon: "clock.arrow.circlepath",
                            tint: kpiSummary.pendingIncomeOverdue > 0 ? Color(hex: "#EF4444") : Color(hex: "#3B82F6"),
                            footnote: kpiSummary.pendingIncomeOverdue > 0 ? "Alerta: receitas vencidas pendentes" : "Valores pendentes cadastrados",
                            footnoteColor: kpiSummary.pendingIncomeOverdue > 0 ? Color(hex: "#EF4444") : .secondary
                        )
                        .frame(maxWidth: .infinity)

                        // Card 4 — Receitas Ainda Não Lançadas
                        MetricCardView(
                            title: isAnnual ? "Receitas Não Lançadas (Ano)" : "Receitas Não Lançadas",
                            value: BRLFormatters.currency(kpiSummary.unrecordedExpectedIncome),
                            subtitle: "Todas as receitas previstas estão registradas",
                            icon: "calendar.badge.clock",
                            tint: Color(hex: "#3B82F6"),
                            footnote: "Sem previsões sem lançamento",
                            footnoteColor: .secondary
                        )
                        .frame(maxWidth: .infinity)

                        // Card 5 — De Onde Vem Meu Dinheiro?
                        let sourceValue: String = {
                            if let topSource = kpiSummary.topIncomeSourceName {
                                return "\(topSource) (\(String(format: "%.0f%%", kpiSummary.topIncomeSourcePercentage)))"
                            } else {
                                return "Sem receitas registradas"
                            }
                        }()

                        let sourceSubtitle: String = {
                            if kpiSummary.extraordinaryIncome > 0 {
                                return "Habitual: \(BRLFormatters.currency(kpiSummary.habitualIncome)) • Extra: \(BRLFormatters.currency(kpiSummary.extraordinaryIncome))"
                            } else if let _ = kpiSummary.topIncomeSourceName {
                                return "Principal fonte: \(BRLFormatters.currency(kpiSummary.topIncomeSourceAmount))"
                            } else {
                                return "Nenhuma receita no período"
                            }
                        }()

                        MetricCardView(
                            title: "De Onde Vem Meu Dinheiro?",
                            value: sourceValue,
                            subtitle: sourceSubtitle,
                            icon: "chart.pie.fill",
                            tint: Color(hex: "#8B5CF6"),
                            footnote: "Concentração por categoria de receita",
                            footnoteColor: .secondary
                        )
                        .frame(maxWidth: .infinity)
                    }
                }
            case .receivables:
                EmptyView()
            }

            // MARK: - Action & Filter Bar
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    if store.selectedTransactionsSubmenu == .all {
                        Menu {
                            Button {
                                showCreateExpenseSheet = true
                            } label: {
                                Label("Nova Despesa", systemImage: "minus.circle")
                            }
                            Button {
                                showCreateIncomeSheet = true
                            } label: {
                                Label("Nova Receita", systemImage: "plus.circle")
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "plus")
                                    .font(.system(size: 11.5, weight: .bold))
                                Text("Nova Transação")
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 9, weight: .bold))
                                    .opacity(0.8)
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6.5)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(FinSenseTheme.indigo)
                        )
                        .foregroundStyle(.white)
                        .shadow(color: FinSenseTheme.indigo.opacity(0.22), radius: 5, x: 0, y: 2)
                        .fixedSize()
                    } else if store.selectedTransactionsSubmenu == .expenses {
                        Button {
                            showCreateExpenseSheet = true
                        } label: {
                            Label("Nova Despesa", systemImage: "plus")
                        }
                        .buttonStyle(BentoPrimaryButtonStyle(color: FinSenseTheme.coral))
                    } else if store.selectedTransactionsSubmenu == .incomes {
                        Button {
                            showCreateIncomeSheet = true
                        } label: {
                            Label("Nova Receita", systemImage: "plus")
                        }
                        .buttonStyle(BentoPrimaryButtonStyle(color: FinSenseTheme.emerald))
                    }

                    Button {
                        store.requireInstalledLLM(forFeature: "Importar Relatório / Extrato com IA Local") {
                            showImportSheet = true
                        }
                    } label: {
                        Label("Importar", systemImage: "doc.text.magnifyingglass")
                    }
                    .buttonStyle(BentoGlassButtonStyle(cornerRadius: 9, verticalPadding: 6, horizontalPadding: 11))

                    Divider().frame(height: 20).opacity(0.45)

                    if store.selectedTransactionsSubmenu == .all {
                        Picker("Tipo", selection: $selectedTypeFilter) {
                            Text("Todos os Tipos").tag(TransactionType?.none)
                            Text("Apenas Despesas").tag(TransactionType?.some(.expense))
                            Text("Apenas Receitas").tag(TransactionType?.some(.income))
                        }
                        .frame(width: 148)
                    }

                    Picker("Categoria", selection: $selectedCategoryFilter) {
                        Text("Todas Categorias").tag(UUID?.none)
                        let catsToList = enforcedTypeFromSubmenu.map { store.categories(for: $0) } ?? store.categories
                        ForEach(catsToList) { cat in
                            Text(cat.name).tag(UUID?.some(cat.id))
                        }
                    }
                    .frame(width: 165)

                    Picker("Conta", selection: $selectedAccountFilter) {
                        Text("Todas Contas").tag(UUID?.none)
                        ForEach(store.activeAccounts) { acc in
                            Text(acc.name).tag(UUID?.some(acc.id))
                        }
                        if !store.activeCreditCards.isEmpty {
                            Divider()
                            ForEach(store.activeCreditCards) { card in
                                Text("💳 \(card.name)").tag(UUID?.some(card.id))
                            }
                        }
                    }
                    .frame(width: 165)

                    Toggle("Só Pendentes", isOn: $onlyPendingFilter)
                        .toggleStyle(.checkbox)

                    if store.pendingReviewCount > 0 || onlyNeedsReviewFilter {
                        Toggle("A Revisar (\(store.pendingReviewCount))", isOn: $onlyNeedsReviewFilter)
                            .toggleStyle(.checkbox)
                            .foregroundStyle(FinSenseTheme.amber)
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        MacFullWidthTextInput(
                            text: $searchText,
                            placeholder: "Buscar lançamento...",
                            font: .systemFont(ofSize: 12.5)
                        )
                        .frame(width: 155, height: 18)
                        if !searchText.isEmpty {
                            Button {
                                searchText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5.5)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(FinSenseTheme.elevatedSurface(for: colorScheme))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(FinSenseTheme.cardBorder(for: colorScheme), lineWidth: FinSenseTheme.hairlineWidth)
                    )
                }

                // MARK: - Sort & Grouping Sub-bar
                HStack(spacing: 12) {
                    Picker("Ordenar", selection: $sortOrder) {
                        ForEach(TransactionSortOrder.allCases) { order in
                            Text(order.title).tag(order)
                        }
                    }
                    .frame(width: 245)

                    Toggle("Agrupar por dia", isOn: $groupByDay)
                        .toggleStyle(.checkbox)

                    Picker("", selection: $viewMode) {
                        ForEach(TransactionsViewMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 250)
                    .help("Alterna entre Competência (compras no cartão na data da compra) e Caixa / Conferência (oculta compras avulsas no cartão e exibe apenas o pagamento consolidado da fatura).")

                    if !visiblePendingTransactions.isEmpty {
                        let allPendingSelected = Set(visiblePendingTransactions.map(\.id)).isSubset(of: selectedTransactionIds)
                        Button {
                            if allPendingSelected {
                                selectedTransactionIds.subtract(visiblePendingTransactions.map(\.id))
                            } else {
                                selectedTransactionIds.formUnion(visiblePendingTransactions.map(\.id))
                            }
                        } label: {
                            Label(
                                allPendingSelected ? "Desmarcar Pendentes" : "Selecionar Pendentes (\(visiblePendingTransactions.count))",
                                systemImage: allPendingSelected ? "checkmark.square.fill" : "checklist"
                            )
                        }
                        .buttonStyle(BentoGlassButtonStyle(cornerRadius: 8, verticalPadding: 4, horizontalPadding: 10))
                    }

                    Spacer()

                    Text("\(filteredMonthTransactions.count) lançamento(s)")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(FinSenseTheme.nestedSurface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(FinSenseTheme.cardBorder(for: colorScheme), lineWidth: FinSenseTheme.hairlineWidth)
            )

            // MARK: - Faixa Compacta de Status das Faturas (Mês Selecionado vs. Em Formação)
            if !isAnnual && !store.activeCreditCards.isEmpty {
                invoiceStatusStrip
            }

            // MARK: - Bulk Action Bar (Pagamento / Recebimento em Massa)
            if let banner = createdRuleBanner {
                HStack(spacing: 8) {
                    Image(systemName: "wand.and.stars")
                        .foregroundStyle(FinSenseTheme.indigo)
                    Text(banner)
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Button("Configurar Regras") {
                        store.selectedDestination = .settings
                        store.selectedSettingsSection = .reconciliationRules
                    }
                    .buttonStyle(BentoGlassButtonStyle(tint: FinSenseTheme.indigo, cornerRadius: 7, verticalPadding: 3, horizontalPadding: 8))
                    Button {
                        createdRuleBanner = nil
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 9).fill(FinSenseTheme.indigo.opacity(0.10)))
            }

            if !selectedPendingTransactions.isEmpty {
                bulkSelectionActionBar
            }

            // MARK: - Alerta de Descasamento de Caixa (Vale Intramês em 2 Níveis)
            if let intra = intraAnalysis, intra.alertLevel != .none, !kpiSummary.isPast {
                let isConfirmed = intra.alertLevel == .confirmedDeficit
                let bannerColor = isConfirmed ? FinSenseTheme.coral : FinSenseTheme.amber
                HStack(spacing: 10) {
                    Image(systemName: isConfirmed ? "exclamationmark.triangle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(bannerColor)
                    Text(
                        isConfirmed
                            ? "\(intra.alertSummaryText ?? "Falta de caixa confirmada") • Menor saldo por transações: \(BRLFormatters.currency(intra.minimumBalance)). Veja abaixo a linha de corte."
                            : "\(intra.alertSummaryText ?? "Possibilidade de caixa negativo no mês.") • Pelas transações o caixa fecha positivo (\(BRLFormatters.currency(intra.closingBalance))), porém há \(BRLFormatters.currency(intra.currentMonthProvisionsTotal)) em previsões."
                    )
                    .font(.caption.weight(.medium))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(bannerColor.opacity(0.09))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(bannerColor.opacity(0.28), lineWidth: FinSenseTheme.hairlineWidth)
                )
            }

            // MARK: - Transactions List
            if filteredMonthTransactions.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "doc.text.magnifyingglass")
                        .font(.system(size: 40))
                        .foregroundStyle(.secondary.opacity(0.75))
                    Text("Nenhum lançamento encontrado para \(BRLFormatters.monthYear(store.selectedMonth))")
                        .font(.headline)
                    Text("Adicione um lançamento, navegue entre os meses ou importe um extrato PDF com a LLM local.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .bentoCard(padding: 24)
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        if groupByDay {
                            ForEach(transactionsGroupedByDay, id: \.day) { group in
                                dayGroupHeader(day: group.day, items: group.items)
                                ForEach(group.items) { tx in
                                    transactionRow(tx, intraAnalysis: intraAnalysis)
                                        .id(transactionRenderKey(for: tx))
                                }
                            }
                        } else {
                            ForEach(filteredMonthTransactions) { tx in
                                transactionRow(tx, intraAnalysis: intraAnalysis)
                                    .id(transactionRenderKey(for: tx))
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
                }
                .padding(24)
            }
            }
        }
        .onChange(of: store.selectedTransactionsSubmenu) { _, _ in
            selectedCategoryFilter = nil
            selectedTransactionIds.removeAll()
        }
        .onChange(of: store.selectedMonth) { _, _ in
            selectedTransactionIds.removeAll()
        }
        .sheet(isPresented: $showCreateExpenseSheet) {
            TransactionEditorSheet(
                store: store,
                llmService: llmService,
                initialType: .expense
            )
        }
        .sheet(isPresented: $showCreateIncomeSheet) {
            TransactionEditorSheet(
                store: store,
                llmService: llmService,
                initialType: .income
            )
        }
        .sheet(isPresented: $showImportSheet) {
            StatementImportSheet(
                store: store,
                llmService: llmService,
                initialFilterMode: store.selectedTransactionsSubmenu == .expenses
                    ? .expensesOnly
                    : (store.selectedTransactionsSubmenu == .incomes ? .incomesOnly : .hybrid)
            )
        }
        .sheet(item: $editingTransaction) { txToEdit in
            TransactionEditorSheet(
                store: store,
                llmService: llmService,
                initialType: txToEdit.type,
                existingTransaction: txToEdit
            )
        }
        .sheet(isPresented: $showProvisionsSheet) {
            MonthlyProvisionsSheet(store: store)
        }
        .sheet(item: $installmentPendingRealPaymentConfirmation) { tx in
            ConfirmInstallmentPaymentModalSheet(store: store, transaction: tx)
        }
        .sheet(item: $payingCreditCardInvoiceSummary) { summary in
            if let card = store.creditCard(for: summary.cardId) {
                PayCreditCardInvoiceSheet(store: store, card: card, summary: summary)
            }
        }
        .alert(
            transactionPendingDeletion?.isPartOfSeries == true
                ? "Como deseja remover este lançamento?"
                : "Confirmar Exclusão de Transação",
            isPresented: Binding(
                get: { transactionPendingDeletion != nil },
                set: { if !$0 { transactionPendingDeletion = nil } }
            ),
            presenting: transactionPendingDeletion
        ) { tx in
            if tx.isPartOfSeries {
                Button("Remover todas", role: .destructive) {
                    store.deleteTransaction(tx.id, scope: .allInSeries)
                    transactionPendingDeletion = nil
                }
                Button("Remover somente esta", role: .destructive) {
                    store.deleteTransaction(tx.id, scope: .onlyThis)
                    transactionPendingDeletion = nil
                }
                Button("Remover esta e as pendentes", role: .destructive) {
                    store.deleteTransaction(tx.id, scope: .thisAndPending)
                    transactionPendingDeletion = nil
                }
                Button("Cancelar", role: .cancel) {
                    transactionPendingDeletion = nil
                }
            } else {
                Button("Excluir Transação", role: .destructive) {
                    store.deleteTransaction(tx.id, scope: .onlyThis)
                    transactionPendingDeletion = nil
                }
                Button("Cancelar", role: .cancel) {
                    transactionPendingDeletion = nil
                }
            }
        } message: { tx in
            if tx.isPartOfSeries {
                Text("O lançamento \"\(tx.name)\" (\(BRLFormatters.currency(tx.amount))) faz parte de uma série (\(tx.recurrenceMode.title.lowercased())). Escolha como deseja excluir:")
            } else {
                Text("Deseja realmente excluir a transação \"\(tx.name)\" no valor de \(BRLFormatters.currency(tx.amount)) (\(BRLFormatters.shortDate(tx.date)))? Esta ação não pode ser desfeita.")
            }
        }
        .alert(
            "Cancelar Recorrência / Assinatura",
            isPresented: Binding(
                get: { recurringTransactionPendingCancellation != nil },
                set: { if !$0 { recurringTransactionPendingCancellation = nil } }
            ),
            presenting: recurringTransactionPendingCancellation
        ) { tx in
            Button("Cancelar Próximas Cobranças", role: .destructive) {
                store.cancelRecurringSeries(from: tx, includeCurrent: false)
                recurringTransactionPendingCancellation = nil
            }
            Button("Cancelar Incluindo Esta (\(BRLFormatters.shortDate(tx.date)))", role: .destructive) {
                store.cancelRecurringSeries(from: tx, includeCurrent: true)
                recurringTransactionPendingCancellation = nil
            }
            Button("Voltar", role: .cancel) {
                recurringTransactionPendingCancellation = nil
            }
        } message: { tx in
            Text("Deseja encerrar a recorrência de \"\(tx.name)\" a partir de \(BRLFormatters.shortDate(tx.date))? As ocorrências futuras em aberto serão removidas.")
        }
        .alert(
            transactionPendingPaymentToggle.map { paymentAlertTitle(for: $0) } ?? "",
            isPresented: Binding(
                get: { transactionPendingPaymentToggle != nil },
                set: { if !$0 { transactionPendingPaymentToggle = nil } }
            ),
            presenting: transactionPendingPaymentToggle
        ) { tx in
            Button(tx.isPaid ? "Desfazer" : (tx.type == .expense ? "Confirmar Pagamento" : "Confirmar Recebimento")) {
                _ = store.toggleTransactionPaid(tx.id)
                transactionPendingPaymentToggle = nil
            }
            Button("Cancelar", role: .cancel) {
                transactionPendingPaymentToggle = nil
            }
        } message: { tx in
            Text(paymentAlertMessage(for: tx))
        }
        .alert(
            bulkPaymentAlertTitle,
            isPresented: $showBulkPaymentConfirmation
        ) {
            Button(bulkActionButtonTitle) {
                _ = store.markTransactionsPaid(Array(selectedTransactionIds))
                selectedTransactionIds.removeAll()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text(bulkPaymentAlertMessage)
        }
        .onChange(of: store.activeProfileId) { _, _ in
            selectedAccountFilter = nil
            selectedTransactionIds.removeAll()
        }
    }

    // MARK: - Seleção em Massa (Desktop)

    private var visiblePendingTransactions: [FinancialTransaction] {
        filteredMonthTransactions.filter {
            !$0.isPaid && store.transactionProjectionStatus(for: $0) != .shadowed
        }
    }

    private var selectedPendingTransactions: [FinancialTransaction] {
        visiblePendingTransactions.filter { selectedTransactionIds.contains($0.id) }
    }

    private var selectedPendingTotalAmount: Double {
        selectedPendingTransactions.reduce(0.0) { $0 + store.effectiveTransactionAmount(for: $1) }
    }

    private var bulkActionButtonTitle: String {
        let items = selectedPendingTransactions
        let hasExpenses = items.contains { $0.type == .expense }
        let hasIncomes = items.contains { $0.type == .income }
        if hasExpenses && !hasIncomes {
            return "Confirmar Pagamento (\(items.count))"
        } else if hasIncomes && !hasExpenses {
            return "Confirmar Recebimento (\(items.count))"
        }
        return "Confirmar Liquidação (\(items.count))"
    }

    private var bulkPaymentAlertTitle: String {
        let items = selectedPendingTransactions
        let hasExpenses = items.contains { $0.type == .expense }
        let hasIncomes = items.contains { $0.type == .income }
        if hasExpenses && !hasIncomes {
            return "Confirmar Pagamento em Massa?"
        } else if hasIncomes && !hasExpenses {
            return "Confirmar Recebimento em Massa?"
        }
        return "Confirmar Liquidação em Massa?"
    }

    private var bulkPaymentAlertMessage: String {
        let items = selectedPendingTransactions
        let total = BRLFormatters.currency(selectedPendingTotalAmount)
        let hasFuture = items.contains { store.isDateInFuture($0.date) }
        var msg = "\(items.count) transação(ões) pendente(s) selecionada(s) • Total: \(total)."
        if hasFuture {
            msg += "\n\nTransações agendadas para o futuro serão movidas para a data de hoje (\(BRLFormatters.shortDate(Date())))."
        }
        msg += "\n\nTransações já pagas ou recebidas são ignoradas automaticamente. Deseja finalizar?"
        return msg
    }

    private func toggleBulkSelection(for tx: FinancialTransaction) {
        guard !tx.isPaid && store.transactionProjectionStatus(for: tx) != .shadowed else { return }
        if selectedTransactionIds.contains(tx.id) {
            selectedTransactionIds.remove(tx.id)
        } else {
            selectedTransactionIds.insert(tx.id)
        }
    }

    @ViewBuilder
    private var bulkSelectionActionBar: some View {
        let count = selectedPendingTransactions.count
        HStack(spacing: 12) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color(hex: "#10B981"))

            Text("\(count) transação(ões) pendente(s) selecionada(s)")
                .font(.subheadline.weight(.semibold))

            Text("• Total: \(BRLFormatters.currency(selectedPendingTotalAmount))")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color(hex: "#10B981"))

            Spacer()

            Button("Limpar Seleção") {
                selectedTransactionIds.removeAll()
            }
            .buttonStyle(BentoGlassButtonStyle())

            Button {
                showBulkPaymentConfirmation = true
            } label: {
                Label(bulkActionButtonTitle, systemImage: "checkmark.seal.fill")
            }
            .buttonStyle(BentoPrimaryButtonStyle(color: FinSenseTheme.emerald))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(hex: "#10B981").opacity(0.10))
                .overlay(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .stroke(Color(hex: "#10B981").opacity(0.35), lineWidth: 1)
                )
        )
    }

    private func paymentAlertTitle(for tx: FinancialTransaction) -> String {
        if tx.isPaid {
            return tx.type == .expense ? "Desfazer Pagamento?" : "Desfazer Recebimento?"
        }
        return tx.type == .expense ? "Confirmar Pagamento?" : "Confirmar Recebimento?"
    }

    private func paymentAlertMessage(for tx: FinancialTransaction) -> String {
        let base = "\"\(tx.name)\" • \(BRLFormatters.currency(tx.amount)) • \(BRLFormatters.shortDate(tx.date))"
        if tx.isPaid {
            return "\(base)\n\nA transação voltará a ficar como \(tx.type == .expense ? "não paga" : "não recebida")."
        }
        if store.isDateInFuture(tx.date) {
            return "\(base)\n\nEsta transação está agendada para o futuro. Ao confirmar, ela será marcada como \(tx.type == .expense ? "paga" : "recebida") e movida para a data de hoje (\(BRLFormatters.shortDate(Date())))."
        }
        return "\(base)\n\nDeseja marcar como \(tx.type == .expense ? "paga" : "recebida")?"
    }

    @ViewBuilder
    private func dayGroupHeader(day: Date, items: [FinancialTransaction]) -> some View {
        let dayIncome = items.filter { $0.type == .income && !$0.ignoreInConsolidated }.reduce(0.0) { $0 + store.effectiveTransactionAmount(for: $1) }
        let dayExpense = items.filter { $0.type == .expense && !$0.ignoreInConsolidated }.reduce(0.0) { $0 + store.effectiveTransactionAmount(for: $1) }
        let dayNet = dayIncome - dayExpense
        let isToday = Calendar.current.isDateInToday(day)

        HStack(spacing: 10) {
            Image(systemName: "calendar")
                .foregroundStyle(isToday ? Color.accentColor : .secondary)
            Text(BRLFormatters.dayGroupHeader(day) + (isToday ? " • Hoje" : ""))
                .font(.subheadline.weight(.bold))
            Text("\(items.count) item(ns)")
                .font(.caption2)
                .foregroundStyle(.secondary)
            Spacer()
            if dayIncome > 0 {
                Text("+ \(BRLFormatters.currency(dayIncome))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(hex: "#10B981"))
            }
            if dayExpense > 0 {
                Text("- \(BRLFormatters.currency(dayExpense))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(hex: "#EF4444"))
            }
            Text("Saldo do dia: \(BRLFormatters.currency(dayNet))")
                .font(.caption.weight(.bold))
                .foregroundStyle(dayNet >= 0 ? Color(hex: "#10B981") : Color(hex: "#EF4444"))
        }
        .padding(.horizontal, 6)
        .padding(.top, 10)
        .padding(.bottom, 2)
    }

    private func transactionRenderKey(for tx: FinancialTransaction) -> String {
        let projStatus = store.transactionProjectionStatus(for: tx)
        let effAmt = store.effectiveTransactionAmount(for: tx)
        let isPayoff = store.isPlannedAmortizationFullPayoff(tx)
        let corrKey = tx.confirmedRealInterestCorrectionAmount.map { String(format: "%.2f", $0) }
            ?? tx.projectedInstallmentCorrectionAmount.map { String(format: "%.2f", $0) }
            ?? "0"
        return "\(tx.id.uuidString)-\(Int64(tx.date.timeIntervalSince1970))-\(String(format: "%.2f", tx.amount))-\(String(format: "%.2f", effAmt))-\(corrKey)-\(tx.isPaid)-\(tx.name)-\(tx.details)-\(tx.categoryId.uuidString)-\(tx.accountId.uuidString)-\(tx.ignoreInConsolidated)-\(projStatus.rawValue)-\(isPayoff)-\(store.dataRevision)"
    }

    @ViewBuilder
    private func transactionRow(_ tx: FinancialTransaction, intraAnalysis: IntraMonthCashFlowAnalysis? = nil) -> some View {
        let projStatus = store.transactionProjectionStatus(for: tx)
        let isShadowed = projStatus == .shadowed
        let isEligibleForBulk = !tx.isPaid && !isShadowed && !tx.isCreditCardExpense
        let isBulkSelected = isEligibleForBulk && selectedTransactionIds.contains(tx.id)
        let correctionBreakdown = store.installmentCorrectionBreakdown(for: tx)

        TransactionRowCardView(
            tx: tx,
            store: store,
            intraAnalysis: intraAnalysis,
            isBulkSelected: isBulkSelected,
            onToggleBulkSelection: { toggleBulkSelection(for: tx) },
            onTapPaymentAction: {
                if tx.isCreditCardInvoicePayment,
                   !tx.isPaid,
                   let cid = tx.creditCardId,
                   let ym = tx.creditCardInvoiceYearMonthKey {
                    let comps = CreditCardEngine.yearMonthComponents(fromKey: ym)
                    if let summary = store.invoiceSummary(for: cid, year: comps.year, month: comps.month) {
                        payingCreditCardInvoiceSummary = summary
                        return
                    }
                }
                if !tx.isPaid && correctionBreakdown != nil {
                    installmentPendingRealPaymentConfirmation = tx
                } else {
                    transactionPendingPaymentToggle = tx
                }
            },
            onCancelRecurring: { recurringTransactionPendingCancellation = tx },
            onCreateRule: {
                let rule = store.createReconciliationRule(from: tx)
                createdRuleBanner = "Regra \"\(rule.name)\" criada com sucesso!"
            },
            onEdit: { editingTransaction = tx },
            onDelete: { transactionPendingDeletion = tx }
        )
    }

    private struct InvoiceStripChipItem: Identifiable {
        let id: String
        let card: CreditCard
        let yearMonthKey: Int
        let summary: CreditCardInvoiceSummary
        let isDueInSelectedMonth: Bool
        let dueDayText: String
    }

    private var invoiceStripChips: [InvoiceStripChipItem] {
        let cal = store.calendar
        let selComps = cal.dateComponents([.year, .month], from: store.selectedMonth)
        guard let selYear = selComps.year, let selMonth = selComps.month else { return [] }
        let selYM = selYear * 100 + selMonth
        let monthTxs = store.transactionsForMonth(store.selectedMonth)

        let dateFmt = DateFormatter()
        dateFmt.locale = Locale(identifier: "pt_BR")
        dateFmt.dateFormat = "dd/MM"

        var items: [InvoiceStripChipItem] = []
        var seen = Set<String>()

        for card in store.activeCreditCards {
            // 1. Fatura com vencimento no mês selecionado
            if let dueSum = store.invoiceSummary(for: card.id, year: selYear, month: selMonth),
               dueSum.totalAmount > 0.001 || dueSum.status == .paid {
                let key = "\(card.id.uuidString)|\(selYM)"
                if seen.insert(key).inserted {
                    items.append(InvoiceStripChipItem(
                        id: key,
                        card: card,
                        yearMonthKey: selYM,
                        summary: dueSum,
                        isDueInSelectedMonth: true,
                        dueDayText: dateFmt.string(from: dueSum.dueDate)
                    ))
                }
            }

            // 2. Faturas em formação (compras deste mês que vencem em outro ciclo, ex: mês seguinte)
            let formingKeys = Set(monthTxs.compactMap { tx -> Int? in
                guard tx.isCreditCardExpense, tx.creditCardId == card.id else { return nil }
                return tx.creditCardInvoiceYearMonthKey
            }).sorted()

            for ym in formingKeys where ym != selYM {
                let key = "\(card.id.uuidString)|\(ym)"
                guard seen.insert(key).inserted else { continue }
                let comps = CreditCardEngine.yearMonthComponents(fromKey: ym)
                if let formSum = store.invoiceSummary(for: card.id, year: comps.year, month: comps.month),
                   formSum.totalAmount > 0.001 || formSum.status == .paid {
                    items.append(InvoiceStripChipItem(
                        id: key,
                        card: card,
                        yearMonthKey: ym,
                        summary: formSum,
                        isDueInSelectedMonth: false,
                        dueDayText: dateFmt.string(from: formSum.dueDate)
                    ))
                }
            }
        }
        return items.sorted { a, b in
            if a.isDueInSelectedMonth != b.isDueInSelectedMonth { return a.isDueInSelectedMonth }
            if a.yearMonthKey != b.yearMonthKey { return a.yearMonthKey < b.yearMonthKey }
            return a.card.name < b.card.name
        }
    }

    @ViewBuilder
    private var invoiceStatusStrip: some View {
        let chips = invoiceStripChips
        if !chips.isEmpty {
            let dueChips = chips.filter(\.isDueInSelectedMonth)
            let formingChips = chips.filter { !$0.isDueInSelectedMonth }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    if !dueChips.isEmpty {
                        Text("Vencem no mês:")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(dueChips) { item in
                            invoiceStripChipButton(item)
                        }
                    }

                    if !dueChips.isEmpty && !formingChips.isEmpty {
                        Divider().frame(height: 18).opacity(0.45)
                    }

                    if !formingChips.isEmpty {
                        Text("Em formação:")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(formingChips) { item in
                            invoiceStripChipButton(item)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(colorScheme == .dark ? Color(hex: "#1E1E22") : FinSenseTheme.nestedSurface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(FinSenseTheme.cardBorder(for: colorScheme), lineWidth: FinSenseTheme.hairlineWidth)
            )
        }
    }

    private func invoiceStripChipButton(_ item: InvoiceStripChipItem) -> some View {
        let status = item.summary.status
        let statusLabel: String = {
            switch status {
            case .paid: return "Paga"
            case .closed: return "Fechada"
            case .open: return "Aberta"
            }
        }()
        let statusColor: Color = {
            switch status {
            case .paid: return Color(hex: "#10B981")
            case .closed: return Color(hex: "#F59E0B")
            case .open: return Color(hex: "#94A3B8")
            }
        }()
        let iconName = status == .paid ? "checkmark.circle.fill" : (status == .closed ? "exclamationmark.circle.fill" : "creditcard.fill")

        return Button {
            store.selectedCreditCardIdForDetail = item.card.id
            store.selectedCreditCardInvoiceKeyForDetail = item.yearMonthKey
            store.selectedDestination = .creditCards
        } label: {
            HStack(spacing: 6) {
                Image(systemName: iconName)
                    .font(.caption2)
                    .foregroundStyle(statusColor)
                Text("\(item.card.name) (Venc. \(item.dueDayText))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                Text("· \(statusLabel) ·")
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(statusColor)
                Text(BRLFormatters.currency(item.summary.totalAmount))
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(statusColor.opacity(0.08))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(statusColor.opacity(0.24), lineWidth: 0.75)
                    )
            )
        }
        .buttonStyle(.plain)
        .help("Abrir fatura de \(item.card.name) (Venc. \(item.dueDayText)) em Cartões de Crédito.")
    }
}

public enum TransactionsViewMode: String, CaseIterable, Identifiable {
    case competence = "Competência"
    case cash = "Caixa / Conferência"
    public var id: String { rawValue }
}

private struct TransactionRowCardView: View {
    let tx: FinancialTransaction
    @ObservedObject var store: FinancialDataStore
    let intraAnalysis: IntraMonthCashFlowAnalysis?
    let isBulkSelected: Bool
    let onToggleBulkSelection: () -> Void
    let onTapPaymentAction: () -> Void
    let onCancelRecurring: () -> Void
    let onCreateRule: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered: Bool = false

    var body: some View {
        let isCutoffTx = intraAnalysis?.cutoffTransactionIds.contains(tx.id) == true
        let isDeepeningTx = intraAnalysis?.deepeningDeficitTransactionIds.contains(tx.id) == true
        let isRecoveryTx = intraAnalysis?.recoveryTransactionIds.contains(tx.id) == true
        let isInDeficitZone = intraAnalysis?.deficitZoneTransactionIds.contains(tx.id) == true
        let runningBalance = intraAnalysis?.runningBalanceByTransactionId[tx.id]

        let cat = store.category(for: tx.categoryId)
        let acc = store.account(for: tx.accountId)
        let card = store.creditCard(for: tx.creditCardId)
        let isFuture = store.isDateInFuture(tx.date, referenceNow: store.effectiveCurrentDate)
        let projStatus = store.transactionProjectionStatus(for: tx)
        let isShadowed = projStatus == .shadowed
        let isPlannedAmort = projStatus == .pendingAmortization
        let isPayoffPlannedAmort = !isShadowed && store.isPlannedAmortizationFullPayoff(tx)
        let effectiveAmount = store.effectiveTransactionAmount(for: tx)
        let correctionBreakdown = store.installmentCorrectionBreakdown(for: tx)
        let isEligibleForBulk = !tx.isPaid && !isShadowed && !tx.isCreditCardExpense

        VStack(alignment: .leading, spacing: 6) {
            if isCutoffTx {
                HStack(spacing: 8) {
                    Rectangle()
                        .fill(FinSenseTheme.coral.opacity(0.45))
                        .frame(height: 1)
                    HStack(spacing: 5) {
                        Image(systemName: "scissors")
                            .font(.system(size: 10, weight: .bold))
                        Text("Linha de Corte · Caixa negativo a partir daqui")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundStyle(FinSenseTheme.coral)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(FinSenseTheme.coral.opacity(0.12)))
                    .overlay(Capsule().strokeBorder(FinSenseTheme.coral.opacity(0.30), lineWidth: 0.75))
                    Rectangle()
                        .fill(FinSenseTheme.coral.opacity(0.45))
                        .frame(height: 1)
                }
                .padding(.vertical, 2)
            }

            HStack(spacing: 12) {
                if isInDeficitZone {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(FinSenseTheme.coral.opacity(0.85))
                        .frame(width: 3, height: 34)
                }

                Button(action: onToggleBulkSelection) {
                    Image(systemName: isEligibleForBulk
                          ? (isBulkSelected ? "checkmark.square.fill" : "square")
                          : (tx.isPaid ? "checkmark.square.fill" : "minus.square"))
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(isEligibleForBulk
                                         ? (isBulkSelected ? FinSenseTheme.emerald : Color.secondary.opacity(0.70))
                                         : Color.secondary.opacity(0.25))
                }
                .buttonStyle(.plain)
                .disabled(!isEligibleForBulk)
                .help(isEligibleForBulk
                      ? "Selecionar para pagamento/recebimento em massa"
                      : (tx.isPaid ? "Transação já liquidada" : "Transação suprimida"))

                CategoryBadgeView(category: cat, size: 38)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text(tx.name)
                            .font(.system(size: 13.5, weight: isPayoffPlannedAmort ? .bold : .semibold))
                            .foregroundStyle(isPayoffPlannedAmort ? FinSenseTheme.emerald : .primary)
                            .strikethrough(tx.ignoreInConsolidated || isShadowed, color: .secondary)

                        if isDeepeningTx && !isCutoffTx {
                            Text("Déficit")
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(FinSenseTheme.coral.opacity(0.14)))
                                .foregroundStyle(FinSenseTheme.coral)
                        } else if isRecoveryTx {
                            Label("Caixa Normalizado", systemImage: "arrow.up.right.circle.fill")
                                .font(.system(size: 9.5, weight: .bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(FinSenseTheme.emerald.opacity(0.14)))
                                .foregroundStyle(FinSenseTheme.emerald)
                        }

                        if let badge = tx.installmentBadge {
                            Text(badge)
                                .font(.caption2.bold())
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(FinSenseTheme.cyan.opacity(0.14)))
                                .foregroundStyle(FinSenseTheme.cyan)
                        }

                        if !isShadowed, let cb = correctionBreakdown {
                            if tx.isPaid, let realCorr = cb.confirmedRealCorrectionAmount {
                                let sign = realCorr >= 0 ? "+" : ""
                                Label(
                                    "Base: \(BRLFormatters.currency(cb.baseRegisteredAmount)) • Real: \(sign)\(BRLFormatters.currency(realCorr))",
                                    systemImage: "checkmark.seal.fill"
                                )
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(FinSenseTheme.emerald.opacity(0.14)))
                                .foregroundStyle(FinSenseTheme.emerald)
                            } else if cb.projectedCorrectionAmount > 0.001 {
                                Label(
                                    "Base: \(BRLFormatters.currency(cb.baseRegisteredAmount)) • Proj. (+\(cb.futureMonthStep)m): +\(BRLFormatters.currency(cb.projectedCorrectionAmount))",
                                    systemImage: "chart.line.uptrend.xyaxis"
                                )
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(FinSenseTheme.indigo.opacity(0.14)))
                                .foregroundStyle(FinSenseTheme.indigo)
                                .help("Aumento projetado pela média do documento (+\(BRLFormatters.currency(cb.averageMonthlyGrowth))/mês × \(cb.futureMonthStep)m)")
                            }
                        }

                        if isShadowed {
                            Label("Suprimida pelo plano (R$ 0,00)", systemImage: "eye.slash.fill")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color.secondary.opacity(0.16)))
                                .foregroundStyle(.secondary)
                        }

                        if isPayoffPlannedAmort {
                            Label("Quitação Planejada", systemImage: "checkmark.seal.fill")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(FinSenseTheme.emerald.opacity(0.18)))
                                .foregroundStyle(FinSenseTheme.emerald)
                        } else if isPlannedAmort {
                            Label("Amortização Planejada", systemImage: "wand.and.stars")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(FinSenseTheme.indigo.opacity(0.15)))
                                .foregroundStyle(FinSenseTheme.indigo)
                        }

                        if tx.recurrenceMode == .repeated {
                            Label("Repetida", systemImage: "repeat")
                                .font(.caption2)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(FinSenseTheme.indigo.opacity(0.13)))
                                .foregroundStyle(FinSenseTheme.indigo)
                        }

                        if tx.recurrenceMode == .recurring {
                            let freqLabel = tx.recurrenceFrequency?.shortTitle ?? "Mensal"
                            let isCanceled = tx.isCanceledRecurringSeries == true
                            Label(
                                isCanceled ? "Recorrente (Cancelada)" : "Recorrente • \(freqLabel)",
                                systemImage: "arrow.triangle.2.circlepath"
                            )
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill((isCanceled ? Color.secondary : FinSenseTheme.cyan).opacity(0.14)))
                            .foregroundStyle(isCanceled ? Color.secondary : FinSenseTheme.cyan)
                        }

                        if tx.ignoreInConsolidated {
                            Text("Ignorado")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(FinSenseTheme.amber.opacity(0.15)))
                                .foregroundStyle(FinSenseTheme.amber)
                        }

                        if tx.isCreditCardInvoicePayment {
                            Label("Pagamento de Fatura", systemImage: "creditcard.and.123")
                                .font(.caption2.bold())
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(FinSenseTheme.indigo.opacity(0.16)))
                                .foregroundStyle(FinSenseTheme.indigo)
                        } else if tx.isCreditCardExpense, let card {
                            let invLabel: String = {
                                if let ym = tx.creditCardInvoiceYearMonthKey {
                                    let c = CreditCardEngine.yearMonthComponents(fromKey: ym)
                                    return " • \(CreditCardEngine.shortInvoiceLabel(year: c.year, month: c.month))"
                                }
                                return ""
                            }()
                            Label("💳 \(card.name)\(invLabel)", systemImage: "creditcard.fill")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(Color(hex: card.colorHex).opacity(0.15)))
                                .foregroundStyle(Color(hex: card.colorHex))
                        }

                        if tx.needsReview == true {
                            HStack(spacing: 4) {
                                Label("Revisar", systemImage: "applepay")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(FinSenseTheme.amber.opacity(0.16)))
                                    .foregroundStyle(FinSenseTheme.amber)
                                Button {
                                    store.approveTransactionReview(tx.id)
                                } label: {
                                    Label("Aprovar", systemImage: "checkmark")
                                        .font(.caption2.bold())
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(FinSenseTheme.emerald.opacity(0.16)))
                                        .foregroundStyle(FinSenseTheme.emerald)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if tx.isReimbursable == true {
                            let rem = tx.remainingReimbursableAmount
                            let debtorName = (tx.reimbursableDebtor?.isEmpty == false ? tx.reimbursableDebtor! : "A Receber")
                            Label(
                                tx.isReimbursementSettled == true
                                    ? "Reembolsado (\(debtorName))"
                                    : "Reembolsável: \(BRLFormatters.currency(rem, currencyCode: tx.effectiveCurrencyCode))",
                                systemImage: "arrow.uturn.backward.circle.fill"
                            )
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill((tx.isReimbursementSettled == true ? FinSenseTheme.emerald : FinSenseTheme.amber).opacity(0.15)))
                            .foregroundStyle(tx.isReimbursementSettled == true ? FinSenseTheme.emerald : FinSenseTheme.amber)
                        }

                        if let attName = tx.attachmentName, let attPath = tx.attachmentPath {
                            Button {
                                NSWorkspace.shared.open(URL(fileURLWithPath: attPath))
                            } label: {
                                Label(attName, systemImage: "paperclip")
                                    .font(.caption2)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.secondary.opacity(0.14)))
                            }
                            .buttonStyle(.plain)
                            .help("Abrir anexo: \(attName)")
                        }
                    }

                    HStack(spacing: 8) {
                        Text(BRLFormatters.shortDate(tx.date))
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if let cat {
                            Text("• \(cat.name)")
                                .font(.caption)
                                .foregroundStyle(Color(hex: cat.colorHex))
                        }

                        if let acc {
                            Text("• \(acc.name)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if let card, tx.isCreditCardExpense {
                            Text("• 💳 \(card.name)")
                                .font(.caption)
                                .foregroundStyle(Color(hex: card.colorHex))
                        }

                        if !tx.details.isEmpty {
                            Text("• \(tx.details)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 8)

                // Paid / Received Status & Action Button (fixed position)
                if tx.isCreditCardExpense {
                    let invoiceComps: (year: Int, month: Int)? = {
                        if let ym = tx.creditCardInvoiceYearMonthKey {
                            return CreditCardEngine.yearMonthComponents(fromKey: ym)
                        }
                        if let cid = tx.creditCardId, let card = store.creditCard(for: cid) {
                            let alloc = CreditCardEngine.allocateInvoice(forPurchaseDate: tx.date, card: card, calendar: store.calendar)
                            return (alloc.year, alloc.month)
                        }
                        return nil
                    }()
                    let invoiceSum: CreditCardInvoiceSummary? = {
                        guard let cid = tx.creditCardId, let comps = invoiceComps else { return nil }
                        return store.invoiceSummary(for: cid, year: comps.year, month: comps.month)
                    }()
                    let invStatus = invoiceSum?.status ?? .open
                    let shortLabel = invoiceComps.map { CreditCardEngine.shortInvoiceLabel(year: $0.year, month: $0.month, calendar: store.calendar) } ?? ""
                    let badgeText: String = {
                        switch invStatus {
                        case .open:
                            return shortLabel.isEmpty ? "Fatura · Aberta" : "Fatura \(shortLabel) · Aberta"
                        case .closed:
                            return shortLabel.isEmpty ? "Fatura · Fechada" : "Fatura \(shortLabel) · Fechada"
                        case .paid:
                            return shortLabel.isEmpty ? "Fatura · Paga ✓" : "Fatura \(shortLabel) · Paga ✓"
                        }
                    }()
                    let badgeColor: Color = {
                        switch invStatus {
                        case .open: return Color(hex: "#94A3B8")
                        case .closed: return Color(hex: "#F59E0B")
                        case .paid: return Color(hex: "#10B981")
                        }
                    }()

                    Button {
                        if let cid = tx.creditCardId {
                            store.selectedCreditCardIdForDetail = cid
                        }
                        if let comps = invoiceComps {
                            store.selectedCreditCardInvoiceKeyForDetail = comps.year * 100 + comps.month
                        }
                        store.selectedDestination = .creditCards
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: invStatus == .paid ? "checkmark.circle.fill" : (invStatus == .closed ? "exclamationmark.circle" : "creditcard"))
                                .font(.caption2)
                            Text(badgeText)
                                .font(.caption.weight(.medium))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(badgeColor.opacity(invStatus == .open ? 0.10 : 0.12))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(badgeColor.opacity(invStatus == .open ? 0.22 : 0.30), lineWidth: 0.75)
                                )
                        )
                        .foregroundStyle(badgeColor)
                    }
                    .buttonStyle(.plain)
                    .help("Compra lançada no cartão de crédito (não exige pagamento avulso). Clique para abrir a fatura correspondente.")
                } else {
                    Button(action: onTapPaymentAction) {
                        let buttonLabel: String = {
                            if tx.isPaid {
                                return tx.type == .expense ? "Pago" : "Recebido"
                            }
                            if tx.isCreditCardInvoicePayment { return "Pagar Fatura" }
                            if isPayoffPlannedAmort { return "Confirmar Liquidação" }
                            if isPlannedAmort { return "Confirmar Pagamento" }
                            if correctionBreakdown != nil { return "Confirmar & Pagar" }
                            return tx.type == .expense ? "Pagar" : "Receber"
                        }()
                        let buttonIcon: String = {
                            if tx.isPaid { return "checkmark.circle.fill" }
                            if tx.isCreditCardInvoicePayment { return "creditcard.and.123" }
                            if isPayoffPlannedAmort || isPlannedAmort { return "checkmark.seal.fill" }
                            return tx.type == .expense ? "creditcard.fill" : "arrow.down.circle.fill"
                        }()
                        let buttonTint: Color = {
                            if tx.isPaid { return FinSenseTheme.emerald }
                            if tx.isCreditCardInvoicePayment { return FinSenseTheme.indigo }
                            if isPayoffPlannedAmort { return FinSenseTheme.emerald }
                            if isPlannedAmort { return FinSenseTheme.indigo }
                            return tx.type == .expense ? FinSenseTheme.cyan : FinSenseTheme.amber
                        }()

                        HStack(spacing: 5) {
                            Image(systemName: buttonIcon)
                            Text(buttonLabel)
                                .font(.caption.weight(.semibold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Capsule()
                                .fill(buttonTint.opacity(tx.isPaid ? 0.10 : 0.16))
                                .overlay(
                                    Capsule()
                                        .strokeBorder(tx.isPaid ? Color.clear : buttonTint.opacity(0.45), lineWidth: 0.9)
                                )
                        )
                        .foregroundStyle(tx.isPaid ? buttonTint.opacity(0.85) : buttonTint)
                    }
                    .buttonStyle(.plain)
                    .disabled(isShadowed)
                    .help(tx.isPaid ? "Clique para desfazer liquidação" : (isFuture ? "Pagar/Receber agora (movida para hoje após confirmação)" : "Liquidar transação"))
                }

                // Hover-revealed context actions inside fixed-width slot (zero layout shift!)
                HStack(spacing: 3) {
                    if tx.recurrenceMode == .recurring && tx.isCanceledRecurringSeries != true {
                        Button(action: onCancelRecurring) {
                            Image(systemName: "stop.circle")
                                .foregroundStyle(FinSenseTheme.amber)
                                .frame(width: 24, height: 24)
                        }
                        .buttonStyle(.borderless)
                        .help("Cancelar recorrência / assinatura")
                    }

                    Button(action: onCreateRule) {
                        Image(systemName: "wand.and.stars")
                            .foregroundStyle(FinSenseTheme.indigo)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.borderless)
                    .help("Criar regra determinística a partir desta transação")

                    Button(action: onEdit) {
                        Image(systemName: "pencil")
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.borderless)
                    .help("Editar transação")

                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                            .foregroundStyle(FinSenseTheme.coral)
                            .frame(width: 24, height: 24)
                    }
                    .buttonStyle(.borderless)
                    .help("Excluir transação")
                }
                .frame(width: 108, alignment: .trailing)
                .opacity(isHovered ? 1.0 : 0.0)
                .allowsHitTesting(isHovered)
                .animation(.snappy(duration: 0.16), value: isHovered)

                // Fixed Right-Aligned Amount + Running Balance Column
                VStack(alignment: .trailing, spacing: 1) {
                    Text((tx.type == .expense ? "- " : "+ ") + BRLFormatters.currency(effectiveAmount, currencyCode: tx.effectiveCurrencyCode))
                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                        .foregroundStyle(
                            (tx.ignoreInConsolidated || isShadowed)
                                ? Color.secondary
                                : (isPayoffPlannedAmort ? FinSenseTheme.emerald : (isPlannedAmort ? FinSenseTheme.indigo : (tx.type == .expense ? FinSenseTheme.coral : FinSenseTheme.emerald)))
                        )
                        .monospacedDigit()
                    if tx.effectiveCurrencyCode != "BRL" {
                        Text("≈ \(BRLFormatters.currency(store.effectiveTransactionAmountInBRL(for: tx)))")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    if isShadowed || abs(effectiveAmount - tx.amount) > 0.01 {
                        Text(BRLFormatters.currency(tx.amount))
                            .font(.caption2)
                            .strikethrough(true, color: .secondary)
                            .foregroundStyle(.secondary)
                    } else if let cb = correctionBreakdown {
                        if tx.isPaid, let realCorr = cb.confirmedRealCorrectionAmount {
                            let sign = realCorr >= 0 ? "+" : ""
                            Text("Base: \(BRLFormatters.currency(cb.baseRegisteredAmount)) (\(sign)\(BRLFormatters.currency(realCorr)) real)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(FinSenseTheme.emerald)
                        } else if cb.projectedCorrectionAmount > 0.001 {
                            Text("Base: \(BRLFormatters.currency(cb.baseRegisteredAmount)) (+\(BRLFormatters.currency(cb.projectedCorrectionAmount)) proj.)")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(FinSenseTheme.indigo)
                        }
                    }
                    if let rb = runningBalance {
                        Text("Saldo: \(BRLFormatters.currency(rb))")
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(rb < -0.005 ? FinSenseTheme.coral : .secondary)
                    }
                }
                .frame(minWidth: 145, alignment: .trailing)
            }
            .opacity(isShadowed ? 0.50 : 1.0)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        isInDeficitZone
                            ? FinSenseTheme.coral.opacity(0.05)
                            : (isPayoffPlannedAmort
                                ? FinSenseTheme.emerald.opacity(0.08)
                                : (isPlannedAmort
                                    ? FinSenseTheme.indigo.opacity(0.05)
                                    : (isHovered ? FinSenseTheme.nestedSurface(for: colorScheme) : FinSenseTheme.elevatedSurface(for: colorScheme))))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isInDeficitZone
                            ? FinSenseTheme.coral.opacity(0.32)
                            : (isPayoffPlannedAmort
                                ? FinSenseTheme.emerald.opacity(0.42)
                                : (isPlannedAmort
                                    ? FinSenseTheme.indigo.opacity(0.25)
                                    : FinSenseTheme.cardBorder(for: colorScheme))),
                        lineWidth: (isInDeficitZone || isPayoffPlannedAmort) ? 1 : FinSenseTheme.hairlineWidth
                    )
            )
            .onHover { hovering in
                isHovered = hovering
            }
        }
    }
}

extension Color {
    static let amberWarning = Color(hex: "#D97706")
}

// MARK: - Transaction Editor Sheet (Create Expense / Create Income / Edit + Series Edit Scope Prompt)

public struct TransactionEditorSheet: View {
    @ObservedObject public var store: FinancialDataStore
    @ObservedObject public var llmService: LocalLLMService
    @Environment(\.dismiss) private var dismiss

    public let existingTransaction: FinancialTransaction?
    public let initialCreditCardId: UUID?

    @State private var type: TransactionType
    @State private var name: String = ""
    @State private var details: String = ""
    @State private var amountText: String = ""
    @State private var date: Date = Date()
    @State private var isPaid: Bool = true // Marcado por default quando não está no futuro!
    @State private var categoryId: UUID = UUID()
    @State private var accountId: UUID = UUID()
    @State private var paymentMethodIsCard: Bool = false
    @State private var selectedCreditCardId: UUID? = nil
    @State private var selectedCreditCardInvoiceKey: Int? = nil
    @State private var invoiceManuallySelected: Bool = false
    @State private var ignoreInConsolidated: Bool = false
    @State private var attachmentPath: String? = nil
    @State private var attachmentName: String? = nil
    @State private var currencyCode: String = "BRL"
    @State private var isReimbursable: Bool = false
    @State private var reimbursableAmountText: String = ""
    @State private var reimbursableDebtor: String = ""

    // Modalidade de lançamento (Único, Parcelado, Repetido, Recorrente) e Frequência
    @State private var recurrenceMode: TransactionRecurrenceMode = .single
    @State private var installmentsOrMonthsCount: Int = 2
    @State private var recurrenceFrequency: RecurrenceFrequency = .monthly

    // Repasse Bidirecional entre Perfis (Global ↔ Perfil Secundário)
    @State private var isProfileTransferEnabled: Bool = false
    @State private var selectedTargetProfileId: UUID? = nil
    @State private var selectedGlobalReturnAccountId: UUID? = nil

    @State private var showEmbeddedStatementImporter: Bool = false
    @State private var showRemoveAttachmentConfirmation: Bool = false
    @State private var pendingSeriesUpdateTransaction: FinancialTransaction? = nil
    @State private var validationError: String? = nil

    public init(
        store: FinancialDataStore,
        llmService: LocalLLMService,
        initialType: TransactionType,
        existingTransaction: FinancialTransaction? = nil,
        initialCreditCardId: UUID? = nil
    ) {
        self.store = store
        self.llmService = llmService
        self.existingTransaction = existingTransaction
        self.initialCreditCardId = initialCreditCardId
        _type = State(initialValue: existingTransaction?.type ?? initialType)
    }

    private var isSelectedDateInFuture: Bool {
        store.isDateInFuture(date)
    }

    public var body: some View {
        let baseModes = TransactionRecurrenceMode.availableModes(for: type)
        let availableModes = (existingTransaction == nil && isProfileTransferEnabled)
            ? baseModes.filter { $0 != .installment }
            : baseModes

        VStack(alignment: .leading, spacing: 18) {
            // Top bar
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(existingTransaction == nil ? "Criar \(type.title)" : "Editar \(type.title)")
                        .font(.title2.bold())
                    Text("Preencha os dados manualmente ou importe um relatório/extrato com análise via LLM local")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                if existingTransaction == nil {
                    Button {
                        store.requireInstalledLLM(forFeature: "Importar Relatório com LLM Local") {
                            showEmbeddedStatementImporter = true
                        }
                    } label: {
                        Label(
                            "Importar",
                            systemImage: "sparkles.rectangle.stack.fill"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(hex: "#6366F1"))
                }
            }

            Divider()

            // Type selector
            Picker("Tipo de Lançamento", selection: $type) {
                ForEach(TransactionType.allCases) { t in
                    Text(t.title).tag(t)
                }
            }
            .pickerStyle(.segmented)
            .onChange(of: type) { _, newType in
                if let firstCat = store.categories(for: newType).first {
                    categoryId = firstCat.id
                }
                if newType == .income && recurrenceMode == .installment {
                    recurrenceMode = .single
                }
            }

            Form {
                Section("Dados Principais") {
                    BorderedTextField(
                        label: "Nome da Transação",
                        placeholder: type == .expense
                            ? "Ex: Energia CPFL, Água, Wellhub, Netflix, Prime Video"
                            : "Ex: Salário Mensal, Aluguel Recebido, Dividendos",
                        text: $name
                    )

                    HStack(alignment: .bottom, spacing: 14) {
                        BRLCurrencyTextField(
                            label: type == .expense && recurrenceMode == .installment
                                ? "Valor Cheio Total (R$)"
                                : "Valor (R$)",
                            text: $amountText
                        )

                        DatePicker("Data", selection: $date, displayedComponents: [.date])
                            .onChange(of: date) { oldDate, newDate in
                                // Ao alterar a data para o futuro, desmarca "pago" automaticamente para preservar a nova data escolhida
                                if store.isDateInFuture(newDate, referenceNow: store.effectiveCurrentDate) && !store.calendar.isDate(oldDate, inSameDayAs: newDate) {
                                    isPaid = false
                                }
                            }
                    }

                    BorderedTextField(
                        label: "Detalhes / Observações (Opcional)",
                        placeholder: "Ex: Assinatura anual, conta de consumo, NF",
                        text: $details
                    )
                }

                Section("Classificação e Conta") {
                    Picker("Categoria", selection: $categoryId) {
                        ForEach(store.categories(for: type)) { cat in
                            Label(cat.name, systemImage: cat.iconSymbol)
                                .tag(cat.id)
                        }
                    }

                    if type == .expense && store.isActiveProfileMain && !store.activeCreditCards.isEmpty {
                        Picker("Meio de Pagamento", selection: $paymentMethodIsCard) {
                            Text("Conta Bancária / Dinheiro").tag(false)
                            Text("Cartão de Crédito").tag(true)
                        }
                        .pickerStyle(.segmented)
                    }

                    if paymentMethodIsCard && type == .expense && store.isActiveProfileMain && !store.activeCreditCards.isEmpty {
                        Picker("Cartão de Crédito", selection: $selectedCreditCardId) {
                            ForEach(store.activeCreditCards) { card in
                                Text("💳 \(card.name) (Disp: \(BRLFormatters.currency(store.availableLimit(for: card.id))))")
                                    .tag(UUID?.some(card.id))
                            }
                        }

                        if let card = store.creditCard(for: selectedCreditCardId) {
                            let options = store.selectableCreditCardInvoices(
                                for: card,
                                purchaseDate: date,
                                additionalKey: selectedCreditCardInvoiceKey
                            )
                            let chosenYM = selectedCreditCardInvoiceKey ?? store.defaultCreditCardInvoiceKey(forPurchaseDate: date, card: card)
                            let chosenComps = CreditCardEngine.yearMonthComponents(fromKey: chosenYM)
                            let dates = CreditCardEngine.closingAndDueDates(
                                forInvoiceYear: chosenComps.year,
                                month: chosenComps.month,
                                card: card
                            )

                            Picker("Fatura de Cobrança", selection: Binding(
                                get: { selectedCreditCardInvoiceKey ?? store.defaultCreditCardInvoiceKey(forPurchaseDate: date, card: card) },
                                set: { newYM in
                                    selectedCreditCardInvoiceKey = newYM
                                    invoiceManuallySelected = true
                                }
                            )) {
                                ForEach(options, id: \.yearMonthKey) { opt in
                                    Text(opt.label).tag(opt.yearMonthKey)
                                }
                            }

                            HStack(spacing: 8) {
                                Image(systemName: "calendar.badge.clock")
                                    .foregroundStyle(Color(hex: card.colorHex))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Esta compra entrará na fatura de \(CreditCardEngine.fullInvoiceLabel(year: chosenComps.year, month: chosenComps.month)).")
                                        .font(.caption.weight(.semibold))
                                    Text("Fechamento dia \(card.closingDay) (\(BRLFormatters.shortDate(dates.closingDate))) • Vencimento dia \(card.dueDay) (\(BRLFormatters.shortDate(dates.dueDate))).")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: card.colorHex).opacity(0.08)))
                        }
                    } else if store.activeAccounts.isEmpty {
                        HStack {
                            Text("Nenhuma conta cadastrada.")
                                .font(.caption)
                                .foregroundStyle(.orange)
                            Spacer()
                            Button("Ir para Contas") {
                                dismiss()
                                store.selectedDestination = .settings
                                store.selectedSettingsSection = .accounts
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    } else {
                        Picker("Conta Bancária", selection: $accountId) {
                            ForEach(store.activeAccounts) { acc in
                                Text(acc.name).tag(acc.id)
                            }
                        }
                    }

                    if let existing = existingTransaction, existing.transactionOrigin == .profileTransfer {
                        let partnerProfileName = store.profile(for: existing.targetProfileId)?.name ?? "Outro Perfil"
                        HStack(spacing: 8) {
                            Image(systemName: "arrow.left.arrow.right.circle.fill")
                                .foregroundStyle(FinSenseTheme.indigo)
                            Text("Repasse vinculado com \(partnerProfileName): edições de valor, data, categoria ou status sincronizam automaticamente.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 4)
                    } else if existingTransaction == nil && type == .expense && !paymentMethodIsCard {
                        if store.isActiveProfileMain && !store.secondaryProfiles.isEmpty {
                            Toggle("Destinar a um Perfil", isOn: $isProfileTransferEnabled)
                                .onChange(of: isProfileTransferEnabled) { _, enabled in
                                    if enabled && recurrenceMode == .installment {
                                        recurrenceMode = .single
                                    }
                                    if selectedTargetProfileId == nil {
                                        selectedTargetProfileId = store.secondaryProfiles.first?.id
                                    }
                                }

                            if isProfileTransferEnabled {
                                Picker("Perfil de Destino", selection: $selectedTargetProfileId) {
                                    ForEach(store.secondaryProfiles) { prof in
                                        Label(prof.name, systemImage: prof.icon)
                                            .tag(UUID?.some(prof.id))
                                    }
                                }
                                Text("Lança despesa aqui (impacta orçamento) e espelha receita na Carteira Interna do perfil escolhido. Quando pendente, aparece como Previsto no destino.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        } else if !store.isActiveProfileMain {
                            let globalAccounts = store.accounts.filter { ($0.profileId ?? store.mainProfileId) == store.mainProfileId }
                            if !globalAccounts.isEmpty {
                                Toggle("Devolver para Global (\(store.mainProfile.name))", isOn: $isProfileTransferEnabled)
                                    .onChange(of: isProfileTransferEnabled) { _, enabled in
                                        if enabled && recurrenceMode == .installment {
                                            recurrenceMode = .single
                                        }
                                        if selectedGlobalReturnAccountId == nil {
                                            selectedGlobalReturnAccountId = globalAccounts.first?.id
                                        }
                                    }

                                if isProfileTransferEnabled {
                                    Picker("Conta de Destino (\(store.mainProfile.name))", selection: $selectedGlobalReturnAccountId) {
                                        ForEach(globalAccounts) { acc in
                                            Text(acc.name).tag(UUID?.some(acc.id))
                                        }
                                    }
                                    Text("Debita a carteira interna deste perfil e credita atomicamente a conta selecionada em \(store.mainProfile.name).")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                if existingTransaction == nil {
                    Section(type == .expense ? "Modalidade de Pagamento (Único, Parcelado, Repetido ou Recorrente)" : "Modalidade de Recebimento (Único, Repetido ou Recorrente)") {
                        Picker("Modalidade", selection: $recurrenceMode) {
                            ForEach(availableModes) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        if recurrenceMode == .installment && type == .expense {
                            if paymentMethodIsCard {
                                HStack(spacing: 6) {
                                    Text("Parcelamento rápido:")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    ForEach([2, 3, 6, 10, 12], id: \.self) { count in
                                        Button("\(count)x") {
                                            installmentsOrMonthsCount = count
                                        }
                                        .buttonStyle(.bordered)
                                        .tint(installmentsOrMonthsCount == count ? Color.accentColor : .secondary)
                                        .controlSize(.small)
                                    }
                                }
                            }

                            EditableIntegerStepperField(
                                label: "Quantidade de Parcelas (Digite ou ajuste)",
                                value: $installmentsOrMonthsCount,
                                range: 2...240,
                                unitSuffix: "parcelas"
                            )
                            if let totalVal = BRLFormatters.parseAmount(amountText), totalVal > 0 {
                                let parts = CreditCardEngine.splitInstallmentsExactCents(totalAmount: totalVal, count: installmentsOrMonthsCount)
                                let firstPart = parts.first ?? 0
                                let tailPart = parts.last ?? firstPart
                                if abs(firstPart - tailPart) > 0.001 {
                                    Text("1ª parcela de \(BRLFormatters.currency(firstPart)) + \(installmentsOrMonthsCount - 1)x de \(BRLFormatters.currency(tailPart)) somando exatamente \(BRLFormatters.currency(totalVal)).")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text("Serão criadas \(installmentsOrMonthsCount) parcelas mensais de \(BRLFormatters.currency(firstPart)) somando o valor cheio de \(BRLFormatters.currency(totalVal)).")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } else if recurrenceMode == .repeated {
                            EditableIntegerStepperField(
                                label: "Quantidade de Meses em Repetir (Digite ou ajuste)",
                                value: $installmentsOrMonthsCount,
                                range: 2...240,
                                unitSuffix: "meses"
                            )
                            if let monthlyVal = BRLFormatters.parseAmount(amountText), monthlyVal > 0 {
                                Text("O mesmo valor de \(BRLFormatters.currency(monthlyVal)) será repetido por \(installmentsOrMonthsCount) meses consecutivos.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } else if recurrenceMode == .recurring {
                            Picker("Frequência da Recorrência", selection: $recurrenceFrequency) {
                                ForEach(RecurrenceFrequency.allCases) { freq in
                                    Text(freq.title).tag(freq)
                                }
                            }
                            if let recVal = BRLFormatters.parseAmount(amountText), recVal > 0 {
                                Text("Cobrança/recebimento contínuo (\(recurrenceFrequency.shortTitle)) no valor de \(BRLFormatters.currency(recVal)) enquanto não for cancelado.")
                                    .font(.caption)
                                    .foregroundStyle(Color(hex: "#06B6D4"))
                            } else {
                                Text("Ideal para contas contínuas (Energia, Água, Wellhub, Netflix mensal, Prime Video anual, Salário). Existirá automaticamente nos períodos futuros até você cancelar.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Status, Consolidação e Anexo") {
                    if paymentMethodIsCard && type == .expense {
                        Label(
                            "Lançamento em Cartão de Crédito: entra nos gráficos/orçamentos por Competência e debita da conta bancária apenas no pagamento da fatura.",
                            systemImage: "creditcard.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    } else {
                        Toggle(
                            type == .expense ? "Pago (Desmarque para despesa não paga)" : "Recebido (Desmarque para receita pendente)",
                            isOn: $isPaid
                        )

                        if isSelectedDateInFuture && isPaid {
                            Text("Data no futuro (\(BRLFormatters.shortDate(date))): ao salvar como \(type == .expense ? "paga" : "recebida"), a transação será movida para a data de hoje (\(BRLFormatters.shortDate(Date()))).")
                                .font(.caption2)
                                .foregroundStyle(.orange)
                        }
                    }

                    Toggle(
                        "Ignorar no consolidado (Apenas registro, não soma/desconta no saldo)",
                        isOn: $ignoreInConsolidated
                    )

                    Picker("Moeda", selection: $currencyCode) {
                        ForEach(SupportedCurrency.allCases) { cur in
                            Text(cur.displayName).tag(cur.rawValue)
                        }
                    }

                    if type == .expense {
                        Toggle("Despesa Reembolsável / A Receber", isOn: $isReimbursable)
                        if isReimbursable {
                            HStack(spacing: 12) {
                                BorderedTextField(
                                    label: "Valor Reembolsável (deixe vazio = integral)",
                                    placeholder: "Ex: 150,00",
                                    text: $reimbursableAmountText
                                )
                                BorderedTextField(
                                    label: "Devedor (Ex: Empresa, João)",
                                    placeholder: "Nome do terceiro",
                                    text: $reimbursableDebtor
                                )
                            }
                        }
                    }

                    HStack {
                        Text("Anexo (Opcional):")
                        Spacer()
                        if let attName = attachmentName {
                            HStack(spacing: 6) {
                                Image(systemName: "paperclip")
                                Text(attName)
                                    .font(.caption)
                                    .lineLimit(1)
                                Button("Remover") {
                                    showRemoveAttachmentConfirmation = true
                                }
                                .buttonStyle(.link)
                            }
                        } else {
                            Button {
                                if let url = MacFilePicker.pickAttachmentFile(),
                                   let saved = store.copyAttachmentToStorage(from: url) {
                                    attachmentPath = saved.path
                                    attachmentName = saved.fileName
                                }
                            } label: {
                                Label("Anexar Arquivo do Mac...", systemImage: "paperclip")
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)

            if let validationError {
                Text(validationError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("Cancelar") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(existingTransaction == nil ? "Salvar \(type.title)" : "Atualizar \(type.title)") {
                    saveAction()
                }
                .buttonStyle(.borderedProminent)
                .tint(type == .expense ? Color(hex: "#EF4444") : Color(hex: "#10B981"))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 640, height: 640)
        .onAppear {
            if let existing = existingTransaction {
                type = existing.type
                name = existing.name
                details = existing.details
                amountText = BRLFormatters.currency(existing.amount)
                date = existing.date
                isPaid = existing.isPaid
                categoryId = existing.categoryId
                accountId = existing.accountId
                if let cardId = existing.creditCardId {
                    paymentMethodIsCard = true
                    selectedCreditCardId = cardId
                    if let card = store.creditCard(for: cardId) {
                        selectedCreditCardInvoiceKey = existing.creditCardInvoiceYearMonthKey
                            ?? store.defaultCreditCardInvoiceKey(forPurchaseDate: existing.date, card: card)
                    }
                    invoiceManuallySelected = true
                } else {
                    paymentMethodIsCard = false
                    selectedCreditCardId = store.activeCreditCards.first?.id
                    if let firstCard = store.activeCreditCards.first {
                        selectedCreditCardInvoiceKey = store.defaultCreditCardInvoiceKey(forPurchaseDate: existing.date, card: firstCard)
                    }
                    invoiceManuallySelected = false
                }
                ignoreInConsolidated = existing.ignoreInConsolidated
                attachmentPath = existing.attachmentPath
                attachmentName = existing.attachmentName
                currencyCode = existing.effectiveCurrencyCode
                isReimbursable = existing.isReimbursable ?? false
                if let rAmt = existing.reimbursableAmount {
                    reimbursableAmountText = BRLFormatters.currency(rAmt, currencyCode: existing.effectiveCurrencyCode)
                }
                reimbursableDebtor = existing.reimbursableDebtor ?? ""
                recurrenceMode = existing.recurrenceMode
                recurrenceFrequency = existing.recurrenceFrequency ?? .monthly
            } else {
                // Sempre aponta a data inicial para o mês filtrado (`store.selectedMonth`)!
                let defaultDate = store.defaultTransactionDateForSelectedMonth()
                date = defaultDate
                isPaid = !store.isDateInFuture(defaultDate)
                categoryId = store.fallbackCategoryId(for: type)
                if !store.isActiveProfileMain,
                   let wallet = store.internalWalletAccount(for: store.activeProfile.id) {
                    accountId = wallet.id
                } else {
                    accountId = store.activeAccounts.first?.id ?? UUID()
                }
                selectedTargetProfileId = store.secondaryProfiles.first?.id
                selectedGlobalReturnAccountId = store.accounts.first {
                    ($0.profileId ?? store.mainProfileId) == store.mainProfileId
                }?.id
                if store.isActiveProfileMain,
                   let initCardId = initialCreditCardId,
                   let card = store.creditCard(for: initCardId) {
                    paymentMethodIsCard = true
                    selectedCreditCardId = initCardId
                    selectedCreditCardInvoiceKey = store.defaultCreditCardInvoiceKey(forPurchaseDate: defaultDate, card: card)
                } else {
                    paymentMethodIsCard = false
                    selectedCreditCardId = store.activeCreditCards.first?.id
                    if let firstCard = store.activeCreditCards.first {
                        selectedCreditCardInvoiceKey = store.defaultCreditCardInvoiceKey(forPurchaseDate: defaultDate, card: firstCard)
                    }
                }
                invoiceManuallySelected = false
            }
        }
        .onChange(of: date) { _, newDate in
            if !invoiceManuallySelected, let card = store.creditCard(for: selectedCreditCardId) {
                selectedCreditCardInvoiceKey = store.defaultCreditCardInvoiceKey(forPurchaseDate: newDate, card: card)
            }
        }
        .onChange(of: selectedCreditCardId) { _, newCardId in
            if !invoiceManuallySelected || existingTransaction == nil, let card = store.creditCard(for: newCardId) {
                selectedCreditCardInvoiceKey = store.defaultCreditCardInvoiceKey(forPurchaseDate: date, card: card)
                invoiceManuallySelected = false
            }
        }
        .sheet(isPresented: $showEmbeddedStatementImporter) {
            StatementImportSheet(
                store: store,
                llmService: llmService,
                initialFilterMode: type == .expense ? .expensesOnly : .incomesOnly,
                onCompleteImport: {
                    dismiss()
                }
            )
        }
        .alert("Confirmar Remoção de Anexo", isPresented: $showRemoveAttachmentConfirmation) {
            Button("Remover Anexo", role: .destructive) {
                attachmentPath = nil
                attachmentName = nil
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Deseja realmente remover o anexo \"\(attachmentName ?? "")\" desta transação?")
        }
        .alert(
            "Como deseja aplicar a alteração?",
            isPresented: Binding(
                get: { pendingSeriesUpdateTransaction != nil },
                set: { if !$0 { pendingSeriesUpdateTransaction = nil } }
            ),
            presenting: pendingSeriesUpdateTransaction
        ) { updatedTx in
            Button("Alterar em todas as parcelas") {
                store.updateTransaction(updatedTx, scope: .allInSeries, preserveExplicitCreditCardInvoice: updatedTx.creditCardId != nil)
                pendingSeriesUpdateTransaction = nil
                dismiss()
            }
            Button("Somente naquela transação") {
                store.updateTransaction(updatedTx, scope: .onlyThis, preserveExplicitCreditCardInvoice: updatedTx.creditCardId != nil)
                pendingSeriesUpdateTransaction = nil
                dismiss()
            }
            Button("Da transação atual e todas no futuro") {
                store.updateTransaction(updatedTx, scope: .thisAndFuture, preserveExplicitCreditCardInvoice: updatedTx.creditCardId != nil)
                pendingSeriesUpdateTransaction = nil
                dismiss()
            }
            Button("Cancelar", role: .cancel) {
                pendingSeriesUpdateTransaction = nil
            }
        } message: { updatedTx in
            Text("Este lançamento faz parte de uma série (\(updatedTx.recurrenceMode.title.lowercased())). Escolha onde aplicar o novo valor de \(BRLFormatters.currency(updatedTx.amount)) e as demais alterações:")
        }
    }

    private func saveAction() {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            validationError = "Informe o nome da transação."
            return
        }
        let isCardExpense = (paymentMethodIsCard && type == .expense)
        if isCardExpense {
            guard let chosenCardId = selectedCreditCardId, store.creditCard(for: chosenCardId) != nil else {
                validationError = "Selecione um cartão de crédito válido."
                return
            }
        } else {
            guard !store.activeAccounts.isEmpty else {
                validationError = "Cadastre pelo menos uma conta bancária em Configurações → Contas antes de lançar transações."
                return
            }
        }
        guard let parsedAmount = BRLFormatters.parseAmount(amountText), parsedAmount > 0 else {
            validationError = "Informe um valor válido maior que zero."
            return
        }

        let now = store.effectiveCurrentDate
        let effectiveCardId: UUID? = isCardExpense ? selectedCreditCardId : nil
        let effectivePaid = isCardExpense ? false : isPaid
        let effectiveAccountId = effectiveCardId ?? accountId
        let parsedReimbAmt: Double? = {
            guard isReimbursable && type == .expense else { return nil }
            let trimmedReimb = reimbursableAmountText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedReimb.isEmpty { return parsedAmount }
            return BRLFormatters.parseAmount(trimmedReimb) ?? parsedAmount
        }()
        let cleanDebtor = reimbursableDebtor.trimmingCharacters(in: .whitespacesAndNewlines)

        if var existing = existingTransaction {
            let didChangeDate = !store.calendar.isDate(date, inSameDayAs: existing.date)
            let effectiveDate: Date
            if didChangeDate {
                effectiveDate = date
            } else {
                effectiveDate = (!isCardExpense && isPaid && !existing.isPaid && store.isDateInFuture(date, referenceNow: now)) ? now : date
            }
            existing.name = trimmedName
            existing.details = details.trimmingCharacters(in: .whitespacesAndNewlines)
            existing.amount = parsedAmount
            existing.date = effectiveDate
            existing.type = type
            existing.isPaid = isCardExpense ? existing.isPaid : effectivePaid
            existing.categoryId = categoryId
            existing.accountId = effectiveAccountId
            existing.creditCardId = effectiveCardId
            if isCardExpense, let chosenYM = selectedCreditCardInvoiceKey {
                existing.creditCardInvoiceYearMonthKey = chosenYM
            } else if !isCardExpense {
                existing.creditCardInvoiceYearMonthKey = nil
            }
            existing.ignoreInConsolidated = ignoreInConsolidated
            existing.attachmentPath = attachmentPath
            existing.attachmentName = attachmentName
            existing.currencyCode = currencyCode
            existing.isReimbursable = (isReimbursable && type == .expense) ? true : false
            existing.reimbursableAmount = (isReimbursable && type == .expense) ? parsedReimbAmt : nil
            existing.reimbursableDebtor = (isReimbursable && type == .expense && !cleanDebtor.isEmpty) ? cleanDebtor : nil
            if existing.needsReview == true { existing.needsReview = false }

            if existing.isPartOfSeries {
                pendingSeriesUpdateTransaction = existing
                return
            } else {
                store.updateTransaction(
                    existing,
                    scope: .onlyThis,
                    referenceNow: now,
                    preserveExplicitCreditCardInvoice: isCardExpense && selectedCreditCardInvoiceKey != nil
                )
                dismiss()
            }
        } else {
            let effectiveDate = (!isCardExpense && isPaid && store.isDateInFuture(date, referenceNow: now)) ? now : date
            let cleanDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)

            if isProfileTransferEnabled && !isCardExpense && type == .expense {
                if store.isActiveProfileMain {
                    guard let targetProfileId = selectedTargetProfileId else {
                        validationError = "Selecione o perfil de destino para realizar o repasse."
                        return
                    }
                    _ = store.createProfileTransfer(
                        fromSourceProfileId: store.activeProfile.id,
                        toTargetProfileId: targetProfileId,
                        name: trimmedName,
                        details: cleanDetails,
                        amount: parsedAmount,
                        date: effectiveDate,
                        firstOccurrencePaid: effectivePaid,
                        categoryId: categoryId,
                        sourceAccountId: effectiveAccountId,
                        recurrenceMode: recurrenceMode,
                        recurrenceFrequency: recurrenceFrequency,
                        installmentsOrMonthsCount: installmentsOrMonthsCount,
                        ignoreInConsolidated: ignoreInConsolidated,
                        currencyCode: currencyCode,
                        referenceNow: now
                    )
                    dismiss()
                    return
                } else {
                    guard let globalAccountId = selectedGlobalReturnAccountId else {
                        validationError = "Selecione a conta global de destino para devolver o saldo."
                        return
                    }
                    _ = store.createReturnToGlobalTransfer(
                        fromProfileId: store.activeProfile.id,
                        toGlobalAccountId: globalAccountId,
                        name: trimmedName,
                        details: cleanDetails,
                        amount: parsedAmount,
                        date: effectiveDate,
                        firstOccurrencePaid: effectivePaid,
                        categoryId: categoryId,
                        recurrenceMode: recurrenceMode,
                        recurrenceFrequency: recurrenceFrequency,
                        installmentsOrMonthsCount: installmentsOrMonthsCount,
                        ignoreInConsolidated: ignoreInConsolidated,
                        currencyCode: currencyCode,
                        referenceNow: now
                    )
                    dismiss()
                    return
                }
            }

            let resolvedCardInvoiceKey: Int? = {
                guard isCardExpense, let chosenCardId = effectiveCardId, let card = store.creditCard(for: chosenCardId) else {
                    return nil
                }
                return selectedCreditCardInvoiceKey ?? store.defaultCreditCardInvoiceKey(forPurchaseDate: effectiveDate, card: card)
            }()
            store.createExtendedTransaction(
                name: trimmedName,
                details: cleanDetails,
                amount: parsedAmount,
                date: effectiveDate,
                type: type,
                isPaid: effectivePaid,
                categoryId: categoryId,
                accountId: effectiveAccountId,
                attachmentPath: attachmentPath,
                attachmentName: attachmentName,
                ignoreInConsolidated: ignoreInConsolidated,
                recurrenceMode: recurrenceMode,
                installmentsOrMonthsCount: installmentsOrMonthsCount,
                recurrenceFrequency: recurrenceFrequency,
                creditCardId: effectiveCardId,
                creditCardInvoiceYearMonthKey: resolvedCardInvoiceKey,
                currencyCode: currencyCode,
                isReimbursable: isReimbursable && type == .expense,
                reimbursableAmount: parsedReimbAmt,
                reimbursableDebtor: cleanDebtor.isEmpty ? nil : cleanDebtor
            )
            dismiss()
        }
    }
}

// MARK: - Statement Import Sheet (LLM Local Categorization + Deduplication)

public struct StatementImportSheet: View {
    @ObservedObject public var store: FinancialDataStore
    @ObservedObject public var llmService: LocalLLMService
    @Environment(\.dismiss) private var dismiss

    @State private var filterMode: StatementImportFilterMode
    @State private var selectedAccountId: UUID = UUID()
    @State private var selectedFileURL: URL? = nil
    @State private var selectedFileName: String = "Nenhum arquivo selecionado"
    @State private var rawTextInput: String = ""
    @AppStorage("import_show_text_input_box") private var showTextInputBox: Bool = false
    @State private var parsedItems: [ParsedStatementTransaction] = []
    @State private var editingParsedItem: ParsedStatementTransaction? = nil
    @State private var parsedItemPendingRemoval: ParsedStatementTransaction? = nil
    @State private var hasAttemptedLoad: Bool = false
    @State private var importSummaryMessage: String? = nil

    public var onCompleteImport: (() -> Void)? = nil

    public init(
        store: FinancialDataStore,
        llmService: LocalLLMService,
        initialFilterMode: StatementImportFilterMode = .hybrid,
        onCompleteImport: (() -> Void)? = nil
    ) {
        self.store = store
        self.llmService = llmService
        _filterMode = State(initialValue: initialFilterMode)
        self.onCompleteImport = onCompleteImport
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: "cpu.fill")
                            .foregroundStyle(Color(hex: "#6366F1"))
                        Text("Importar Relatório / Extrato Bancário com LLM Local")
                            .font(.title2.bold())
                    }
                    Text("Aceita apenas transações (Despesas e Receitas), ignorando seções de Dívidas. Analisa PDF/CSV/TXT via LLM local com suporte a parcelas, recorrências fixas, dias e categorias.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if let activeModel = store.llmConfig.selectedModel {
                    Label(activeModel.displayName, systemImage: "checkmark.seal.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(Color.green.opacity(0.15)))
                        .foregroundStyle(.green)
                }
            }

            // Controls bar
            HStack(spacing: 12) {
                Picker("Modo de Importação", selection: $filterMode) {
                    ForEach(StatementImportFilterMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .frame(width: 290)
                .onChange(of: filterMode) { _, _ in
                    if !parsedItems.isEmpty {
                        Task {
                            await reloadSampleIfNeeded()
                        }
                    }
                }

                Picker("Conta / Cartão Destino", selection: $selectedAccountId) {
                    ForEach(store.activeAccounts) { acc in
                        Text(acc.name).tag(acc.id)
                    }
                    if !store.activeCreditCards.isEmpty {
                        Divider()
                        ForEach(store.activeCreditCards) { card in
                            Text("💳 \(card.name)").tag(card.id)
                        }
                    }
                }
                .frame(width: 230)

                Spacer()

                Button {
                    showTextInputBox.toggle()
                } label: {
                    Label(
                        showTextInputBox ? "Ocultar Caixa de Texto" : "Digitar / Colar Texto",
                        systemImage: "text.alignleft"
                    )
                }
                .buttonStyle(.bordered)

                Button {
                    if let url = MacFilePicker.pickStatementFile() {
                        selectedFileURL = url
                        selectedFileName = url.lastPathComponent
                        importSummaryMessage = nil
                        Task {
                            parsedItems = await llmService.analyzeStatementFile(
                                fileURL: url,
                                filterMode: filterMode,
                                store: store
                            )
                            hasAttemptedLoad = true
                            if !parsedItems.isEmpty {
                                showTextInputBox = false
                            }
                        }
                    }
                } label: {
                    Label("Selecionar Documento PDF no Mac", systemImage: "folder.fill")
                }
                .buttonStyle(.borderedProminent)
            }

            if showTextInputBox {
                VStack(alignment: .leading, spacing: 8) {
                    BorderedMultilineTextEditor(
                        label: "Ou cole / digite o relatório de transações diretamente na caixa de texto abaixo:",
                        placeholder: """
                        Despesas
                        Faculdade FIAP - dia 05 - 996 - 7 parcelas - a partir de dezembro (Educação)
                        Cabeleleiro - dia 15 - 190 - fixo a partir de dezembro (Cuidado pessoal)

                        Receitas
                        Salario Vivo - dia 2 - 14.400,00 - fixo a partir de dezembro (salario)
                        """,
                        text: $rawTextInput,
                        minHeight: parsedItems.isEmpty ? 135 : 95
                    )

                    HStack {
                        Text("Dica: Você pode colar extratos bancários (dd/MM/aaaa ...) ou listas de despesas e receitas.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !rawTextInput.isEmpty {
                            Button("Limpar Texto") {
                                rawTextInput = ""
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        Button {
                            selectedFileURL = nil
                            selectedFileName = "Texto digitado / colado"
                            importSummaryMessage = nil
                            Task {
                                parsedItems = await llmService.analyzeStatementRawText(
                                    rawText: rawTextInput,
                                    filterMode: filterMode,
                                    store: store
                                )
                                hasAttemptedLoad = true
                            }
                        } label: {
                            Label("Analisar Texto com Apple Intelligence", systemImage: "sparkles")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: "#6366F1"))
                        .controlSize(.small)
                        .disabled(rawTextInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
            }

            if llmService.isAnalyzingStatement {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("A Apple Intelligence está analisando o extrato, gerando nomes claros e identificando a categoria ideal de cada gasto...")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.indigo.opacity(0.1)))
            }

            // Preview Table
            if parsedItems.isEmpty && !llmService.isAnalyzingStatement {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: hasAttemptedLoad ? "exclamationmark.triangle.fill" : "doc.viewfinder")
                        .font(.system(size: 44))
                        .foregroundStyle(hasAttemptedLoad ? Color.orange : Color.secondary)
                    Text(
                        hasAttemptedLoad
                            ? "Nenhuma transação encontrada no arquivo \"\(selectedFileName)\""
                            : "Clique em \"Selecionar Documento PDF no Mac\" para importar seu extrato ou relatório"
                    )
                    .font(.headline)
                    Text(
                        hasAttemptedLoad
                            ? "A importação em Transações e Dashboard aceita apenas transações (Despesas e Receitas). Para importar dívidas, utilize a aba Dívidas."
                            : "Suporta importação de Apenas Despesas, Apenas Receitas ou Híbrido (Receitas + Despesas)."
                    )
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
            } else {
                let duplicateCount = parsedItems.filter { store.transactionAlreadyExists($0, inAccountId: selectedAccountId) }.count
                let newCount = parsedItems.count - duplicateCount

                HStack {
                    Text("Arquivo: \(selectedFileName) • \(parsedItems.count) itens identificados pela LLM")
                        .font(.subheadline.bold())
                    Spacer()
                    Text("\(newCount) novas para adicionar")
                        .font(.caption.bold())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.green.opacity(0.15)))
                        .foregroundStyle(.green)

                    if duplicateCount > 0 {
                        Text("\(duplicateCount) já existentes (serão ignoradas)")
                            .font(.caption.bold())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.orange.opacity(0.15)))
                            .foregroundStyle(.orange)
                    }
                }

                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach($parsedItems) { $item in
                            let alreadyExists = store.transactionAlreadyExists(item, inAccountId: selectedAccountId)
                            HStack(spacing: 12) {
                                Text(BRLFormatters.shortDate(item.date))
                                    .font(.caption.monospacedDigit())
                                    .frame(width: 75, alignment: .leading)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(item.cleanTitle)
                                            .font(.subheadline.weight(.semibold))
                                        Text(item.paymentMethod)
                                            .font(.caption2)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(Capsule().fill(Color.primary.opacity(0.07)))
                                    }
                                    Text(item.extractedDetails)
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Picker("", selection: Binding(
                                    get: { item.suggestedCategoryId ?? store.fallbackCategoryId(for: item.type) },
                                    set: { newCatId in
                                        item.suggestedCategoryId = newCatId
                                        // A escolha manual do usuário tem prioridade sobre a categoria explícita extraída do texto
                                        item.explicitCategoryName = nil
                                        if let cat = store.category(for: newCatId) {
                                            item.suggestedCategoryName = cat.name
                                        }
                                    }
                                )) {
                                    ForEach(store.categories(for: item.type)) { cat in
                                        Text(cat.name).tag(cat.id)
                                    }
                                }
                                .frame(width: 195)

                                Text((item.type == .expense ? "- " : "+ ") + BRLFormatters.currency(item.amount))
                                    .font(.subheadline.bold())
                                    .foregroundStyle(item.type == .expense ? Color(hex: "#EF4444") : Color(hex: "#10B981"))
                                    .frame(width: 105, alignment: .trailing)

                                Text(alreadyExists ? "Já Existe" : "Nova")
                                    .font(.caption2.bold())
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(alreadyExists ? Color.orange.opacity(0.16) : Color.green.opacity(0.16)))
                                    .foregroundStyle(alreadyExists ? .orange : .green)
                                    .frame(width: 72)

                                Button {
                                    let newRule = ReconciliationRule(
                                        name: "Regra: \(item.cleanTitle)",
                                        priority: (store.reconciliationRules.map(\.priority).max() ?? 0) + 10,
                                        matchField: .rawStatementLine,
                                        matchOperator: .contains,
                                        matchPattern: item.rawDescription.trimmingCharacters(in: .whitespacesAndNewlines),
                                        targetCategoryId: item.suggestedCategoryId,
                                        cleanName: item.cleanTitle,
                                        markRecurring: item.recurrenceMode == .recurring ? true : nil,
                                        markReimbursable: item.markReimbursable ? true : nil,
                                        reimbursableDebtor: item.reimbursableDebtor,
                                        markIgnoreInConsolidated: item.ignoreInConsolidated ? true : nil
                                    )
                                    store.addReconciliationRule(newRule)
                                    parsedItems = StatementImportService.applyReconciliationRulesBatch(
                                        store.reconciliationRules,
                                        to: parsedItems,
                                        categories: store.categories
                                    )
                                } label: {
                                    Image(systemName: "wand.and.stars")
                                        .foregroundStyle(Color(hex: "#6366F1"))
                                        .frame(width: 24, height: 24)
                                }
                                .buttonStyle(.borderless)
                                .help("Criar regra determinística a partir deste item")

                                Button {
                                    editingParsedItem = item
                                } label: {
                                    Image(systemName: "pencil")
                                        .frame(width: 24, height: 24)
                                }
                                .buttonStyle(.borderless)
                                .help("Editar este item antes de importar")

                                Button {
                                    parsedItemPendingRemoval = item
                                } label: {
                                    Image(systemName: "xmark.circle")
                                        .foregroundStyle(.red)
                                        .frame(width: 24, height: 24)
                                }
                                .buttonStyle(.borderless)
                                .help("Remover este item da importação")
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                        }
                    }
                }
            }

            if let summaryMsg = importSummaryMessage {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                    Text(summaryMsg)
                        .font(.subheadline.weight(.medium))
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.12)))
            }

            HStack {
                Button("Fechar") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    guard !store.activeAccounts.isEmpty || !store.activeCreditCards.isEmpty else {
                        importSummaryMessage = "Atenção: Cadastre pelo menos uma conta bancária ou cartão em Configurações → Contas antes de importar transações."
                        return
                    }
                    let summary = store.importParsedTransactions(
                        parsedItems,
                        intoAccountId: selectedAccountId,
                        filterMode: filterMode
                    )
                    importSummaryMessage = "Importação concluída: \(summary.addedCount) novas transações adicionadas (\(summary.addedExpenses) despesas, \(summary.addedIncomes) receitas) e \(summary.skippedDuplicatesCount) duplicadas ignoradas."
                    if let firstDate = parsedItems.first?.date {
                        store.selectedMonth = firstDate
                    }
                    onCompleteImport?()
                } label: {
                    Label("Confirmar e Adicionar Transações Não Duplicadas", systemImage: "checkmark.circle.fill")
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: "#10B981"))
                .disabled(parsedItems.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 900, height: 620)
        .onAppear {
            if !store.isActiveProfileMain,
               let wallet = store.internalWalletAccount(for: store.activeProfile.id) {
                selectedAccountId = wallet.id
            } else {
                selectedAccountId = store.activeAccounts.first(where: { $0.bankPresetId == "itau" })?.id
                    ?? store.activeAccounts.first?.id
                    ?? store.activeCreditCards.first?.id
                    ?? UUID()
            }
        }
        .sheet(item: $editingParsedItem) { itemToEdit in
            ParsedTransactionItemEditorSheet(
                store: store,
                item: itemToEdit,
                onSave: { updated in
                    if let idx = parsedItems.firstIndex(where: { $0.id == updated.id }) {
                        parsedItems[idx] = updated
                    }
                }
            )
        }
        .alert(
            "Remover Item da Importação",
            isPresented: Binding(
                get: { parsedItemPendingRemoval != nil },
                set: { if !$0 { parsedItemPendingRemoval = nil } }
            ),
            presenting: parsedItemPendingRemoval
        ) { item in
            Button("Remover Item", role: .destructive) {
                parsedItems.removeAll { $0.id == item.id }
                parsedItemPendingRemoval = nil
            }
            Button("Cancelar", role: .cancel) {
                parsedItemPendingRemoval = nil
            }
        } message: { item in
            Text("Deseja remover \"\(item.cleanTitle)\" (\(BRLFormatters.currency(item.amount))) da lista de importação? O item não será adicionado.")
        }
    }

    private func reloadSampleIfNeeded() async {
        if let url = selectedFileURL {
            parsedItems = await llmService.analyzeStatementFile(
                fileURL: url,
                filterMode: filterMode,
                store: store
            )
        } else if !rawTextInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parsedItems = await llmService.analyzeStatementRawText(
                rawText: rawTextInput,
                filterMode: filterMode,
                store: store
            )
        }
    }
}

// MARK: - Modal de Confirmação do Valor Real Final ao Pagar Parcela de Financiamento com Correção Projetada

public struct ConfirmInstallmentPaymentModalSheet: View {
    @ObservedObject public var store: FinancialDataStore
    @Environment(\.dismiss) private var dismiss

    public let transaction: FinancialTransaction

    @State private var realPaidAmountText: String = ""
    @State private var paymentDate: Date = Date()
    @State private var errorMsg: String? = nil

    public init(store: FinancialDataStore, transaction: FinancialTransaction) {
        self.store = store
        self.transaction = transaction
    }

    public var body: some View {
        let breakdown = store.installmentCorrectionBreakdown(for: transaction)
        let baseRegistered = breakdown?.baseRegisteredAmount ?? transaction.baseInstallmentRegisteredAmount ?? transaction.amount
        let projectedCorrection = breakdown?.projectedCorrectionAmount ?? transaction.projectedInstallmentCorrectionAmount ?? 0.0
        let projectedTotal = ((baseRegistered + projectedCorrection) * 100.0).rounded() / 100.0
        let avgMonthlyGrowth = breakdown?.averageMonthlyGrowth ?? 0.0
        let step = breakdown?.futureMonthStep ?? 1

        let typedRealAmount = BRLFormatters.parseAmount(realPaidAmountText) ?? projectedTotal
        let effectiveRealInterestCorrection = ((typedRealAmount - baseRegistered) * 100.0).rounded() / 100.0
        let diffFromProjection = ((typedRealAmount - projectedTotal) * 100.0).rounded() / 100.0

        VStack(alignment: .leading, spacing: 18) {
            // Header
            HStack(spacing: 12) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.title)
                    .foregroundStyle(Color(hex: "#10B981"))
                VStack(alignment: .leading, spacing: 3) {
                    Text("Confirmar Valor Real Final da Parcela")
                        .font(.title3.bold())
                    Text(transaction.name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Form {
                Section("Previsibilidade da Parcela (Valor Cadastrado vs. Especulação Projetada)") {
                    HStack {
                        Text("Valor Cadastrado da Parcela (Base):")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(BRLFormatters.currency(baseRegistered))
                            .fontWeight(.semibold)
                            .monospacedDigit()
                    }
                    HStack {
                        Text("Aumento Projetado (Média Doc +\(BRLFormatters.currency(avgMonthlyGrowth))/mês × \(step)m):")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("+ " + BRLFormatters.currency(projectedCorrection))
                            .fontWeight(.semibold)
                            .foregroundStyle(Color(hex: "#8B5CF6"))
                            .monospacedDigit()
                    }
                    HStack {
                        Text("Valor Projetado no Fechamento do Mês:")
                            .fontWeight(.semibold)
                        Spacer()
                        Text(BRLFormatters.currency(projectedTotal))
                            .fontWeight(.bold)
                            .foregroundStyle(Color(hex: "#8B5CF6"))
                            .monospacedDigit()
                    }
                }

                Section("Valor Efetivado na Ocasião do Pagamento") {
                    BRLCurrencyTextField(
                        label: "Valor Real Final Pago (R$)",
                        text: $realPaidAmountText
                    )

                    HStack(spacing: 8) {
                        Text("Preencher rápido:")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button("Usar Projetado (\(BRLFormatters.currency(projectedTotal)))") {
                            realPaidAmountText = BRLFormatters.currency(projectedTotal)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                        Button("Usar Valor Base (\(BRLFormatters.currency(baseRegistered)))") {
                            realPaidAmountText = BRLFormatters.currency(baseRegistered)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }

                    DatePicker("Data Efetiva do Pagamento", selection: $paymentDate, displayedComponents: [.date])

                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("Juros / Correção Efetivada na Ocasião:")
                                .fontWeight(.semibold)
                            Spacer()
                            let sign = effectiveRealInterestCorrection >= 0 ? "+ " : ""
                            Text(sign + BRLFormatters.currency(effectiveRealInterestCorrection))
                                .fontWeight(.bold)
                                .foregroundStyle(effectiveRealInterestCorrection > 0 ? Color(hex: "#D97706") : Color(hex: "#10B981"))
                                .monospacedDigit()
                        }

                        HStack {
                            Text("Diferença frente à Projeção do Mês:")
                                .foregroundStyle(.secondary)
                            Spacer()
                            if abs(diffFromProjection) < 0.005 {
                                Text("R$ 0,00 (Igual à projeção)")
                                    .fontWeight(.medium)
                                    .foregroundStyle(Color(hex: "#10B981"))
                            } else {
                                let diffSign = diffFromProjection > 0 ? "+ " : ""
                                Text("\(diffSign)\(BRLFormatters.currency(diffFromProjection))")
                                    .fontWeight(.semibold)
                                    .foregroundStyle(diffFromProjection > 0 ? Color(hex: "#EF4444") : Color(hex: "#10B981"))
                                    .monospacedDigit()
                            }
                        }

                        Divider()

                        HStack(spacing: 6) {
                            Image(systemName: "shield.lefthalf.filled.badge.checkmark")
                                .foregroundStyle(Color(hex: "#10B981"))
                            Text("O juros/correção efetivado atualiza apenas o valor real pago no fechamento deste mês, sem impactar o valor de quitação do financiamento.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption)
                    .padding(8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
                }
            }
            .formStyle(.grouped)

            if let errorMsg {
                Text(errorMsg)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Button("Cancelar") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    guard let finalPaid = BRLFormatters.parseAmount(realPaidAmountText), finalPaid > 0 else {
                        errorMsg = "Informe um valor real final válido maior que zero."
                        return
                    }
                    store.confirmContractInstallmentPayment(
                        transactionId: transaction.id,
                        realPaidAmount: finalPaid,
                        paymentDate: paymentDate
                    )
                    dismiss()
                } label: {
                    Label("Confirmar Valor Real e Pagar Parcela", systemImage: "checkmark.circle.fill")
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color(hex: "#10B981"))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 560, height: 540)
        .onAppear {
            realPaidAmountText = BRLFormatters.currency(projectedTotal)
            if store.isDateInFuture(transaction.date, referenceNow: store.effectiveCurrentDate) {
                paymentDate = store.effectiveCurrentDate
            } else {
                paymentDate = transaction.date
            }
        }
    }
}
