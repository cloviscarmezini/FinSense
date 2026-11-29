import SwiftUI
import Charts

// MARK: - Aba 3: Cartões & Comprometimento Futuro

public struct AnalyticsCreditCardsTabView: View {
    public let store: FinancialDataStore
    public let filter: AnalyticsFilterState
    public let range: (start: Date, end: Date, months: [Date])
    public let onSelectDrillDown: (AnalyticsDrillDownPayload) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredCascadeMonth: String? = nil
    @State private var hoveredInvoiceMonth: String? = nil
    @State private var hoveredSpotMonth: String? = nil

    public var body: some View {
        let cascade = MultidimensionalAnalyticsEngine.buildInstallmentCascade(
            filter: filter,
            referenceDate: range.end,
            store: store
        )
        let invoiceHistory = MultidimensionalAnalyticsEngine.buildCardInvoiceHistory(
            months: range.months,
            filter: filter,
            store: store
        )
        let spotVsInst = MultidimensionalAnalyticsEngine.buildCardSpotVsInstallment(
            months: range.months,
            filter: filter,
            store: store
        )
        let axisColor = AnalyticsChartFormatting.axisLabelColor(for: colorScheme)
        let gridColor = AnalyticsChartFormatting.gridLineColor(for: colorScheme)

        if store.creditCards.isEmpty {
            AnalyticsEmptyStateCard(
                icon: "creditcard",
                title: "Nenhum cartão de crédito cadastrado",
                message: "Cadastre seus cartões para visualizar a cascata de parcelas futuras, uso de limite e histórico de faturas."
            )
        } else {
            VStack(spacing: 16) {
                // 1. Cascata de Parcelamentos Futuros (12 Meses)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Cascata de Parcelamentos Futuros (Próximos 12 Meses)")
                                .font(.headline)
                            Text("Projeção empilhada por cartão das faturas já contratadas (clique no mês para inspecionar)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let reliefLbl = cascade.biggestReliefMonthLabel, cascade.biggestReliefAmount > 10 {
                            Label("Maior alívio em \(reliefLbl): -\(BRLFormatters.currency(cascade.biggestReliefAmount))", systemImage: "arrow.down.right.circle.fill")
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(FinSenseTheme.emerald.opacity(0.14)))
                                .foregroundStyle(FinSenseTheme.emerald)
                        }
                    }

                    if let hm = hoveredCascadeMonth {
                        let monthPts = cascade.points.filter { $0.monthLabel == hm }
                        let totalM = monthPts.reduce(0.0) { $0 + $1.amount }
                        HStack(spacing: 10) {
                            Text(hm).font(.caption.bold())
                            Text("Total projetado: \(BRLFormatters.currency(totalM))")
                                .font(.caption.bold())
                                .foregroundStyle(FinSenseTheme.cyan)
                                .monospacedDigit()
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 8).fill(FinSenseTheme.nestedSurface(for: colorScheme)))
                    }

                    if cascade.points.isEmpty {
                        Text("Nenhuma parcela futura contratada nos próximos 12 meses.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 200)
                    } else {
                        Chart(cascade.points) { pt in
                            BarMark(
                                x: .value("Mês", pt.monthLabel),
                                y: .value("Valor", pt.amount)
                            )
                            .foregroundStyle(Color(hex: pt.colorHex))
                            .cornerRadius(4)
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading) { val in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                                    .foregroundStyle(gridColor)
                                if let num = val.as(Double.self) {
                                    AxisValueLabel {
                                        Text(AnalyticsChartFormatting.axisLabel(num))
                                            .font(.system(size: 10, design: .rounded))
                                            .foregroundStyle(axisColor)
                                            .monospacedDigit()
                                    }
                                }
                            }
                        }
                        .chartXAxis {
                            AxisMarks { val in
                                if let lbl = val.as(String.self) {
                                    AxisValueLabel {
                                        Text(lbl)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(lbl == cascade.biggestReliefMonthLabel ? FinSenseTheme.emerald : axisColor)
                                    }
                                }
                            }
                        }
                        .chartOverlay { proxy in
                            GeometryReader { geometry in
                                Rectangle()
                                    .fill(Color.clear)
                                    .contentShape(Rectangle())
                                    .onContinuousHover { phase in
                                        switch phase {
                                        case .active(let loc):
                                            if let frame = proxy.plotFrame {
                                                let x = loc.x - geometry[frame].origin.x
                                                hoveredCascadeMonth = proxy.value(atX: x)
                                            }
                                        case .ended:
                                            hoveredCascadeMonth = nil
                                        }
                                    }
                                    .onTapGesture { loc in
                                        if let frame = proxy.plotFrame {
                                            let x = loc.x - geometry[frame].origin.x
                                            if let lbl: String = proxy.value(atX: x) {
                                                let pts = cascade.points.filter { $0.monthLabel == lbl }
                                                let txs = pts.flatMap(\.transactions)
                                                let total = pts.reduce(0.0) { $0 + $1.amount }
                                                if !txs.isEmpty {
                                                    onSelectDrillDown(
                                                        AnalyticsDrillDownPayload(
                                                            id: "casc_\(lbl)",
                                                            title: "Faturas Projetadas • \(lbl)",
                                                            subtitle: "\(pts.count) cartão(ões) com lançamentos",
                                                            transactions: txs,
                                                            totalAmountBRL: total
                                                        )
                                                    )
                                                }
                                            }
                                        }
                                    }
                            }
                        }
                        .frame(height: 225)
                    }
                }
                .bentoCard(padding: 18)

                HStack(alignment: .top, spacing: 16) {
                    // 2. Histórico de Faturas & % Uso de Limite
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Histórico de Faturas & Limite")
                                    .font(.headline)
                                Text("Evolução do valor das faturas e taxa de utilização do limite")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let hm = hoveredInvoiceMonth {
                                let pts = invoiceHistory.filter { $0.monthLabel == hm }
                                let sum = pts.reduce(0.0) { $0 + $1.invoiceTotal }
                                let maxUtil = pts.map(\.limitUtilizationPercent).max() ?? 0.0
                                Text("\(hm): \(BRLFormatters.currency(sum)) (\(String(format: "%.0f%%", maxUtil)))")
                                    .font(.caption.bold())
                                    .foregroundStyle(FinSenseTheme.indigo)
                                    .monospacedDigit()
                            }
                        }

                        Chart(invoiceHistory) { pt in
                            BarMark(
                                x: .value("Mês", pt.monthLabel),
                                y: .value("Fatura", pt.invoiceTotal)
                            )
                            .foregroundStyle(Color(hex: pt.colorHex).opacity(0.85))
                            .position(by: .value("Cartão", pt.cardName))
                            .cornerRadius(4)
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading) { val in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                                    .foregroundStyle(gridColor)
                                if let num = val.as(Double.self) {
                                    AxisValueLabel {
                                        Text(AnalyticsChartFormatting.axisLabel(num))
                                            .font(.system(size: 10, design: .rounded))
                                            .foregroundStyle(axisColor)
                                            .monospacedDigit()
                                    }
                                }
                            }
                        }
                        .chartXAxis {
                            AxisMarks { val in
                                if let lbl = val.as(String.self) {
                                    AxisValueLabel {
                                        Text(lbl)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(axisColor)
                                    }
                                }
                            }
                        }
                        .chartOverlay { proxy in
                            GeometryReader { geometry in
                                Rectangle()
                                    .fill(Color.clear)
                                    .contentShape(Rectangle())
                                    .onContinuousHover { phase in
                                        switch phase {
                                        case .active(let loc):
                                            if let frame = proxy.plotFrame {
                                                let x = loc.x - geometry[frame].origin.x
                                                hoveredInvoiceMonth = proxy.value(atX: x)
                                            }
                                        case .ended:
                                            hoveredInvoiceMonth = nil
                                        }
                                    }
                                    .onTapGesture { loc in
                                        if let frame = proxy.plotFrame {
                                            let x = loc.x - geometry[frame].origin.x
                                            if let lbl: String = proxy.value(atX: x) {
                                                let pts = invoiceHistory.filter { $0.monthLabel == lbl }
                                                let txs = pts.flatMap(\.transactions)
                                                let total = pts.reduce(0.0) { $0 + $1.invoiceTotal }
                                                if !txs.isEmpty {
                                                    onSelectDrillDown(
                                                        AnalyticsDrillDownPayload(
                                                            id: "inv_\(lbl)",
                                                            title: "Faturas • \(lbl)",
                                                            subtitle: "\(txs.count) compras no ciclo",
                                                            transactions: txs,
                                                            totalAmountBRL: total
                                                        )
                                                    )
                                                }
                                            }
                                        }
                                    }
                            }
                        }
                        .frame(height: 215)
                    }
                    .frame(maxWidth: .infinity)
                    .bentoCard(padding: 18)

                    // 3. À Vista vs. Parcelado no Cartão
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("À Vista vs. Parcelado")
                                    .font(.headline)
                                Text("Compras 1x no mês contra parcelas herdadas de compras anteriores")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let hm = hoveredSpotMonth,
                               let pt = spotVsInst.first(where: { $0.monthLabel == hm }) {
                                Text("\(hm): 1x \(BRLFormatters.currency(pt.spotAmount)) • Parc. \(BRLFormatters.currency(pt.installmentAmount))")
                                    .font(.caption2.bold())
                                    .foregroundStyle(FinSenseTheme.cyan)
                                    .monospacedDigit()
                            }
                        }

                        Chart(spotVsInst) { pt in
                            BarMark(
                                x: .value("Mês", pt.monthLabel),
                                y: .value("Valor", pt.spotAmount)
                            )
                            .foregroundStyle(FinSenseTheme.emerald.opacity(0.82))
                            .cornerRadius(4)

                            BarMark(
                                x: .value("Mês", pt.monthLabel),
                                y: .value("Valor", pt.installmentAmount)
                            )
                            .foregroundStyle(FinSenseTheme.amber.opacity(0.85))
                            .cornerRadius(4)
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading) { val in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                                    .foregroundStyle(gridColor)
                                if let num = val.as(Double.self) {
                                    AxisValueLabel {
                                        Text(AnalyticsChartFormatting.axisLabel(num))
                                            .font(.system(size: 10, design: .rounded))
                                            .foregroundStyle(axisColor)
                                            .monospacedDigit()
                                    }
                                }
                            }
                        }
                        .chartXAxis {
                            AxisMarks { val in
                                if let lbl = val.as(String.self) {
                                    AxisValueLabel {
                                        Text(lbl)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(axisColor)
                                    }
                                }
                            }
                        }
                        .chartOverlay { proxy in
                            GeometryReader { geometry in
                                Rectangle()
                                    .fill(Color.clear)
                                    .contentShape(Rectangle())
                                    .onContinuousHover { phase in
                                        switch phase {
                                        case .active(let loc):
                                            if let frame = proxy.plotFrame {
                                                let x = loc.x - geometry[frame].origin.x
                                                hoveredSpotMonth = proxy.value(atX: x)
                                            }
                                        case .ended:
                                            hoveredSpotMonth = nil
                                        }
                                    }
                            }
                        }
                        .frame(height: 215)
                    }
                    .frame(maxWidth: .infinity)
                    .bentoCard(padding: 18)
                }
            }
        }
    }
}

// MARK: - Aba 4: Dívidas, Juros & Desalavancagem

public struct AnalyticsDebtsTabView: View {
    public let store: FinancialDataStore
    public let filter: AnalyticsFilterState
    public let range: (start: Date, end: Date, months: [Date])
    public let currentTxs: [FinancialTransaction]
    public let onSelectDrillDown: (AnalyticsDrillDownPayload) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredDebtMonth: String? = nil
    @State private var hoveredDTIMonth: String? = nil

    public var body: some View {
        let interestSeries = MultidimensionalAnalyticsEngine.buildDebtInterestVsPrincipal(
            months: range.months,
            transactions: currentTxs,
            filter: filter,
            store: store
        )
        let deleverageCurve = MultidimensionalAnalyticsEngine.buildDeleverageCurve(store: store)
        let dtiSeries = MultidimensionalAnalyticsEngine.buildDTIEvolution(months: range.months, store: store)
        let axisColor = AnalyticsChartFormatting.axisLabelColor(for: colorScheme)
        let gridColor = AnalyticsChartFormatting.gridLineColor(for: colorScheme)

        if store.contracts.isEmpty && store.activeDebts.isEmpty {
            AnalyticsEmptyStateCard(
                icon: "checkmark.shield.fill",
                title: "Nenhum empréstimo, financiamento ou dívida ativa",
                message: "Quando houver contratos ou acordos cadastrados, você poderá analisar juros queimados, principal amortizado, DTI e curva de desalavancagem."
            )
        } else {
            VStack(spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    // 1. Juros Queimados vs Principal Amortizado
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Juros Queimados vs. Principal Amortizado")
                                    .font(.headline)
                                Text("Parcela efetiva que reduziu saldo devedor vs. custo de juros")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let hm = hoveredDebtMonth,
                               let pt = interestSeries.first(where: { $0.monthLabel == hm }) {
                                Text("\(hm): Amort. \(BRLFormatters.currency(pt.principalAmortized)) • Juros \(BRLFormatters.currency(pt.interestPaid))")
                                    .font(.caption2.bold())
                                    .foregroundStyle(FinSenseTheme.cyan)
                                    .monospacedDigit()
                            }
                        }

                        Chart(interestSeries) { pt in
                            BarMark(
                                x: .value("Mês", pt.monthLabel),
                                y: .value("Principal", pt.principalAmortized)
                            )
                            .foregroundStyle(FinSenseTheme.emerald.opacity(0.85))
                            .cornerRadius(4)

                            BarMark(
                                x: .value("Mês", pt.monthLabel),
                                y: .value("Juros", pt.interestPaid)
                            )
                            .foregroundStyle(FinSenseTheme.coral.opacity(0.85))
                            .cornerRadius(4)
                        }
                        .chartYAxis {
                            AxisMarks(position: .leading) { val in
                                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                                    .foregroundStyle(gridColor)
                                if let num = val.as(Double.self) {
                                    AxisValueLabel {
                                        Text(AnalyticsChartFormatting.axisLabel(num))
                                            .font(.system(size: 10, design: .rounded))
                                            .foregroundStyle(axisColor)
                                            .monospacedDigit()
                                    }
                                }
                            }
                        }
                        .chartXAxis {
                            AxisMarks { val in
                                if let lbl = val.as(String.self) {
                                    AxisValueLabel {
                                        Text(lbl)
                                            .font(.system(size: 10, weight: .medium))
                                            .foregroundStyle(axisColor)
                                    }
                                }
                            }
                        }
                        .chartOverlay { proxy in
                            GeometryReader { geometry in
                                Rectangle()
                                    .fill(Color.clear)
                                    .contentShape(Rectangle())
                                    .onContinuousHover { phase in
                                        switch phase {
                                        case .active(let loc):
                                            if let frame = proxy.plotFrame {
                                                let x = loc.x - geometry[frame].origin.x
                                                hoveredDebtMonth = proxy.value(atX: x)
                                            }
                                        case .ended:
                                            hoveredDebtMonth = nil
                                        }
                                    }
                                    .onTapGesture { loc in
                                        if let frame = proxy.plotFrame {
                                            let x = loc.x - geometry[frame].origin.x
                                            if let lbl: String = proxy.value(atX: x),
                                               let pt = interestSeries.first(where: { $0.monthLabel == lbl }),
                                               !pt.transactions.isEmpty {
                                                onSelectDrillDown(
                                                    AnalyticsDrillDownPayload(
                                                        id: "debt_\(pt.id)",
                                                        title: "Pagamentos de Contratos • \(lbl)",
                                                        subtitle: "Principal: \(BRLFormatters.currency(pt.principalAmortized)) • Juros: \(BRLFormatters.currency(pt.interestPaid))",
                                                        transactions: pt.transactions,
                                                        totalAmountBRL: pt.principalAmortized + pt.interestPaid
                                                    )
                                                )
                                            }
                                        }
                                    }
                            }
                        }
                        .frame(height: 220)
                    }
                    .frame(maxWidth: .infinity)
                    .bentoCard(padding: 18)

                    // 2. Curva de Desalavancagem (Contratual vs Plano de Amortização)
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Curva de Desalavancagem (24 Meses)")
                                .font(.headline)
                            Text("Trajetória contratual (cinza tracejado) vs. plano de amortização (ciano)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if deleverageCurve.isEmpty {
                            Text("Sem saldo devedor ativo em contratos para projeção.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 220)
                        } else {
                            Chart(deleverageCurve) { pt in
                                LineMark(
                                    x: .value("Mês", pt.monthIndex),
                                    y: .value("Saldo", pt.contractualBalance),
                                    series: .value("Curva", "Contratual")
                                )
                                .foregroundStyle(FinSenseTheme.slateLight)
                                .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 4]))

                                LineMark(
                                    x: .value("Mês", pt.monthIndex),
                                    y: .value("Saldo", pt.plannedBalance),
                                    series: .value("Curva", "Com Plano")
                                )
                                .foregroundStyle(FinSenseTheme.cyan)
                                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            }
                            .chartYAxis {
                                AxisMarks(position: .leading) { val in
                                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                                        .foregroundStyle(gridColor)
                                    if let num = val.as(Double.self) {
                                        AxisValueLabel {
                                            Text(AnalyticsChartFormatting.axisLabel(num))
                                                .font(.system(size: 10, design: .rounded))
                                                .foregroundStyle(axisColor)
                                                .monospacedDigit()
                                        }
                                    }
                                }
                            }
                            .chartXAxis {
                                AxisMarks(values: [0, 6, 12, 18, 24]) { val in
                                    if let mIdx = val.as(Int.self),
                                       let pt = deleverageCurve.first(where: { $0.monthIndex == mIdx }) {
                                        AxisValueLabel {
                                            Text(pt.label)
                                                .font(.system(size: 10, weight: .medium))
                                                .foregroundStyle(axisColor)
                                        }
                                    }
                                }
                            }
                            .frame(height: 220)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .bentoCard(padding: 18)
                }

                // 3. Evolução do DTI
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Evolução do DTI (Comprometimento de Renda com Dívidas)")
                                .font(.headline)
                            Text("Faixas de referência: <30% saudável (esmeralda) • 30–40% atenção (âmbar) • >40% crítico (coral)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let hm = hoveredDTIMonth,
                           let pt = dtiSeries.first(where: { $0.monthLabel == hm }) {
                            Text("\(hm): DTI \(String(format: "%.1f%%", pt.dtiPercent)) (\(BRLFormatters.currency(pt.debtService)))")
                                .font(.caption.bold())
                                .foregroundStyle(pt.dtiPercent <= 30 ? FinSenseTheme.emerald : (pt.dtiPercent <= 40 ? FinSenseTheme.amber : FinSenseTheme.coral))
                                .monospacedDigit()
                        }
                    }

                    Chart {
                        RuleMark(y: .value("Saudável", 30))
                            .foregroundStyle(FinSenseTheme.emerald.opacity(0.45))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                        RuleMark(y: .value("Crítico", 40))
                            .foregroundStyle(FinSenseTheme.coral.opacity(0.50))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))

                        ForEach(dtiSeries) { pt in
                            LineMark(
                                x: .value("Mês", pt.monthLabel),
                                y: .value("DTI", pt.dtiPercent)
                            )
                            .foregroundStyle(FinSenseTheme.cyan)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                            .interpolationMethod(.catmullRom)

                            PointMark(
                                x: .value("Mês", pt.monthLabel),
                                y: .value("DTI", pt.dtiPercent)
                            )
                            .foregroundStyle(pt.dtiPercent <= 30 ? FinSenseTheme.emerald : (pt.dtiPercent <= 40 ? FinSenseTheme.amber : FinSenseTheme.coral))
                            .symbolSize(34)
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { val in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                                .foregroundStyle(gridColor)
                            if let num = val.as(Double.self) {
                                AxisValueLabel {
                                    Text("\(Int(num.rounded()))%")
                                        .font(.system(size: 10, design: .rounded))
                                        .foregroundStyle(axisColor)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                    .chartXAxis {
                        AxisMarks { val in
                            if let lbl = val.as(String.self) {
                                AxisValueLabel {
                                    Text(lbl)
                                        .font(.system(size: 10.5, weight: .medium))
                                        .foregroundStyle(axisColor)
                                }
                            }
                        }
                    }
                    .chartOverlay { proxy in
                        GeometryReader { geometry in
                            Rectangle()
                                .fill(Color.clear)
                                .contentShape(Rectangle())
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let loc):
                                        if let frame = proxy.plotFrame {
                                            let x = loc.x - geometry[frame].origin.x
                                            hoveredDTIMonth = proxy.value(atX: x)
                                        }
                                    case .ended:
                                        hoveredDTIMonth = nil
                                    }
                                }
                        }
                    }
                    .frame(height: 175)
                }
                .bentoCard(padding: 18)
            }
        }
    }
}

// MARK: - Aba 5: Patrimônio & Renda

public struct AnalyticsNetWorthTabView: View {
    public let store: FinancialDataStore
    public let filter: AnalyticsFilterState
    public let range: (start: Date, end: Date, months: [Date])
    public let currentTxs: [FinancialTransaction]
    public let onSelectDrillDown: (AnalyticsDrillDownPayload) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredIncomeMonth: String? = nil

    public var body: some View {
        let timeline = MultidimensionalAnalyticsEngine.buildNetWorthTimeline(store: store)
        let incomeComp = MultidimensionalAnalyticsEngine.buildIncomeComposition(
            months: range.months,
            transactions: currentTxs,
            filter: filter,
            store: store
        )
        let overview = store.netWorthOverview()
        let immediateLiquidity = overview.liquidAssetsBRL + overview.investmentsBRL
        let immobilizedAssets = max(0.0, overview.totalAssetsBRL - immediateLiquidity)
        let axisColor = AnalyticsChartFormatting.axisLabelColor(for: colorScheme)
        let gridColor = AnalyticsChartFormatting.gridLineColor(for: colorScheme)

        VStack(spacing: 16) {
            // 1. Balanço Patrimonial no Tempo
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Balanço Patrimonial no Tempo (Ativos vs. Passivos & Net Worth)")
                            .font(.headline)
                        Text("Ativos positivos acima do zero, passivos abaixo do zero e curva Net Worth em Ciano Luminoso")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if store.netWorthSnapshots.isEmpty {
                        Button {
                            _ = store.captureNetWorthSnapshot()
                        } label: {
                            Label("Registrar Snapshot", systemImage: "camera.aperture")
                        }
                        .buttonStyle(BentoGlassButtonStyle(tint: FinSenseTheme.indigo))
                    }
                }

                Chart(timeline) { pt in
                    BarMark(
                        x: .value("Período", pt.label),
                        y: .value("Ativos", pt.assetsBRL)
                    )
                    .foregroundStyle(FinSenseTheme.emerald.opacity(0.75))
                    .cornerRadius(4)

                    BarMark(
                        x: .value("Período", pt.label),
                        y: .value("Passivos", pt.liabilitiesNegativeBRL)
                    )
                    .foregroundStyle(FinSenseTheme.coral.opacity(0.78))
                    .cornerRadius(4)

                    LineMark(
                        x: .value("Período", pt.label),
                        y: .value("Net Worth", pt.netWorthBRL)
                    )
                    .foregroundStyle(FinSenseTheme.cyan)
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))

                    PointMark(
                        x: .value("Período", pt.label),
                        y: .value("Net Worth", pt.netWorthBRL)
                    )
                    .foregroundStyle(FinSenseTheme.cyan)
                    .symbolSize(34)
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { val in
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                            .foregroundStyle(gridColor)
                        if let num = val.as(Double.self) {
                            AxisValueLabel {
                                Text(AnalyticsChartFormatting.axisLabel(num))
                                    .font(.system(size: 10, design: .rounded))
                                    .foregroundStyle(axisColor)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
                .chartXAxis {
                    AxisMarks { val in
                        if let lbl = val.as(String.self) {
                            AxisValueLabel {
                                Text(lbl)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(axisColor)
                            }
                        }
                    }
                }
                .frame(height: 220)
            }
            .bentoCard(padding: 18)

            HStack(alignment: .top, spacing: 16) {
                // 2. Composição de Renda (Fixa vs Sazonal/Extra vs Passiva)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Composição de Renda Mensal")
                                .font(.headline)
                            Text("Fixa/Recorrente vs. Extras/Sazonais vs. Passiva/Resgates")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let hm = hoveredIncomeMonth,
                           let pt = incomeComp.first(where: { $0.monthLabel == hm }) {
                            Text("\(hm): Fixa \(BRLFormatters.currency(pt.fixedIncome)) • Extra \(BRLFormatters.currency(pt.seasonalOrExtraIncome))")
                                .font(.caption2.bold())
                                .foregroundStyle(FinSenseTheme.emerald)
                                .monospacedDigit()
                        }
                    }

                    Chart(incomeComp) { pt in
                        BarMark(x: .value("Mês", pt.monthLabel), y: .value("Fixa", pt.fixedIncome))
                            .foregroundStyle(FinSenseTheme.emerald.opacity(0.85))
                            .cornerRadius(4)
                        BarMark(x: .value("Mês", pt.monthLabel), y: .value("Extra", pt.seasonalOrExtraIncome))
                            .foregroundStyle(FinSenseTheme.cyan.opacity(0.85))
                            .cornerRadius(4)
                        BarMark(x: .value("Mês", pt.monthLabel), y: .value("Passiva", pt.passiveIncome))
                            .foregroundStyle(FinSenseTheme.indigo.opacity(0.85))
                            .cornerRadius(4)
                    }
                    .chartYAxis {
                        AxisMarks(position: .leading) { val in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                                .foregroundStyle(gridColor)
                            if let num = val.as(Double.self) {
                                AxisValueLabel {
                                    Text(AnalyticsChartFormatting.axisLabel(num))
                                        .font(.system(size: 10, design: .rounded))
                                        .foregroundStyle(axisColor)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                    .chartXAxis {
                        AxisMarks { val in
                            if let lbl = val.as(String.self) {
                                AxisValueLabel {
                                    Text(lbl)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundStyle(axisColor)
                                }
                            }
                        }
                    }
                    .chartOverlay { proxy in
                        GeometryReader { geometry in
                            Rectangle()
                                .fill(Color.clear)
                                .contentShape(Rectangle())
                                .onContinuousHover { phase in
                                    switch phase {
                                    case .active(let loc):
                                        if let frame = proxy.plotFrame {
                                            let x = loc.x - geometry[frame].origin.x
                                            hoveredIncomeMonth = proxy.value(atX: x)
                                        }
                                    case .ended:
                                        hoveredIncomeMonth = nil
                                    }
                                }
                                .onTapGesture { loc in
                                    if let frame = proxy.plotFrame {
                                        let x = loc.x - geometry[frame].origin.x
                                        if let lbl: String = proxy.value(atX: x),
                                           let pt = incomeComp.first(where: { $0.monthLabel == lbl }),
                                           !pt.transactions.isEmpty {
                                            let total = pt.fixedIncome + pt.seasonalOrExtraIncome + pt.passiveIncome
                                            onSelectDrillDown(
                                                AnalyticsDrillDownPayload(
                                                    id: "inc_\(pt.id)",
                                                    title: "Entradas • \(lbl)",
                                                    subtitle: "\(pt.transactions.count) recebimento(s)",
                                                    transactions: pt.transactions,
                                                    totalAmountBRL: total
                                                )
                                            )
                                        }
                                    }
                                }
                        }
                    }
                    .frame(height: 195)
                }
                .frame(maxWidth: .infinity)
                .bentoCard(padding: 18)

                // 3. Liquidez vs Imobilizado
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Liquidez vs. Imobilizado")
                            .font(.headline)
                        Text("Capacidade de conversão imediata comparada ao patrimônio físico/FGTS")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    let totalAssets = max(overview.totalAssetsBRL, 1.0)
                    let liqPct = min(max((immediateLiquidity / totalAssets) * 100.0, 0.0), 100.0)
                    let imobPct = max(0.0, 100.0 - liqPct)

                    VStack(spacing: 12) {
                        liquidityBarRow(
                            title: "Liquidez Imediata (Contas + Investimentos)",
                            amount: immediateLiquidity,
                            percent: liqPct,
                            color: FinSenseTheme.cyan,
                            icon: "drop.fill"
                        )

                        liquidityBarRow(
                            title: "Patrimônio Imobilizado (Imóveis, Veículos, FGTS)",
                            amount: immobilizedAssets,
                            percent: imobPct,
                            color: FinSenseTheme.indigo,
                            icon: "house.fill"
                        )
                    }

                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity)
                .bentoCard(padding: 18)
            }
        }
    }

    @ViewBuilder
    private func liquidityBarRow(title: String, amount: Double, percent: Double, color: Color, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(color)
                Text(title)
                    .font(.caption.weight(.semibold))
                Spacer()
                Text(String(format: "%.1f%%", percent))
                    .font(.caption2)
                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.55) : .secondary)
                    .monospacedDigit()
                Text(BRLFormatters.currency(amount))
                    .font(.caption.bold())
                    .foregroundStyle(colorScheme == .dark ? .white : .primary)
                    .monospacedDigit()
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06))
                        .frame(height: 6)
                    Capsule()
                        .fill(color)
                        .frame(width: max(4, geo.size.width * (percent / 100.0)), height: 6)
                }
            }
            .frame(height: 6)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10).fill(FinSenseTheme.nestedSurface(for: colorScheme)))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(FinSenseTheme.cardBorder(for: colorScheme), lineWidth: 0.75))
    }
}
