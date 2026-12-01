import Foundation
import SwiftUI

// MARK: - Multidimensional Analytics Filter Models

public enum AnalyticsPeriodPreset: String, CaseIterable, Identifiable, Hashable {
    case thisMonth = "Este Mês"
    case threeMonths = "3M"
    case sixMonths = "6M"
    case ytd = "YTD"
    case twelveMonths = "12M"
    case allTime = "Tudo"
    case custom = "Personalizado"

    public var id: String { rawValue }
}

public enum AnalyticsComparisonMode: String, CaseIterable, Identifiable, Hashable {
    case off = "Desligado"
    case previousPeriod = "Período Anterior"
    case samePeriodLastYear = "Mesmo Período Ano Anterior"

    public var id: String { rawValue }
}

public enum AnalyticsAccountingRegime: String, CaseIterable, Identifiable, Hashable {
    case accrual = "Competência"
    case cash = "Caixa"

    public var id: String { rawValue }
}

public enum AnalyticsLensTab: String, CaseIterable, Identifiable, Hashable {
    case cashFlow = "Fluxo & Eficiência"
    case categories = "Categorias & Consumo"
    case creditCards = "Cartões & Futuro"
    case debts = "Dívidas & Juros"
    case netWorth = "Patrimônio & Renda"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .cashFlow: return "arrow.left.arrow.right.circle.fill"
        case .categories: return "square.grid.2x2.fill"
        case .creditCards: return "creditcard.fill"
        case .debts: return "flame.fill"
        case .netWorth: return "chart.bar.xaxis.ascending"
        }
    }
}

public struct AnalyticsFilterState: Equatable {
    public var periodPreset: AnalyticsPeriodPreset = .sixMonths
    public var customStartDate: Date = Calendar.current.date(byAdding: .month, value: -5, to: Date()) ?? Date()
    public var customEndDate: Date = Date()
    public var comparisonMode: AnalyticsComparisonMode = .previousPeriod
    public var accountingRegime: AnalyticsAccountingRegime = .accrual
    public var selectedCategoryIds: Set<UUID> = []
    public var selectedAccountIds: Set<UUID> = []
    public var selectedCreditCardIds: Set<UUID> = []
    public var ignoreExtraordinaryAmortizations: Bool = true
    public var ignoreReimbursables: Bool = false
    public var paidOnly: Bool = false
    public var savingsGoalPercent: Double = 20.0
    public var heatmapVariableOnly: Bool = false

    public init() {}

    public var hasCustomNarrowingFilters: Bool {
        !selectedCategoryIds.isEmpty || !selectedAccountIds.isEmpty || !selectedCreditCardIds.isEmpty || paidOnly || ignoreReimbursables
    }
}

// MARK: - Output DTOs

public struct AnalyticsKPIItem: Identifiable {
    public let id: String
    public let title: String
    public let value: String
    public let subtitle: String
    public let deltaPercent: Double?
    public let deltaIsPositiveGood: Bool
    public let tintHex: String
    public let icon: String
}

public struct AnalyticsSynthesisChip: Identifiable {
    public let id: String
    public let text: String
    public let icon: String
    public let tintHex: String
}

public struct AnalyticsDrillDownPayload: Identifiable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let transactions: [FinancialTransaction]
    public let totalAmountBRL: Double
    public let averageTicketBRL: Double

    public init(
        id: String,
        title: String,
        subtitle: String,
        transactions: [FinancialTransaction],
        totalAmountBRL: Double,
        averageTicketBRL: Double? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.transactions = transactions.sorted { $0.date > $1.date }
        self.totalAmountBRL = totalAmountBRL
        self.averageTicketBRL = averageTicketBRL ?? (transactions.isEmpty ? 0.0 : totalAmountBRL / Double(transactions.count))
    }
}

public struct WaterfallStep: Identifiable {
    public let id: String
    public let label: String
    public let amount: Double
    public let startY: Double
    public let endY: Double
    public let colorHex: String
    public let isSummary: Bool
    public let transactions: [FinancialTransaction]
}

public struct SavingsRatePoint: Identifiable {
    public let id: String
    public let label: String
    public let monthDate: Date
    public let income: Double
    public let expense: Double
    public let savingsAmount: Double
    public let savingsRatePercent: Double
    public let comparisonRatePercent: Double?
    public let transactions: [FinancialTransaction]
}

public struct DailyPacePoint: Identifiable {
    public let id: String
    public let dayIndex: Int
    public let date: Date
    public let label: String
    public let cumulativeNet: Double
    public let trailing3MonthAvgPace: Double?
    public let transactions: [FinancialTransaction]
}

public struct CategoryTrendPoint: Identifiable {
    public let id: String
    public let monthLabel: String
    public let monthDate: Date
    public let categoryId: UUID
    public let categoryName: String
    public let colorHex: String
    public let amount: Double
    public let transactions: [FinancialTransaction]
}

public struct BudgetVsActualItem: Identifiable {
    public let id: UUID
    public let categoryName: String
    public let colorHex: String
    public let budgeted: Double
    public let actual: Double
    public let variance: Double
    public let isOverrun: Bool
    public let transactions: [FinancialTransaction]
}

public struct CalendarHeatmapDay: Identifiable {
    public let id: String
    public let date: Date
    public let label: String
    public let amount: Double
    public let count: Int
    public let intensityLevel: Int // 0..4
    public let transactions: [FinancialTransaction]
}

public struct MerchantParetoItem: Identifiable {
    public let id: String
    public let name: String
    public let totalAmount: Double
    public let count: Int
    public let averageTicket: Double
    public let sharePercent: Double
    public let transactions: [FinancialTransaction]
}

public struct CardCascadePoint: Identifiable {
    public let id: String
    public let monthLabel: String
    public let monthKey: Int
    public let cardId: UUID
    public let cardName: String
    public let colorHex: String
    public let amount: Double
    public let transactions: [FinancialTransaction]
}

public struct CardInvoiceHistoryPoint: Identifiable {
    public let id: String
    public let monthLabel: String
    public let monthKey: Int
    public let cardId: UUID
    public let cardName: String
    public let colorHex: String
    public let invoiceTotal: Double
    public let limitUtilizationPercent: Double
    public let transactions: [FinancialTransaction]
}

public struct CardSpotVsInstallmentPoint: Identifiable {
    public let id: String
    public let monthLabel: String
    public let monthKey: Int
    public let spotAmount: Double
    public let installmentAmount: Double
    public let transactions: [FinancialTransaction]
}

public struct DebtInterestVsPrincipalPoint: Identifiable {
    public let id: String
    public let monthLabel: String
    public let monthDate: Date
    public let interestPaid: Double
    public let principalAmortized: Double
    public let transactions: [FinancialTransaction]
}

public struct DeleverageCurvePoint: Identifiable {
    public let id: String
    public let monthIndex: Int
    public let label: String
    public let contractualBalance: Double
    public let plannedBalance: Double
}

public struct DTIEvolutionPoint: Identifiable {
    public let id: String
    public let monthLabel: String
    public let monthDate: Date
    public let dtiPercent: Double
    public let debtService: Double
    public let income: Double
}

public struct NetWorthTimelinePoint: Identifiable {
    public let id: String
    public let label: String
    public let assetsBRL: Double
    public let liabilitiesNegativeBRL: Double
    public let netWorthBRL: Double
}

public struct IncomeCompositionPoint: Identifiable {
    public let id: String
    public let monthLabel: String
    public let fixedIncome: Double
    public let seasonalOrExtraIncome: Double
    public let passiveIncome: Double
    public let transactions: [FinancialTransaction]
}

// MARK: - Read-Only Multidimensional Analytics Engine

@MainActor
public enum MultidimensionalAnalyticsEngine {

    public static func resolveDateRange(
        for filter: AnalyticsFilterState,
        referenceDate: Date,
        store: FinancialDataStore
    ) -> (start: Date, end: Date, months: [Date]) {
        let cal = store.calendar
        let anchorMonth = store.startOfMonth(for: referenceDate)

        let rawStart: Date
        let rawEnd: Date

        switch filter.periodPreset {
        case .thisMonth:
            rawStart = anchorMonth
            rawEnd = store.endOfMonth(for: anchorMonth)
        case .threeMonths:
            rawStart = cal.date(byAdding: .month, value: -2, to: anchorMonth) ?? anchorMonth
            rawEnd = store.endOfMonth(for: anchorMonth)
        case .sixMonths:
            rawStart = cal.date(byAdding: .month, value: -5, to: anchorMonth) ?? anchorMonth
            rawEnd = store.endOfMonth(for: anchorMonth)
        case .ytd:
            let year = cal.component(.year, from: anchorMonth)
            rawStart = cal.date(from: DateComponents(year: year, month: 1, day: 1)) ?? anchorMonth
            rawEnd = store.endOfMonth(for: anchorMonth)
        case .twelveMonths:
            rawStart = cal.date(byAdding: .month, value: -11, to: anchorMonth) ?? anchorMonth
            rawEnd = store.endOfMonth(for: anchorMonth)
        case .allTime:
            let minTxDate = store.activeTransactions.map(\.date).min() ?? anchorMonth
            rawStart = store.startOfMonth(for: minTxDate)
            let maxTxDate = store.activeTransactions.map(\.date).max() ?? anchorMonth
            rawEnd = store.endOfMonth(for: max(maxTxDate, anchorMonth))
        case .custom:
            let s = min(filter.customStartDate, filter.customEndDate)
            let e = max(filter.customStartDate, filter.customEndDate)
            rawStart = cal.startOfDay(for: s)
            rawEnd = cal.date(bySettingHour: 23, minute: 59, second: 59, of: e) ?? e
        }

        let months = enumerateMonths(from: rawStart, to: rawEnd, calendar: cal, store: store)
        return (rawStart, rawEnd, months)
    }

    public static func resolveComparisonRange(
        for currentRange: (start: Date, end: Date),
        mode: AnalyticsComparisonMode,
        calendar: Calendar
    ) -> (start: Date, end: Date)? {
        switch mode {
        case .off:
            return nil
        case .previousPeriod:
            let daySpan = max(1, (calendar.dateComponents([.day], from: calendar.startOfDay(for: currentRange.start), to: calendar.startOfDay(for: currentRange.end)).day ?? 0) + 1)
            guard let prevEnd = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: currentRange.start)),
                  let prevStart = calendar.date(byAdding: .day, value: -(daySpan - 1), to: prevEnd) else {
                return nil
            }
            let prevEndEOD = calendar.date(bySettingHour: 23, minute: 59, second: 59, of: prevEnd) ?? prevEnd
            return (prevStart, prevEndEOD)
        case .samePeriodLastYear:
            guard let prevStart = calendar.date(byAdding: .year, value: -1, to: currentRange.start),
                  let prevEnd = calendar.date(byAdding: .year, value: -1, to: currentRange.end) else {
                return nil
            }
            return (prevStart, prevEnd)
        }
    }

    private static func enumerateMonths(from start: Date, to end: Date, calendar: Calendar, store: FinancialDataStore) -> [Date] {
        var result: [Date] = []
        var cursor = store.startOfMonth(for: start)
        let endMonth = store.startOfMonth(for: end)
        var guardCount = 0
        while cursor <= endMonth && guardCount < 120 {
            result.append(cursor)
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
            guardCount += 1
        }
        return result
    }

    // MARK: - Core Filtering & Monetary Normalization

    public static func filteredTransactions(
        in range: (start: Date, end: Date),
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [FinancialTransaction] {
        store.activeTransactions.filter { tx in
            guard tx.date >= range.start && tx.date <= range.end else { return false }
            guard store.isTransactionVisibleInCurrentScenario(tx) else { return false }
            guard !tx.ignoreInConsolidated,
                  tx.transactionOrigin != .reimbursementReceipt else {
                return false
            }

            // Regime Contábil
            switch filter.accountingRegime {
            case .accrual:
                if tx.isCreditCardInvoicePayment { return false }
            case .cash:
                if tx.isCreditCardExpense { return false }
            }

            // Limpeza de Ruído
            if filter.ignoreExtraordinaryAmortizations {
                let origin = tx.effectiveOrigin
                if origin == .financingAmortization ||
                    origin == .loanAmortization ||
                    origin == .loanPayoff ||
                    origin == .contractSettlement ||
                    origin == .plannedAmortization {
                    return false
                }
            }

            if filter.ignoreReimbursables && tx.isReimbursable == true {
                return false
            }

            if filter.paidOnly && !tx.isPaid {
                return false
            }

            // Multi-seleção
            if !filter.selectedCategoryIds.isEmpty && !filter.selectedCategoryIds.contains(tx.categoryId) {
                return false
            }

            let hasSourceFilter = !filter.selectedAccountIds.isEmpty || !filter.selectedCreditCardIds.isEmpty
            if hasSourceFilter {
                if tx.isCreditCardExpense {
                    guard let cid = tx.creditCardId, filter.selectedCreditCardIds.contains(cid) else { return false }
                } else {
                    guard filter.selectedAccountIds.contains(tx.accountId) else { return false }
                }
            }

            return normalizedAmountBRL(for: tx, filter: filter, store: store) > 0.001
        }
    }

    public static func normalizedAmountBRL(
        for tx: FinancialTransaction,
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> Double {
        if tx.type == .expense {
            if filter.ignoreReimbursables {
                return store.effectiveTransactionAmountInBRL(for: tx)
            }
            return store.effectiveExpenseAmountForBudgetAndCharts(for: tx)
        } else {
            return store.effectiveTransactionAmountInBRL(for: tx)
        }
    }

    public static func computeDeltaPercent(current: Double, previous: Double?) -> Double? {
        guard let previous, abs(previous) > 0.01 else { return nil }
        return ((current - previous) / abs(previous)) * 100.0
    }

    // MARK: - KPIs & Synthesis Chips

    public static func buildKPIs(
        for tab: AnalyticsLensTab,
        filter: AnalyticsFilterState,
        currentTxs: [FinancialTransaction],
        comparisonTxs: [FinancialTransaction]?,
        range: (start: Date, end: Date, months: [Date]),
        store: FinancialDataStore
    ) -> [AnalyticsKPIItem] {
        let curIncome = sumAmount(currentTxs.filter { $0.type == .income }, filter: filter, store: store)
        let curExpense = sumAmount(currentTxs.filter { $0.type == .expense }, filter: filter, store: store)
        let curNet = curIncome - curExpense

        let prevIncome = comparisonTxs.map { sumAmount($0.filter { $0.type == .income }, filter: filter, store: store) }
        let prevExpense = comparisonTxs.map { sumAmount($0.filter { $0.type == .expense }, filter: filter, store: store) }
        let prevNet = (prevIncome != nil && prevExpense != nil) ? (prevIncome! - prevExpense!) : nil

        switch tab {
        case .cashFlow:
            let curRate = curIncome > 0 ? (curNet / curIncome) * 100.0 : 0.0
            let prevRate = (prevIncome ?? 0) > 0 ? ((prevNet ?? 0) / prevIncome!) * 100.0 : nil
            return [
                AnalyticsKPIItem(
                    id: "cf_net",
                    title: "Saldo Líquido do Recorte",
                    value: BRLFormatters.currency(curNet),
                    subtitle: "Entradas \(BRLFormatters.currency(curIncome)) • Saídas \(BRLFormatters.currency(curExpense))",
                    deltaPercent: computeDeltaPercent(current: curNet, previous: prevNet),
                    deltaIsPositiveGood: true,
                    tintHex: curNet >= 0 ? "#10B981" : "#EF4444",
                    icon: "waveform.path.ecg"
                ),
                AnalyticsKPIItem(
                    id: "cf_rate",
                    title: "Taxa de Poupança",
                    value: String(format: "%.1f%%", curRate),
                    subtitle: "Meta configurada: \(String(format: "%.0f%%", filter.savingsGoalPercent))",
                    deltaPercent: prevRate.map { curRate - $0 },
                    deltaIsPositiveGood: true,
                    tintHex: curRate >= filter.savingsGoalPercent ? "#10B981" : "#F59E0B",
                    icon: "percent"
                ),
                AnalyticsKPIItem(
                    id: "cf_inc",
                    title: "Receitas no Período",
                    value: BRLFormatters.currency(curIncome),
                    subtitle: "\(currentTxs.filter { $0.type == .income }.count) lançamentos de entrada",
                    deltaPercent: computeDeltaPercent(current: curIncome, previous: prevIncome),
                    deltaIsPositiveGood: true,
                    tintHex: "#10B981",
                    icon: "arrow.down.left.circle.fill"
                ),
                AnalyticsKPIItem(
                    id: "cf_exp",
                    title: "Despesas no Período",
                    value: BRLFormatters.currency(curExpense),
                    subtitle: "\(currentTxs.filter { $0.type == .expense }.count) lançamentos de saída",
                    deltaPercent: computeDeltaPercent(current: curExpense, previous: prevExpense),
                    deltaIsPositiveGood: false,
                    tintHex: "#EF4444",
                    icon: "arrow.up.right.circle.fill"
                )
            ]

        case .categories:
            let expTxs = currentTxs.filter { $0.type == .expense }
            let pareto = buildMerchantPareto(transactions: expTxs, filter: filter, store: store)
            let topCat = buildCategoryTotals(transactions: expTxs, filter: filter, store: store).first
            let avgTicket = expTxs.isEmpty ? 0.0 : curExpense / Double(expTxs.count)
            return [
                AnalyticsKPIItem(
                    id: "cat_total",
                    title: "Gasto Total Analisado",
                    value: BRLFormatters.currency(curExpense),
                    subtitle: "\(expTxs.count) transações de despesa",
                    deltaPercent: computeDeltaPercent(current: curExpense, previous: prevExpense),
                    deltaIsPositiveGood: false,
                    tintHex: "#EF4444",
                    icon: "cart.fill"
                ),
                AnalyticsKPIItem(
                    id: "cat_top",
                    title: "Maior Categoria",
                    value: topCat?.name ?? "—",
                    subtitle: topCat.map { "\(BRLFormatters.currency($0.amount)) (\(String(format: "%.1f%%", $0.share)))" } ?? "Sem registros",
                    deltaPercent: nil,
                    deltaIsPositiveGood: false,
                    tintHex: "#6366F1",
                    icon: "tag.fill"
                ),
                AnalyticsKPIItem(
                    id: "cat_ticket",
                    title: "Ticket Médio",
                    value: BRLFormatters.currency(avgTicket),
                    subtitle: "Média por lançamento de saída",
                    deltaPercent: nil,
                    deltaIsPositiveGood: false,
                    tintHex: "#38BDF8",
                    icon: "receipt"
                ),
                AnalyticsKPIItem(
                    id: "cat_dest",
                    title: "Principal Destino",
                    value: pareto.first?.name ?? "—",
                    subtitle: pareto.first.map { "\(BRLFormatters.currency($0.totalAmount)) (\($0.count)x)" } ?? "Sem registros",
                    deltaPercent: nil,
                    deltaIsPositiveGood: false,
                    tintHex: "#F59E0B",
                    icon: "building.2.fill"
                )
            ]

        case .creditCards:
            let cards = selectedCreditCards(filter: filter, store: store)
            let totalLimit = cards.reduce(0.0) { $0 + $1.totalLimit }
            let totalUsed = cards.reduce(0.0) { $0 + store.usedLimit(for: $1.id) }
            let usagePct = totalLimit > 0 ? (totalUsed / totalLimit) * 100.0 : 0.0
            let cascade = buildInstallmentCascade(filter: filter, referenceDate: range.end, store: store)
            let future12Total = cascade.points.reduce(0.0) { $0 + $1.amount }
            return [
                AnalyticsKPIItem(
                    id: "cc_used",
                    title: "Limite Comprometido",
                    value: BRLFormatters.currency(totalUsed),
                    subtitle: "De \(BRLFormatters.currency(totalLimit)) total disponível",
                    deltaPercent: nil,
                    deltaIsPositiveGood: false,
                    tintHex: usagePct > 70 ? "#EF4444" : "#6366F1",
                    icon: "creditcard.fill"
                ),
                AnalyticsKPIItem(
                    id: "cc_pct",
                    title: "Uso de Limite",
                    value: String(format: "%.1f%%", usagePct),
                    subtitle: "\(cards.count) cartão(ões) considerado(s)",
                    deltaPercent: nil,
                    deltaIsPositiveGood: false,
                    tintHex: usagePct > 70 ? "#EF4444" : (usagePct > 40 ? "#F59E0B" : "#10B981"),
                    icon: "gauge.with.dots.needle.50percent"
                ),
                AnalyticsKPIItem(
                    id: "cc_future",
                    title: "Comprometimento 12M",
                    value: BRLFormatters.currency(future12Total),
                    subtitle: "Soma de parcelas futuras contratadas",
                    deltaPercent: nil,
                    deltaIsPositiveGood: false,
                    tintHex: "#38BDF8",
                    icon: "calendar.badge.clock"
                ),
                AnalyticsKPIItem(
                    id: "cc_relief",
                    title: "Maior Alívio Projetado",
                    value: cascade.biggestReliefMonthLabel ?? "—",
                    subtitle: cascade.biggestReliefAmount > 0 ? "Queda de \(BRLFormatters.currency(cascade.biggestReliefAmount))/mês" : "Sem queda relevante",
                    deltaPercent: nil,
                    deltaIsPositiveGood: true,
                    tintHex: "#10B981",
                    icon: "arrow.down.right.circle.fill"
                )
            ]

        case .debts:
            let debtSummary = store.buildComprehensiveDebtSummary(referenceDate: range.end, isAnnual: false)
            let interestSeries = buildDebtInterestVsPrincipal(months: range.months, transactions: currentTxs, filter: filter, store: store)
            let totalInterest = interestSeries.reduce(0.0) { $0 + $1.interestPaid }
            let totalPrincipal = interestSeries.reduce(0.0) { $0 + $1.principalAmortized }
            let dtiPoints = buildDTIEvolution(months: range.months, store: store)
            let avgDTI = dtiPoints.isEmpty ? 0.0 : dtiPoints.reduce(0.0) { $0 + $1.dtiPercent } / Double(dtiPoints.count)

            return [
                AnalyticsKPIItem(
                    id: "debt_bal",
                    title: "Passivo Real Atual",
                    value: BRLFormatters.currency(debtSummary.totalRealLiabilities),
                    subtitle: "Saldo devedor de contratos e dívidas",
                    deltaPercent: nil,
                    deltaIsPositiveGood: false,
                    tintHex: "#EF4444",
                    icon: "exclamationmark.shield.fill"
                ),
                AnalyticsKPIItem(
                    id: "debt_int",
                    title: "Juros no Período",
                    value: BRLFormatters.currency(totalInterest),
                    subtitle: "Principal amortizado: \(BRLFormatters.currency(totalPrincipal))",
                    deltaPercent: nil,
                    deltaIsPositiveGood: false,
                    tintHex: "#F59E0B",
                    icon: "flame.fill"
                ),
                AnalyticsKPIItem(
                    id: "debt_dti",
                    title: "DTI Médio",
                    value: String(format: "%.1f%%", avgDTI),
                    subtitle: avgDTI <= 30 ? "Faixa saudável (<30%)" : (avgDTI <= 40 ? "Atenção (30-40%)" : "Crítico (>40%)"),
                    deltaPercent: nil,
                    deltaIsPositiveGood: false,
                    tintHex: avgDTI <= 30 ? "#10B981" : (avgDTI <= 40 ? "#F59E0B" : "#EF4444"),
                    icon: "chart.line.uptrend.xyaxis"
                ),
                AnalyticsKPIItem(
                    id: "debt_contracts",
                    title: "Contratos Ativos",
                    value: "\(store.activeContracts.filter { !$0.isSettled }.count)",
                    subtitle: "\(store.activeDebts.count) acordo(s)/dívida(s) em aberto",
                    deltaPercent: nil,
                    deltaIsPositiveGood: false,
                    tintHex: "#6366F1",
                    icon: "doc.text.fill"
                )
            ]

        case .netWorth:
            guard store.isActiveProfileMain else {
                let walletBalance = store.totalCheckingBalanceNow
                let avgMonthlyInc = range.months.isEmpty ? 0.0 : currentTxs.filter { $0.type == .income }.reduce(0.0) { $0 + normalizedAmountBRL(for: $1, filter: filter, store: store) } / Double(range.months.count)
                return [
                    AnalyticsKPIItem(
                        id: "nw_total",
                        title: "Patrimônio da Carteira",
                        value: BRLFormatters.currency(walletBalance),
                        subtitle: "Saldo isolado em \(store.activeProfile.name)",
                        deltaPercent: nil,
                        deltaIsPositiveGood: true,
                        tintHex: walletBalance >= 0 ? "#10B981" : "#EF4444",
                        icon: "crown.fill"
                    ),
                    AnalyticsKPIItem(
                        id: "nw_assets",
                        title: "Liquidez no Workspace",
                        value: BRLFormatters.currency(walletBalance),
                        subtitle: "Ativos globais ocultos no sub-ledger",
                        deltaPercent: nil,
                        deltaIsPositiveGood: true,
                        tintHex: "#38BDF8",
                        icon: "chart.bar.fill"
                    ),
                    AnalyticsKPIItem(
                        id: "nw_liq",
                        title: "Liquidez Imediata",
                        value: "100.0%",
                        subtitle: "Integralmente em conta interna",
                        deltaPercent: nil,
                        deltaIsPositiveGood: true,
                        tintHex: "#10B981",
                        icon: "drop.fill"
                    ),
                    AnalyticsKPIItem(
                        id: "nw_inc",
                        title: "Entrada Média / Mês",
                        value: BRLFormatters.currency(avgMonthlyInc),
                        subtitle: "Repasses e receitas no período",
                        deltaPercent: nil,
                        deltaIsPositiveGood: true,
                        tintHex: "#6366F1",
                        icon: "banknote.fill"
                    )
                ]
            }
            let overview = store.netWorthOverview()
            return [
                AnalyticsKPIItem(
                    id: "nw_total",
                    title: "Patrimônio Líquido",
                    value: BRLFormatters.currency(overview.netWorthBRL),
                    subtitle: "Ativos − Passivos consolidados",
                    deltaPercent: nil,
                    deltaIsPositiveGood: true,
                    tintHex: overview.netWorthBRL >= 0 ? "#10B981" : "#EF4444",
                    icon: "crown.fill"
                ),
                AnalyticsKPIItem(
                    id: "nw_assets",
                    title: "Ativos Totais",
                    value: BRLFormatters.currency(overview.totalAssetsBRL),
                    subtitle: "Liquidez \(BRLFormatters.currency(overview.liquidAssetsBRL)) • Inv. \(BRLFormatters.currency(overview.investmentsBRL))",
                    deltaPercent: nil,
                    deltaIsPositiveGood: true,
                    tintHex: "#38BDF8",
                    icon: "chart.bar.fill"
                ),
                AnalyticsKPIItem(
                    id: "nw_liq",
                    title: "Liquidez Imediata",
                    value: String(format: "%.1f%%", overview.immediateLiquidityRatioPercent),
                    subtitle: "Parcela dos ativos em liquidez rápida",
                    deltaPercent: nil,
                    deltaIsPositiveGood: true,
                    tintHex: "#10B981",
                    icon: "drop.fill"
                ),
                AnalyticsKPIItem(
                    id: "nw_inc",
                    title: "Renda Mensal Equiv.",
                    value: BRLFormatters.currency(overview.incomeSummary.totalMonthlyExpectedIncomeBRL),
                    subtitle: "Poupança est.: \(String(format: "%.1f%%", overview.incomeSummary.estimatedSavingsRatePercent))",
                    deltaPercent: nil,
                    deltaIsPositiveGood: true,
                    tintHex: "#6366F1",
                    icon: "banknote.fill"
                )
            ]
        }
    }

    public static func buildSynthesisChips(
        filter: AnalyticsFilterState,
        currentTxs: [FinancialTransaction],
        comparisonTxs: [FinancialTransaction]?,
        referenceDate: Date,
        store: FinancialDataStore
    ) -> [AnalyticsSynthesisChip] {
        var chips: [AnalyticsSynthesisChip] = []
        let curExpense = sumAmount(currentTxs.filter { $0.type == .expense }, filter: filter, store: store)

        if let comparisonTxs {
            let prevExpense = sumAmount(comparisonTxs.filter { $0.type == .expense }, filter: filter, store: store)
            if let delta = computeDeltaPercent(current: curExpense, previous: prevExpense) {
                let verb = delta >= 0 ? "subiram" : "caíram"
                chips.append(AnalyticsSynthesisChip(
                    id: "chip_delta",
                    text: String(format: "Despesas %@ %.1f%% vs. comparativo", verb, abs(delta)),
                    icon: delta >= 0 ? "arrow.up.right" : "arrow.down.right",
                    tintHex: delta >= 0 ? "#EF4444" : "#10B981"
                ))
            }
        }

        let catTotals = buildCategoryTotals(transactions: currentTxs.filter { $0.type == .expense }, filter: filter, store: store)
        if !catTotals.isEmpty && curExpense > 0 {
            let top3Sum = catTotals.prefix(3).reduce(0.0) { $0 + $1.amount }
            let top3Share = (top3Sum / curExpense) * 100.0
            let countLabel = min(3, catTotals.count)
            chips.append(AnalyticsSynthesisChip(
                id: "chip_conc",
                text: String(format: "%d categoria(s) concentram %.0f%% dos gastos", countLabel, top3Share),
                icon: "chart.pie.fill",
                tintHex: "#6366F1"
            ))
        }

        let cascade = buildInstallmentCascade(filter: filter, referenceDate: referenceDate, store: store)
        if cascade.biggestReliefAmount > 10.0, let monthLbl = cascade.biggestReliefMonthLabel {
            chips.append(AnalyticsSynthesisChip(
                id: "chip_relief",
                text: "Alívio de \(BRLFormatters.currency(cascade.biggestReliefAmount))/mês em parcelas a partir de \(monthLbl)",
                icon: "sparkles",
                tintHex: "#38BDF8"
            ))
        }

        return Array(chips.prefix(3))
    }

    // MARK: - Tab 1 Builders

    public static func buildIncomeWaterfall(
        transactions: [FinancialTransaction],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [WaterfallStep] {
        let incomeTxs = transactions.filter { $0.type == .income }
        let expenseTxs = transactions.filter { $0.type == .expense }

        let totalIncome = sumAmount(incomeTxs, filter: filter, store: store)
        guard totalIncome > 0 || !expenseTxs.isEmpty else { return [] }

        let debtTxs = expenseTxs.filter { $0.linkedContractId != nil || $0.linkedDebtId != nil }
        let fixedTxs = expenseTxs.filter { $0.linkedContractId == nil && $0.linkedDebtId == nil && ($0.recurrenceMode == .recurring || $0.recurrenceMode == .repeated) }
        let variableTxs = expenseTxs.filter { $0.linkedContractId == nil && $0.linkedDebtId == nil && $0.recurrenceMode == .single }

        let debtAmt = sumAmount(debtTxs, filter: filter, store: store)
        let fixedAmt = sumAmount(fixedTxs, filter: filter, store: store)
        let varAmt = sumAmount(variableTxs, filter: filter, store: store)
        let surplus = totalIncome - debtAmt - fixedAmt - varAmt

        var steps: [WaterfallStep] = []
        steps.append(WaterfallStep(
            id: "wf_inc",
            label: "Receita Total",
            amount: totalIncome,
            startY: 0,
            endY: totalIncome,
            colorHex: "#10B981",
            isSummary: true,
            transactions: incomeTxs
        ))

        var cursor = totalIncome
        if debtAmt > 0.001 {
            steps.append(WaterfallStep(
                id: "wf_debt",
                label: "Serviço Dívida",
                amount: debtAmt,
                startY: cursor - debtAmt,
                endY: cursor,
                colorHex: "#F97316",
                isSummary: false,
                transactions: debtTxs
            ))
            cursor -= debtAmt
        }
        if fixedAmt > 0.001 {
            steps.append(WaterfallStep(
                id: "wf_fixed",
                label: "Fixos/Recorrentes",
                amount: fixedAmt,
                startY: cursor - fixedAmt,
                endY: cursor,
                colorHex: "#6366F1",
                isSummary: false,
                transactions: fixedTxs
            ))
            cursor -= fixedAmt
        }
        if varAmt > 0.001 {
            steps.append(WaterfallStep(
                id: "wf_var",
                label: "Variáveis",
                amount: varAmt,
                startY: cursor - varAmt,
                endY: cursor,
                colorHex: "#EF4444",
                isSummary: false,
                transactions: variableTxs
            ))
            cursor -= varAmt
        }

        steps.append(WaterfallStep(
            id: "wf_surplus",
            label: surplus >= 0 ? "Sobra/Aporte" : "Déficit",
            amount: surplus,
            startY: min(0, surplus),
            endY: max(0, surplus),
            colorHex: surplus >= 0 ? "#38BDF8" : "#EF4444",
            isSummary: true,
            transactions: []
        ))
        return steps
    }

    public static func buildSavingsRateSeries(
        months: [Date],
        currentTxs: [FinancialTransaction],
        comparisonTxs: [FinancialTransaction]?,
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [SavingsRatePoint] {
        let cal = store.calendar
        return months.enumerated().map { idx, monthStart in
            let mEnd = store.endOfMonth(for: monthStart)
            let mTxs = currentTxs.filter { $0.date >= monthStart && $0.date <= mEnd }
            let inc = sumAmount(mTxs.filter { $0.type == .income }, filter: filter, store: store)
            let exp = sumAmount(mTxs.filter { $0.type == .expense }, filter: filter, store: store)
            let sav = inc - exp
            let rate = inc > 0 ? (sav / inc) * 100.0 : 0.0

            var compRate: Double? = nil
            if let comparisonTxs {
                let offsetMonths = months.count
                if let compStart = cal.date(byAdding: .month, value: filter.comparisonMode == .samePeriodLastYear ? -12 : -offsetMonths, to: monthStart) {
                    let compEnd = store.endOfMonth(for: compStart)
                    let cTxs = comparisonTxs.filter { $0.date >= compStart && $0.date <= compEnd }
                    let cInc = sumAmount(cTxs.filter { $0.type == .income }, filter: filter, store: store)
                    let cExp = sumAmount(cTxs.filter { $0.type == .expense }, filter: filter, store: store)
                    if cInc > 0 {
                        compRate = ((cInc - cExp) / cInc) * 100.0
                    }
                }
            }

            let label = BRLFormatters.shortMonthYearFormatter.string(from: monthStart).capitalized
            return SavingsRatePoint(
                id: "sr_\(idx)_\(label)",
                label: label,
                monthDate: monthStart,
                income: inc,
                expense: exp,
                savingsAmount: sav,
                savingsRatePercent: rate,
                comparisonRatePercent: compRate,
                transactions: mTxs
            )
        }
    }

    public static func buildDailyPaceSeries(
        range: (start: Date, end: Date),
        transactions: [FinancialTransaction],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [DailyPacePoint] {
        let cal = store.calendar
        let sorted = transactions.sorted { $0.date < $1.date }
        guard !sorted.isEmpty else { return [] }

        var byDay: [Date: [FinancialTransaction]] = [:]
        for tx in sorted {
            let d = cal.startOfDay(for: tx.date)
            byDay[d, default: []].append(tx)
        }

        // Calcula ritmo médio diário dos últimos 3 meses anteriores ao início do recorte
        let trailEnd = cal.date(byAdding: .day, value: -1, to: cal.startOfDay(for: range.start)) ?? range.start
        let trailStart = cal.date(byAdding: .month, value: -3, to: cal.startOfDay(for: range.start)) ?? range.start
        let trailTxs = filteredTransactions(in: (trailStart, trailEnd), filter: filter, store: store)
        let trailNet = sumAmount(trailTxs.filter { $0.type == .income }, filter: filter, store: store)
            - sumAmount(trailTxs.filter { $0.type == .expense }, filter: filter, store: store)
        let trailDays = max(1, cal.dateComponents([.day], from: trailStart, to: trailEnd).day ?? 90)
        let avgDailyDelta = trailTxs.isEmpty ? nil : (trailNet / Double(trailDays))

        let days = byDay.keys.sorted()
        var running = 0.0
        return days.enumerated().map { idx, day in
            let dayTxs = byDay[day] ?? []
            let dayNet = dayTxs.reduce(0.0) { acc, tx in
                let amt = normalizedAmountBRL(for: tx, filter: filter, store: store)
                return acc + (tx.type == .income ? amt : -amt)
            }
            running += dayNet
            let avgLine = avgDailyDelta.map { $0 * Double(idx + 1) }
            return DailyPacePoint(
                id: "pace_\(idx)",
                dayIndex: idx + 1,
                date: day,
                label: BRLFormatters.shortDate(day),
                cumulativeNet: running,
                trailing3MonthAvgPace: avgLine,
                transactions: dayTxs
            )
        }
    }

    // MARK: - Tab 2 Builders

    public static func buildTop5CategoryTrend(
        months: [Date],
        transactions: [FinancialTransaction],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [CategoryTrendPoint] {
        let expTxs = transactions.filter { $0.type == .expense }
        let top5Ids = buildCategoryTotals(transactions: expTxs, filter: filter, store: store).prefix(5).map(\.id)
        guard !top5Ids.isEmpty else { return [] }

        var points: [CategoryTrendPoint] = []
        for monthStart in months {
            let mEnd = store.endOfMonth(for: monthStart)
            let mLabel = BRLFormatters.shortMonthYearFormatter.string(from: monthStart).capitalized
            for catId in top5Ids {
                let cat = store.category(for: catId)
                let txs = expTxs.filter { $0.categoryId == catId && $0.date >= monthStart && $0.date <= mEnd }
                let sum = sumAmount(txs, filter: filter, store: store)
                points.append(CategoryTrendPoint(
                    id: "\(mLabel)_\(catId.uuidString)",
                    monthLabel: mLabel,
                    monthDate: monthStart,
                    categoryId: catId,
                    categoryName: cat?.name ?? "Outros",
                    colorHex: cat?.colorHex ?? "#94A3B8",
                    amount: sum,
                    transactions: txs
                ))
            }
        }
        return points
    }

    public static func buildBudgetVsActual(
        months: [Date],
        transactions: [FinancialTransaction],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [BudgetVsActualItem] {
        let expTxs = transactions.filter { $0.type == .expense }
        let monthCount = max(1, months.count)
        var budgetByCat: [UUID: Double] = [:]
        for monthStart in months {
            for env in store.provisionEnvelopes(for: monthStart) {
                budgetByCat[env.category.id, default: 0.0] += env.estimatedAmount
            }
        }

        // Inclui também categorias com gastos relevantes mesmo sem teto explícito se já houver tetos, ou foca nas orçadas
        let catIds = Set(budgetByCat.keys)
        return catIds.compactMap { catId in
            let cat = store.category(for: catId)
            let txs = expTxs.filter { $0.categoryId == catId }
            let actual = sumAmount(txs, filter: filter, store: store)
            let budgeted = budgetByCat[catId] ?? 0.0
            guard budgeted > 0 || actual > 0 else { return nil }
            let variance = budgeted - actual
            return BudgetVsActualItem(
                id: catId,
                categoryName: cat?.name ?? "Categoria",
                colorHex: cat?.colorHex ?? "#6366F1",
                budgeted: budgeted,
                actual: actual,
                variance: variance,
                isOverrun: actual > budgeted,
                transactions: txs
            )
        }
        .sorted { abs($0.actual - $0.budgeted) > abs($1.actual - $1.budgeted) }
        .prefix(monthCount > 0 ? 10 : 10)
        .map { $0 }
    }

    public static func buildCalendarHeatmap(
        range: (start: Date, end: Date),
        transactions: [FinancialTransaction],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [CalendarHeatmapDay] {
        let cal = store.calendar
        var expTxs = transactions.filter { $0.type == .expense }
        if filter.heatmapVariableOnly {
            expTxs = expTxs.filter { $0.isCreditCardExpense || $0.recurrenceMode == .single }
        }

        var byDay: [Date: [FinancialTransaction]] = [:]
        for tx in expTxs {
            let d = cal.startOfDay(for: tx.date)
            byDay[d, default: []].append(tx)
        }

        // Gera até os últimos 84 dias (12 semanas) dentro do intervalo para manter grade estilo GitHub legível
        let endDay = cal.startOfDay(for: range.end)
        let maxStart = cal.date(byAdding: .day, value: -83, to: endDay) ?? range.start
        let gridStart = max(cal.startOfDay(for: range.start), maxStart)

        var days: [Date] = []
        var cursor = gridStart
        while cursor <= endDay && days.count < 90 {
            days.append(cursor)
            guard let next = cal.date(byAdding: .day, value: 1, to: cursor) else { break }
            cursor = next
        }

        let dailyAmounts = days.map { sumAmount(byDay[$0] ?? [], filter: filter, store: store) }
        let maxDaily = dailyAmounts.max() ?? 0.0

        return days.enumerated().map { idx, day in
            let txs = byDay[day] ?? []
            let amt = dailyAmounts[idx]
            let level: Int
            if amt <= 0.01 || maxDaily <= 0.01 {
                level = 0
            } else {
                let ratio = amt / maxDaily
                if ratio < 0.25 { level = 1 }
                else if ratio < 0.50 { level = 2 }
                else if ratio < 0.75 { level = 3 }
                else { level = 4 }
            }
            return CalendarHeatmapDay(
                id: "hm_\(idx)",
                date: day,
                label: BRLFormatters.shortDate(day),
                amount: amt,
                count: txs.count,
                intensityLevel: level,
                transactions: txs
            )
        }
    }

    public static func buildMerchantPareto(
        transactions: [FinancialTransaction],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [MerchantParetoItem] {
        let expTxs = transactions.filter { $0.type == .expense }
        let total = sumAmount(expTxs, filter: filter, store: store)
        guard total > 0.001 else { return [] }

        var grouped: [String: [FinancialTransaction]] = [:]
        for tx in expTxs {
            let key = tx.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = key.isEmpty ? "Sem descrição" : key
            grouped[label, default: []].append(tx)
        }

        return grouped.map { name, txs in
            let amt = sumAmount(txs, filter: filter, store: store)
            return MerchantParetoItem(
                id: name,
                name: name,
                totalAmount: amt,
                count: txs.count,
                averageTicket: amt / Double(max(1, txs.count)),
                sharePercent: (amt / total) * 100.0,
                transactions: txs
            )
        }
        .sorted { $0.totalAmount > $1.totalAmount }
        .prefix(10)
        .map { $0 }
    }

    // MARK: - Tab 3 Builders (Credit Cards)

    public static func buildInstallmentCascade(
        filter: AnalyticsFilterState,
        referenceDate: Date,
        store: FinancialDataStore
    ) -> (points: [CardCascadePoint], biggestReliefMonthLabel: String?, biggestReliefAmount: Double) {
        let cal = store.calendar
        let cards = selectedCreditCards(filter: filter, store: store)
        let startMonth = store.startOfMonth(for: referenceDate)

        var points: [CardCascadePoint] = []
        var monthlyTotals: [(label: String, total: Double)] = []

        for offset in 0..<12 {
            guard let mDate = cal.date(byAdding: .month, value: offset, to: startMonth) else { continue }
            let yr = cal.component(.year, from: mDate)
            let mo = cal.component(.month, from: mDate)
            let ymKey = yr * 100 + mo
            let mLabel = CreditCardEngine.shortInvoiceLabel(year: yr, month: mo)
            var mSum = 0.0

            for card in cards {
                let summary = store.invoiceSummary(for: card.id, year: yr, month: mo)
                let txs = summary?.transactions ?? []
                let amt = txs.reduce(0.0) { $0 + store.effectiveTransactionAmountInBRL(for: $1) }
                mSum += amt
                if amt > 0.001 {
                    points.append(CardCascadePoint(
                        id: "casc_\(ymKey)_\(card.id.uuidString)",
                        monthLabel: mLabel,
                        monthKey: ymKey,
                        cardId: card.id,
                        cardName: card.name,
                        colorHex: card.colorHex,
                        amount: amt,
                        transactions: txs
                    ))
                }
            }
            monthlyTotals.append((mLabel, mSum))
        }

        var biggestReliefLabel: String? = nil
        var biggestReliefDrop = 0.0
        for idx in 1..<monthlyTotals.count {
            let drop = monthlyTotals[idx - 1].total - monthlyTotals[idx].total
            if drop > biggestReliefDrop {
                biggestReliefDrop = drop
                biggestReliefLabel = monthlyTotals[idx].label
            }
        }

        return (points, biggestReliefLabel, biggestReliefDrop)
    }

    public static func buildCardInvoiceHistory(
        months: [Date],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [CardInvoiceHistoryPoint] {
        let cal = store.calendar
        let cards = selectedCreditCards(filter: filter, store: store)
        var points: [CardInvoiceHistoryPoint] = []

        for mDate in months {
            let yr = cal.component(.year, from: mDate)
            let mo = cal.component(.month, from: mDate)
            let ymKey = yr * 100 + mo
            let label = CreditCardEngine.shortInvoiceLabel(year: yr, month: mo)

            for card in cards {
                let summary = store.invoiceSummary(for: card.id, year: yr, month: mo)
                let total = summary?.totalAmount ?? 0.0
                let util = card.totalLimit > 0 ? (total / card.totalLimit) * 100.0 : 0.0
                points.append(CardInvoiceHistoryPoint(
                    id: "inv_\(ymKey)_\(card.id.uuidString)",
                    monthLabel: label,
                    monthKey: ymKey,
                    cardId: card.id,
                    cardName: card.name,
                    colorHex: card.colorHex,
                    invoiceTotal: total,
                    limitUtilizationPercent: util,
                    transactions: summary?.transactions ?? []
                ))
            }
        }
        return points
    }

    public static func buildCardSpotVsInstallment(
        months: [Date],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [CardSpotVsInstallmentPoint] {
        let cal = store.calendar
        let cards = selectedCreditCards(filter: filter, store: store)
        return months.map { mDate in
            let yr = cal.component(.year, from: mDate)
            let mo = cal.component(.month, from: mDate)
            let ymKey = yr * 100 + mo
            let label = CreditCardEngine.shortInvoiceLabel(year: yr, month: mo)

            var spot = 0.0
            var installment = 0.0
            var allTxs: [FinancialTransaction] = []

            for card in cards {
                let txs = store.invoiceSummary(for: card.id, year: yr, month: mo)?.transactions ?? []
                allTxs.append(contentsOf: txs)
                for tx in txs {
                    let amt = store.effectiveTransactionAmountInBRL(for: tx)
                    if (tx.installmentTotal ?? 1) > 1 {
                        installment += amt
                    } else {
                        spot += amt
                    }
                }
            }

            return CardSpotVsInstallmentPoint(
                id: "svi_\(ymKey)",
                monthLabel: label,
                monthKey: ymKey,
                spotAmount: spot,
                installmentAmount: installment,
                transactions: allTxs
            )
        }
    }

    // MARK: - Tab 4 Builders (Debts & Interest)

    public static func buildDebtInterestVsPrincipal(
        months: [Date],
        transactions: [FinancialTransaction],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [DebtInterestVsPrincipalPoint] {
        let activeContracts = store.activeContracts.filter { !$0.isSettled }
        let avgInterestRatio: Double = {
            var totalPmt = 0.0
            var totalInt = 0.0
            for c in activeContracts {
                totalPmt += c.installmentAmount
                if c.kind == .financing {
                    totalInt += c.effectiveFinancingModel?.currentMonthlyInterest ?? 0.0
                } else {
                    totalInt += c.effectiveLoanModel?.currentMonthlyInterest ?? 0.0
                }
            }
            return totalPmt > 0 ? min(max(totalInt / totalPmt, 0.0), 0.95) : 0.35
        }()

        return months.enumerated().map { idx, mDate in
            let mEnd = store.endOfMonth(for: mDate)
            let label = BRLFormatters.shortMonthYearFormatter.string(from: mDate).capitalized
            let mTxs = transactions.filter {
                $0.type == .expense &&
                ($0.linkedContractId != nil || $0.linkedDebtId != nil) &&
                $0.date >= mDate && $0.date <= mEnd
            }

            let extraAmort = mTxs.filter {
                let origin = $0.effectiveOrigin
                return origin == .financingAmortization || origin == .loanAmortization || origin == .loanPayoff || origin == .contractSettlement || origin == .plannedAmortization
            }
            let regular = mTxs.filter {
                let origin = $0.effectiveOrigin
                return origin != .financingAmortization && origin != .loanAmortization && origin != .loanPayoff && origin != .contractSettlement && origin != .plannedAmortization
            }

            let regularSum = sumAmount(regular, filter: filter, store: store)
            let extraSum = sumAmount(extraAmort, filter: filter, store: store)

            let interest = regularSum * avgInterestRatio
            let principal = max(0.0, regularSum - interest) + extraSum

            return DebtInterestVsPrincipalPoint(
                id: "dip_\(idx)_\(label)",
                monthLabel: label,
                monthDate: mDate,
                interestPaid: interest,
                principalAmortized: principal,
                transactions: mTxs
            )
        }
    }

    public static func buildDeleverageCurve(store: FinancialDataStore) -> [DeleverageCurvePoint] {
        let active = store.activeContracts.filter { !$0.isSettled }
        let startBalance = active.reduce(0.0) { $0 + store.currentOutstandingBalance(for: $1) }
        guard startBalance > 0.01 else { return [] }

        let monthlyInstallmentTotal = active.reduce(0.0) { $0 + $1.installmentAmount }
        let monthlyPlannedExtra = active.reduce(0.0) { acc, c in
            guard let plan = store.amortizationPlan(for: c.id) else { return acc }
            let pending = plan.items.filter { $0.status == .pending }
            let avg = pending.isEmpty ? 0.0 : pending.reduce(0.0) { $0 + LoanProjectionEngine.toDouble($1.amount) } / 12.0
            return acc + avg
        }

        var contractual = startBalance
        var planned = startBalance
        var points: [DeleverageCurvePoint] = []

        for m in 0...24 {
            let mDate = store.calendar.date(byAdding: .month, value: m, to: store.selectedMonth) ?? store.selectedMonth
            let label = BRLFormatters.shortMonthYearFormatter.string(from: mDate).capitalized
            points.append(DeleverageCurvePoint(
                id: "del_\(m)",
                monthIndex: m,
                label: label,
                contractualBalance: max(0.0, contractual),
                plannedBalance: max(0.0, planned)
            ))
            contractual = max(0.0, contractual - (monthlyInstallmentTotal * 0.65))
            planned = max(0.0, planned - (monthlyInstallmentTotal * 0.65 + monthlyPlannedExtra))
        }
        return points
    }

    public static func buildDTIEvolution(months: [Date], store: FinancialDataStore) -> [DTIEvolutionPoint] {
        months.enumerated().map { idx, mDate in
            let breakdown = store.buildPeriodDebtServiceBreakdown(referenceDate: mDate, isAnnual: false)
            let label = BRLFormatters.shortMonthYearFormatter.string(from: mDate).capitalized
            return DTIEvolutionPoint(
                id: "dti_\(idx)_\(label)",
                monthLabel: label,
                monthDate: mDate,
                dtiPercent: breakdown.debtToIncomeRatio,
                debtService: breakdown.totalDebtService,
                income: breakdown.periodIncome
            )
        }
    }

    // MARK: - Tab 5 Builders (Net Worth & Income)

    public static func buildNetWorthTimeline(store: FinancialDataStore) -> [NetWorthTimelinePoint] {
        guard store.isActiveProfileMain else {
            let walletBalance = store.totalCheckingBalanceNow
            return [
                NetWorthTimelinePoint(
                    id: "nw_profile_now",
                    label: "Atual",
                    assetsBRL: walletBalance,
                    liabilitiesNegativeBRL: 0.0,
                    netWorthBRL: walletBalance
                )
            ]
        }
        let sortedSnaps = store.netWorthSnapshots.sorted { $0.yearMonthKey < $1.yearMonthKey }
        if !sortedSnaps.isEmpty {
            return sortedSnaps.map { snap in
                let yr = snap.yearMonthKey / 100
                let mo = snap.yearMonthKey % 100
                let label = String(format: "%02d/%02d", mo, yr % 100)
                return NetWorthTimelinePoint(
                    id: "nw_\(snap.yearMonthKey)",
                    label: label,
                    assetsBRL: snap.totalAssetsBRL,
                    liabilitiesNegativeBRL: -snap.totalLiabilitiesBRL,
                    netWorthBRL: snap.netWorthBRL
                )
            }
        }

        let current = store.netWorthOverview()
        return [
            NetWorthTimelinePoint(
                id: "nw_now",
                label: "Atual",
                assetsBRL: current.totalAssetsBRL,
                liabilitiesNegativeBRL: -current.totalLiabilitiesBRL,
                netWorthBRL: current.netWorthBRL
            )
        ]
    }

    public static func buildIncomeComposition(
        months: [Date],
        transactions: [FinancialTransaction],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [IncomeCompositionPoint] {
        let incTxs = transactions.filter { $0.type == .income }
        return months.enumerated().map { idx, mDate in
            let mEnd = store.endOfMonth(for: mDate)
            let label = BRLFormatters.shortMonthYearFormatter.string(from: mDate).capitalized
            let mTxs = incTxs.filter { $0.date >= mDate && $0.date <= mEnd }

            let fixed = sumAmount(mTxs.filter { $0.recurrenceMode == .recurring || $0.recurrenceMode == .repeated }, filter: filter, store: store)
            let passive = sumAmount(mTxs.filter { $0.transactionOrigin == .investmentRedemption }, filter: filter, store: store)
            let extra = sumAmount(mTxs.filter { $0.recurrenceMode == .single && $0.transactionOrigin != .investmentRedemption }, filter: filter, store: store)

            return IncomeCompositionPoint(
                id: "inc_\(idx)_\(label)",
                monthLabel: label,
                fixedIncome: fixed,
                seasonalOrExtraIncome: extra,
                passiveIncome: passive,
                transactions: mTxs
            )
        }
    }

    // MARK: - Private Helpers

    private static func selectedCreditCards(filter: AnalyticsFilterState, store: FinancialDataStore) -> [CreditCard] {
        if filter.selectedCreditCardIds.isEmpty {
            return store.activeCreditCards
        }
        return store.activeCreditCards.filter { filter.selectedCreditCardIds.contains($0.id) }
    }

    private static func sumAmount(
        _ txs: [FinancialTransaction],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> Double {
        let decimalSum = txs.reduce(Decimal.zero) { acc, tx in
            acc + Decimal(normalizedAmountBRL(for: tx, filter: filter, store: store))
        }
        return NSDecimalNumber(decimal: decimalSum).doubleValue
    }

    private static func buildCategoryTotals(
        transactions: [FinancialTransaction],
        filter: AnalyticsFilterState,
        store: FinancialDataStore
    ) -> [(id: UUID, name: String, amount: Double, share: Double)] {
        let total = sumAmount(transactions, filter: filter, store: store)
        guard total > 0.001 else { return [] }

        var grouped: [UUID: Double] = [:]
        for tx in transactions {
            grouped[tx.categoryId, default: 0.0] += normalizedAmountBRL(for: tx, filter: filter, store: store)
        }

        return grouped.map { id, amt in
            let name = store.category(for: id)?.name ?? "Outros"
            return (id: id, name: name, amount: amt, share: (amt / total) * 100.0)
        }.sorted { $0.amount > $1.amount }
    }
}
