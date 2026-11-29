import SwiftUI
import Charts

// MARK: - Shared Axis Helpers (FinSense 2.0 Contrast)

enum AnalyticsChartFormatting {
    static let axisNumberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = Locale(identifier: "pt_BR")
        formatter.maximumFractionDigits = 0
        return formatter
    }()

    static func axisLabel(_ value: Double) -> String {
        axisNumberFormatter.string(from: NSNumber(value: value)) ?? "\(Int(value.rounded()))"
    }

    static func axisLabelColor(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.55) : Color.black.opacity(0.55)
    }

    static func gridLineColor(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06)
    }
}

// MARK: - Aba 1: Fluxo & Eficiência de Caixa

public struct AnalyticsCashFlowTabView: View {
    public let store: FinancialDataStore
    @Binding public var filter: AnalyticsFilterState
    public let range: (start: Date, end: Date, months: [Date])
    public let currentTxs: [FinancialTransaction]
    public let comparisonTxs: [FinancialTransaction]?
    public let onSelectDrillDown: (AnalyticsDrillDownPayload) -> Void
    public let onClearFilters: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredWaterfallLabel: String? = nil
    @State private var hoveredSavingsMonthId: String? = nil
    @State private var hoveredPacePoint: DailyPacePoint? = nil

    public var body: some View {
        let waterfallSteps = MultidimensionalAnalyticsEngine.buildIncomeWaterfall(
            transactions: currentTxs,
            filter: filter,
            store: store
        )
        let savingsSeries = MultidimensionalAnalyticsEngine.buildSavingsRateSeries(
            months: range.months,
            currentTxs: currentTxs,
            comparisonTxs: comparisonTxs,
            filter: filter,
            store: store
        )
        let paceSeries = MultidimensionalAnalyticsEngine.buildDailyPaceSeries(
            range: (range.start, range.end),
            transactions: currentTxs,
            filter: filter,
            store: store
        )
        let axisColor = AnalyticsChartFormatting.axisLabelColor(for: colorScheme)
        let gridColor = AnalyticsChartFormatting.gridLineColor(for: colorScheme)

        if currentTxs.isEmpty {
            AnalyticsEmptyStateCard(
                icon: "waveform.path.ecg",
                title: "Sem movimentações neste recorte",
                message: "Nenhuma transação corresponde aos filtros aplicados no período selecionado.",
                actionTitle: filter.hasCustomNarrowingFilters ? "Limpar Filtros" : nil,
                action: filter.hasCustomNarrowingFilters ? onClearFilters : nil
            )
        } else {
            VStack(spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    // 1. Cascata / Waterfall de Fluxo de Renda
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Cascata de Fluxo de Renda")
                                    .font(.headline)
                                Text("Decomposição da receita em dívida, fixos, variáveis e sobra (clique para inspecionar)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let lbl = hoveredWaterfallLabel,
                               let step = waterfallSteps.first(where: { $0.label == lbl }) {
                                Text("\(step.label): \(BRLFormatters.currency(step.amount))")
                                    .font(.caption.bold())
                                    .foregroundStyle(Color(hex: step.colorHex))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(FinSenseTheme.nestedSurface(for: colorScheme)))
                            }
                        }

                        Chart(waterfallSteps) { step in
                            BarMark(
                                x: .value("Etapa", step.label),
                                yStart: .value("Base", step.startY),
                                yEnd: .value("Topo", step.endY)
                            )
                            .foregroundStyle(Color(hex: step.colorHex).opacity(hoveredWaterfallLabel == step.label ? 1.0 : 0.85))
                            .cornerRadius(6)
                            .annotation(position: .top) {
                                Text(BRLFormatters.currency(step.amount))
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .foregroundStyle(axisColor)
                                    .monospacedDigit()
                            }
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
                                                hoveredWaterfallLabel = proxy.value(atX: x)
                                            }
                                        case .ended:
                                            hoveredWaterfallLabel = nil
                                        }
                                    }
                                    .onTapGesture { loc in
                                        if let frame = proxy.plotFrame {
                                            let x = loc.x - geometry[frame].origin.x
                                            if let label: String = proxy.value(atX: x),
                                               let step = waterfallSteps.first(where: { $0.label == label }),
                                               !step.transactions.isEmpty {
                                                onSelectDrillDown(
                                                    AnalyticsDrillDownPayload(
                                                        id: "wf_\(step.id)",
                                                        title: "Cascata • \(step.label)",
                                                        subtitle: "\(step.transactions.count) lançamentos no período",
                                                        transactions: step.transactions,
                                                        totalAmountBRL: step.amount
                                                    )
                                                )
                                            }
                                        }
                                    }
                            }
                        }
                        .frame(height: 235)
                    }
                    .frame(maxWidth: .infinity)
                    .bentoCard(padding: 18)

                    // 2. Evolução da Taxa de Poupança (Savings Rate)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Taxa de Poupança (Savings Rate)")
                                    .font(.headline)
                                Text("Percentual mensal poupado vs. meta editável")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            HStack(spacing: 6) {
                                Text("Meta:")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Button {
                                    filter.savingsGoalPercent = max(5, filter.savingsGoalPercent - 5)
                                } label: {
                                    Image(systemName: "minus")
                                        .font(.system(size: 10, weight: .bold))
                                }
                                .buttonStyle(BentoGlassButtonStyle(cornerRadius: 6, verticalPadding: 3, horizontalPadding: 6))

                                Text("\(Int(filter.savingsGoalPercent))%")
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundStyle(FinSenseTheme.cyan)
                                    .monospacedDigit()

                                Button {
                                    filter.savingsGoalPercent = min(80, filter.savingsGoalPercent + 5)
                                } label: {
                                    Image(systemName: "plus")
                                        .font(.system(size: 10, weight: .bold))
                                }
                                .buttonStyle(BentoGlassButtonStyle(cornerRadius: 6, verticalPadding: 3, horizontalPadding: 6))
                            }
                        }

                        if let hId = hoveredSavingsMonthId,
                           let pt = savingsSeries.first(where: { $0.id == hId }) {
                            HStack(spacing: 10) {
                                Text(pt.label).font(.caption.bold())
                                Text("Poupança: \(String(format: "%.1f%%", pt.savingsRatePercent))")
                                    .font(.caption.bold())
                                    .foregroundStyle(pt.savingsRatePercent >= filter.savingsGoalPercent ? FinSenseTheme.emerald : FinSenseTheme.amber)
                                Text("• Sobra: \(BRLFormatters.currency(pt.savingsAmount))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                if let comp = pt.comparisonRatePercent {
                                    Text("• Comparativo: \(String(format: "%.1f%%", comp))")
                                        .font(.caption)
                                        .foregroundStyle(FinSenseTheme.slateLight)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(FinSenseTheme.nestedSurface(for: colorScheme))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }

                        Chart {
                            RuleMark(y: .value("Meta", filter.savingsGoalPercent))
                                .foregroundStyle(FinSenseTheme.cyan.opacity(0.65))
                                .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [5, 4]))

                            ForEach(savingsSeries) { pt in
                                BarMark(
                                    x: .value("Mês", pt.label),
                                    y: .value("Taxa", pt.savingsRatePercent)
                                )
                                .foregroundStyle(pt.savingsRatePercent >= filter.savingsGoalPercent ? FinSenseTheme.emerald.opacity(0.85) : (pt.savingsRatePercent >= 0 ? FinSenseTheme.amber.opacity(0.80) : FinSenseTheme.coral.opacity(0.85)))
                                .cornerRadius(5)

                                if let comp = pt.comparisonRatePercent {
                                    LineMark(
                                        x: .value("Mês", pt.label),
                                        y: .value("Comparativo", comp)
                                    )
                                    .foregroundStyle(FinSenseTheme.slateLight)
                                    .lineStyle(StrokeStyle(lineWidth: 1.8, dash: [4, 3]))
                                }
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
                                                if let lbl: String = proxy.value(atX: x),
                                                   let pt = savingsSeries.first(where: { $0.label == lbl }) {
                                                    hoveredSavingsMonthId = pt.id
                                                    return
                                                }
                                            }
                                            hoveredSavingsMonthId = nil
                                        case .ended:
                                            hoveredSavingsMonthId = nil
                                        }
                                    }
                                    .onTapGesture { loc in
                                        if let frame = proxy.plotFrame {
                                            let x = loc.x - geometry[frame].origin.x
                                            if let lbl: String = proxy.value(atX: x),
                                               let pt = savingsSeries.first(where: { $0.label == lbl }),
                                               !pt.transactions.isEmpty {
                                                onSelectDrillDown(
                                                    AnalyticsDrillDownPayload(
                                                        id: "sr_\(pt.id)",
                                                        title: "Fluxo • \(pt.label)",
                                                        subtitle: "Poupança de \(String(format: "%.1f%%", pt.savingsRatePercent))",
                                                        transactions: pt.transactions,
                                                        totalAmountBRL: abs(pt.savingsAmount)
                                                    )
                                                )
                                            }
                                        }
                                    }
                            }
                        }
                        .frame(height: 235)
                    }
                    .frame(maxWidth: .infinity)
                    .bentoCard(padding: 18)
                }

                // 3. Curva Diária Acumulada com Sobreposição (Pace of Spend)
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Curva Diária Acumulada & Ritmo de Gastos (Pace of Spend)")
                                .font(.headline)
                            Text("Escala dinâmica ajustada ao período com área bicolor e média dos últimos 3 meses em linha pontilhada")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let hovered = hoveredPacePoint {
                            HStack(spacing: 8) {
                                Text(hovered.label)
                                    .font(.caption.bold())
                                Text(BRLFormatters.currency(hovered.cumulativeNet))
                                    .font(.caption.bold())
                                    .foregroundStyle(hovered.cumulativeNet >= 0 ? FinSenseTheme.emerald : FinSenseTheme.coral)
                                    .monospacedDigit()
                                if let avg = hovered.trailing3MonthAvgPace {
                                    Text("• Média 3M: \(BRLFormatters.currency(avg))")
                                        .font(.caption2)
                                        .foregroundStyle(FinSenseTheme.slateLight)
                                        .monospacedDigit()
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(FinSenseTheme.nestedSurface(for: colorScheme)))
                        }
                    }

                    if paceSeries.isEmpty {
                        Text("Sem movimentações diárias no intervalo selecionado.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 150)
                    } else {
                        let samples = paceSeries.map {
                            BalanceSparklineSample(
                                id: $0.id,
                                xValue: Double($0.dayIndex),
                                label: $0.label,
                                value: $0.cumulativeNet
                            )
                        }
                        let avgValues = paceSeries.compactMap(\.trailing3MonthAvgPace)
                        let allVals = samples.map(\.value) + avgValues
                        let minV = allVals.min() ?? 0
                        let maxV = allVals.max() ?? 100
                        let span = max(maxV - minV, 50.0)
                        let minDom = minV - span * 0.10
                        let maxDom = maxV + span * 0.10

                        Chart {
                            if minDom <= 0 && maxDom >= 0 {
                                RuleMark(y: .value("Zero", 0))
                                    .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.18) : Color.black.opacity(0.18))
                                    .lineStyle(StrokeStyle(lineWidth: 0.8, dash: [3, 3]))
                            }

                            ForEach(paceSeries) { pt in
                                if let avg = pt.trailing3MonthAvgPace {
                                    LineMark(
                                        x: .value("Dia", pt.dayIndex),
                                        y: .value("Média 3M", avg),
                                        series: .value("S", "avg3m")
                                    )
                                    .foregroundStyle(FinSenseTheme.slateLight.opacity(0.75))
                                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 4]))
                                }

                                AreaMark(
                                    x: .value("Dia", pt.dayIndex),
                                    yStart: .value("Base", minDom < 0 && maxDom > 0 ? 0.0 : minDom),
                                    yEnd: .value("Saldo", pt.cumulativeNet),
                                    series: .value("S", "paceArea")
                                )
                                .foregroundStyle(
                                    pt.cumulativeNet >= 0
                                        ? FinSenseTheme.emerald.opacity(0.20)
                                        : FinSenseTheme.coral.opacity(0.24)
                                )

                                LineMark(
                                    x: .value("Dia", pt.dayIndex),
                                    y: .value("Saldo", pt.cumulativeNet),
                                    series: .value("S", "paceLine")
                                )
                                .foregroundStyle(FinSenseTheme.cyan)
                                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                            }

                            if let hovered = hoveredPacePoint {
                                RuleMark(x: .value("HoverX", hovered.dayIndex))
                                    .foregroundStyle(Color.white.opacity(0.25))
                                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                PointMark(
                                    x: .value("HoverPtX", hovered.dayIndex),
                                    y: .value("HoverPtY", hovered.cumulativeNet)
                                )
                                .foregroundStyle(FinSenseTheme.cyan)
                                .symbolSize(38)
                            }
                        }
                        .chartYScale(domain: minDom...maxDom)
                        .chartXAxis(.hidden)
                        .chartYAxis(.hidden)
                        .chartLegend(.hidden)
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
                                                if let dayDouble: Double = proxy.value(atX: x) {
                                                    hoveredPacePoint = paceSeries.min(by: {
                                                        abs(Double($0.dayIndex) - dayDouble) < abs(Double($1.dayIndex) - dayDouble)
                                                    })
                                                    return
                                                }
                                            }
                                            hoveredPacePoint = nil
                                        case .ended:
                                            hoveredPacePoint = nil
                                        }
                                    }
                                    .onTapGesture { loc in
                                        if let frame = proxy.plotFrame {
                                            let x = loc.x - geometry[frame].origin.x
                                            if let dayDouble: Double = proxy.value(atX: x),
                                               let pt = paceSeries.min(by: { abs(Double($0.dayIndex) - dayDouble) < abs(Double($1.dayIndex) - dayDouble) }),
                                               !pt.transactions.isEmpty {
                                                onSelectDrillDown(
                                                    AnalyticsDrillDownPayload(
                                                        id: "pace_\(pt.id)",
                                                        title: "Movimentações • \(pt.label)",
                                                        subtitle: "Saldo acumulado no dia: \(BRLFormatters.currency(pt.cumulativeNet))",
                                                        transactions: pt.transactions,
                                                        totalAmountBRL: abs(pt.cumulativeNet)
                                                    )
                                                )
                                            }
                                        }
                                    }
                            }
                        }
                        .frame(height: 165)
                    }
                }
                .bentoCard(padding: 18)
            }
        }
    }
}

// MARK: - Aba 2: Categorias & Comportamento de Consumo

public struct AnalyticsCategoriesTabView: View {
    public let store: FinancialDataStore
    @Binding public var filter: AnalyticsFilterState
    public let range: (start: Date, end: Date, months: [Date])
    public let currentTxs: [FinancialTransaction]
    public let onSelectDrillDown: (AnalyticsDrillDownPayload) -> Void
    public let onClearFilters: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @State private var hoveredTrendMonth: String? = nil
    @State private var hoveredHeatmapDay: CalendarHeatmapDay? = nil

    public var body: some View {
        let trendPoints = MultidimensionalAnalyticsEngine.buildTop5CategoryTrend(
            months: range.months,
            transactions: currentTxs,
            filter: filter,
            store: store
        )
        let bulletItems = MultidimensionalAnalyticsEngine.buildBudgetVsActual(
            months: range.months,
            transactions: currentTxs,
            filter: filter,
            store: store
        )
        let heatmapDays = MultidimensionalAnalyticsEngine.buildCalendarHeatmap(
            range: (range.start, range.end),
            transactions: currentTxs,
            filter: filter,
            store: store
        )
        let paretoItems = MultidimensionalAnalyticsEngine.buildMerchantPareto(
            transactions: currentTxs,
            filter: filter,
            store: store
        )
        let axisColor = AnalyticsChartFormatting.axisLabelColor(for: colorScheme)
        let gridColor = AnalyticsChartFormatting.gridLineColor(for: colorScheme)

        if currentTxs.filter({ $0.type == .expense }).isEmpty {
            AnalyticsEmptyStateCard(
                icon: "square.grid.2x2",
                title: "Sem despesas para analisar categorias",
                message: "Nenhuma saída encontrada para os filtros aplicados.",
                actionTitle: filter.hasCustomNarrowingFilters ? "Limpar Filtros" : nil,
                action: filter.hasCustomNarrowingFilters ? onClearFilters : nil
            )
        } else {
            VStack(spacing: 16) {
                HStack(alignment: .top, spacing: 16) {
                    // 1. Tendência de Categorias no Tempo (Top 5)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Tendência das Top 5 Categorias")
                                    .font(.headline)
                                Text("Evolução mensal para detectar inflação pessoal ou redução de gastos")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if let hoveredMonth = hoveredTrendMonth {
                                Text(hoveredMonth)
                                    .font(.caption.bold())
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(FinSenseTheme.nestedSurface(for: colorScheme)))
                            }
                        }

                        if trendPoints.isEmpty {
                            Text("Sem dados mensais suficientes.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 200)
                        } else {
                            Chart(trendPoints) { pt in
                                LineMark(
                                    x: .value("Mês", pt.monthLabel),
                                    y: .value("Gasto", pt.amount),
                                    series: .value("Categoria", pt.categoryName)
                                )
                                .foregroundStyle(Color(hex: pt.colorHex))
                                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                .interpolationMethod(.catmullRom)

                                PointMark(
                                    x: .value("Mês", pt.monthLabel),
                                    y: .value("Gasto", pt.amount)
                                )
                                .foregroundStyle(Color(hex: pt.colorHex))
                                .symbolSize(24)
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
                                                    hoveredTrendMonth = proxy.value(atX: x)
                                                }
                                            case .ended:
                                                hoveredTrendMonth = nil
                                            }
                                        }
                                }
                            }
                            .frame(height: 225)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .bentoCard(padding: 18)

                    // 2. Orçado vs Realizado (Bullet Chart)
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Orçado vs. Realizado (Bullet Chart)")
                                .font(.headline)
                            Text("Compara teto acumulado no período vs. gasto efetivo (clique para detalhar)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        if bulletItems.isEmpty {
                            Text("Nenhum teto de categoria configurado nos meses filtrados.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, minHeight: 225)
                        } else {
                            ScrollView {
                                VStack(spacing: 10) {
                                    ForEach(bulletItems) { item in
                                        let maxScale = max(item.budgeted, item.actual, 1.0)
                                        let budgetRatio = min(item.budgeted / maxScale, 1.0)
                                        let actualRatio = min(item.actual / maxScale, 1.0)
                                        let barColor = item.isOverrun ? FinSenseTheme.coral : FinSenseTheme.emerald

                                        Button {
                                            onSelectDrillDown(
                                                AnalyticsDrillDownPayload(
                                                    id: "bullet_\(item.id.uuidString)",
                                                    title: "Orçado vs Real • \(item.categoryName)",
                                                    subtitle: "Orçado: \(BRLFormatters.currency(item.budgeted)) • Realizado: \(BRLFormatters.currency(item.actual))",
                                                    transactions: item.transactions,
                                                    totalAmountBRL: item.actual
                                                )
                                            )
                                        } label: {
                                            VStack(alignment: .leading, spacing: 5) {
                                                HStack {
                                                    Text(item.categoryName)
                                                        .font(.caption.weight(.semibold))
                                                        .foregroundStyle(.primary)
                                                    Spacer()
                                                    Text("\(BRLFormatters.currency(item.actual)) / \(BRLFormatters.currency(item.budgeted))")
                                                        .font(.caption2.bold())
                                                        .foregroundStyle(barColor)
                                                        .monospacedDigit()
                                                }

                                                GeometryReader { geo in
                                                    ZStack(alignment: .leading) {
                                                        Capsule()
                                                            .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.06))
                                                            .frame(height: 8)
                                                        Capsule()
                                                            .fill(FinSenseTheme.slateLight.opacity(0.30))
                                                            .frame(width: geo.size.width * budgetRatio, height: 8)
                                                        Capsule()
                                                            .fill(barColor)
                                                            .frame(width: max(4, geo.size.width * actualRatio), height: 5)
                                                    }
                                                }
                                                .frame(height: 8)
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 8)
                                            .background(RoundedRectangle(cornerRadius: 9).fill(FinSenseTheme.nestedSurface(for: colorScheme)))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .frame(maxHeight: 225)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .bentoCard(padding: 18)
                }

                HStack(alignment: .top, spacing: 16) {
                    // 3. Mapa de Calor de Calendário (Heatmap GitHub)
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mapa de Calor Diário (Heatmap)")
                                    .font(.headline)
                                Text("Intensidade de despesas por dia (clique em qualquer célula para inspecionar)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("Só Variáveis/Cartão", isOn: $filter.heatmapVariableOnly)
                                .toggleStyle(.checkbox)
                                .font(.caption)
                        }

                        if let hd = hoveredHeatmapDay {
                            HStack(spacing: 8) {
                                Text(hd.label).font(.caption.bold())
                                Text("• \(BRLFormatters.currency(hd.amount))").font(.caption.bold()).foregroundStyle(FinSenseTheme.coral).monospacedDigit()
                                Text("• \(hd.count) lançamento(s)").font(.caption).foregroundStyle(.secondary)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 8).fill(FinSenseTheme.nestedSurface(for: colorScheme)))
                        }

                        let rows = Array(repeating: GridItem(.fixed(18), spacing: 5), count: 7)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHGrid(rows: rows, spacing: 5) {
                                ForEach(heatmapDays) { day in
                                    Button {
                                        if !day.transactions.isEmpty {
                                            onSelectDrillDown(
                                                AnalyticsDrillDownPayload(
                                                    id: "hm_\(day.id)",
                                                    title: "Gastos em \(day.label)",
                                                    subtitle: "\(day.count) lançamento(s) no dia",
                                                    transactions: day.transactions,
                                                    totalAmountBRL: day.amount
                                                )
                                            )
                                        }
                                    } label: {
                                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                                            .fill(heatmapCellColor(level: day.intensityLevel))
                                            .frame(width: 18, height: 18)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                    .strokeBorder(
                                                        hoveredHeatmapDay?.id == day.id ? Color.white.opacity(0.6) : Color.white.opacity(0.06),
                                                        lineWidth: hoveredHeatmapDay?.id == day.id ? 1 : 0.5
                                                    )
                                            )
                                    }
                                    .buttonStyle(.plain)
                                    .onHover { hovering in
                                        hoveredHeatmapDay = hovering ? day : (hoveredHeatmapDay?.id == day.id ? nil : hoveredHeatmapDay)
                                    }
                                    .help("\(day.label): \(BRLFormatters.currency(day.amount)) (\(day.count)x)")
                                }
                            }
                            .padding(.vertical, 4)
                        }

                        HStack(spacing: 6) {
                            Text("Menor").font(.caption2).foregroundStyle(.secondary)
                            ForEach(0..<5, id: \.self) { lvl in
                                RoundedRectangle(cornerRadius: 3).fill(heatmapCellColor(level: lvl)).frame(width: 12, height: 12)
                            }
                            Text("Maior").font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .bentoCard(padding: 18)

                    // 4. Pareto de Estabelecimentos / Descrições (Top 10)
                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Pareto de Estabelecimentos (Top 10)")
                                .font(.headline)
                            Text("Maiores destinos do seu dinheiro com frequência e ticket médio")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        VStack(spacing: 7) {
                            ForEach(Array(paretoItems.enumerated()), id: \.element.id) { idx, item in
                                Button {
                                    onSelectDrillDown(
                                        AnalyticsDrillDownPayload(
                                            id: "pareto_\(item.id)",
                                            title: item.name,
                                            subtitle: "\(item.count)x • Ticket médio \(BRLFormatters.currency(item.averageTicket))",
                                            transactions: item.transactions,
                                            totalAmountBRL: item.totalAmount
                                        )
                                    )
                                } label: {
                                    HStack(spacing: 10) {
                                        Text("#\(idx + 1)")
                                            .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                            .foregroundStyle(axisColor)
                                            .frame(width: 24, alignment: .leading)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.name)
                                                .font(.caption.weight(.semibold))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)
                                            Text("\(item.count)x • Ticket: \(BRLFormatters.currency(item.averageTicket))")
                                                .font(.system(size: 10))
                                                .foregroundStyle(axisColor)
                                        }

                                        Spacer()

                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text(BRLFormatters.currency(item.totalAmount))
                                                .font(.caption.bold())
                                                .foregroundStyle(.primary)
                                                .monospacedDigit()
                                            Text(String(format: "%.1f%%", item.sharePercent))
                                                .font(.system(size: 10))
                                                .foregroundStyle(FinSenseTheme.cyan)
                                                .monospacedDigit()
                                        }
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(FinSenseTheme.nestedSurface(for: colorScheme)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .bentoCard(padding: 18)
                }
            }
        }
    }

    private func heatmapCellColor(level: Int) -> Color {
        switch level {
        case 0: return colorScheme == .dark ? Color(hex: "#18181B") : Color.black.opacity(0.05)
        case 1: return FinSenseTheme.indigo.opacity(0.32)
        case 2: return FinSenseTheme.indigo.opacity(0.62)
        case 3: return FinSenseTheme.amber.opacity(0.75)
        default: return FinSenseTheme.coral.opacity(0.90)
        }
    }
}

public struct AnalyticsEmptyStateCard: View {
    public let icon: String
    public let title: String
    public let message: String
    public var actionTitle: String? = nil
    public var action: (() -> Void)? = nil

    public var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 36))
                .foregroundStyle(.secondary.opacity(0.75))
            Text(title)
                .font(.headline)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(BentoGlassButtonStyle(tint: FinSenseTheme.indigo))
            }
        }
        .frame(maxWidth: .infinity, minHeight: 240)
        .bentoCard(padding: 24)
    }
}
