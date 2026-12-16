import Foundation

// MARK: - Modelos Determinísticos do Simulador "Posso Comprar Isso?"

public enum AffordabilityPaymentMethod: String, Codable, CaseIterable, Hashable, Sendable {
    case auto = "auto"
    case cash = "cash"
    case creditCard = "creditCard"
    case financing = "financing"

    public var displayTitle: String {
        switch self {
        case .auto: return "Automático"
        case .cash: return "À Vista"
        case .creditCard: return "Cartão de Crédito"
        case .financing: return "Financiamento"
        }
    }
}

public enum AffordabilityVerdict: String, Codable, Hashable, Sendable {
    case approved = "approved"
    case approvedWithCaution = "approvedWithCaution"
    case notRecommended = "notRecommended"

    public var badgeTitle: String {
        switch self {
        case .approved: return "Aprovado"
        case .approvedWithCaution: return "Com Ressalvas"
        case .notRecommended: return "Não Recomendado"
        }
    }
}

public struct AffordabilityQuery: Codable, Hashable, Sendable {
    public var itemName: String
    public var amount: Decimal
    public var preferredMethod: AffordabilityPaymentMethod
    public var installments: Int?
    public var targetDate: Date
    public var categoryId: UUID?
    public var productURL: URL?
    public var monthlyInterestRatePercent: Decimal?

    public init(
        itemName: String,
        amount: Decimal,
        preferredMethod: AffordabilityPaymentMethod = .auto,
        installments: Int? = nil,
        targetDate: Date = Date(),
        categoryId: UUID? = nil,
        productURL: URL? = nil,
        monthlyInterestRatePercent: Decimal? = nil
    ) {
        self.itemName = itemName
        self.amount = amount
        self.preferredMethod = preferredMethod
        self.installments = installments
        self.targetDate = targetDate
        self.categoryId = categoryId
        self.productURL = productURL
        self.monthlyInterestRatePercent = monthlyInterestRatePercent
    }
}

public struct AffordabilityCashOption: Codable, Hashable, Sendable {
    public let isViableOnTargetDate: Bool
    public let triggersIntraMonthDeficit: Bool
    public let minimumBalanceAfterPurchase: Decimal
    public let projectedClosingBalanceAfterPurchase: Decimal
    public let projectedClosingWithProvisionsAfterPurchase: Decimal
    public let nextSafeDate: Date?
    public let recommendedAccountId: UUID?
    public let recommendedAccountName: String?
    public let summaryNote: String

    public init(
        isViableOnTargetDate: Bool,
        triggersIntraMonthDeficit: Bool,
        minimumBalanceAfterPurchase: Decimal,
        projectedClosingBalanceAfterPurchase: Decimal,
        projectedClosingWithProvisionsAfterPurchase: Decimal,
        nextSafeDate: Date?,
        recommendedAccountId: UUID?,
        recommendedAccountName: String?,
        summaryNote: String
    ) {
        self.isViableOnTargetDate = isViableOnTargetDate
        self.triggersIntraMonthDeficit = triggersIntraMonthDeficit
        self.minimumBalanceAfterPurchase = minimumBalanceAfterPurchase
        self.projectedClosingBalanceAfterPurchase = projectedClosingBalanceAfterPurchase
        self.projectedClosingWithProvisionsAfterPurchase = projectedClosingWithProvisionsAfterPurchase
        self.nextSafeDate = nextSafeDate
        self.recommendedAccountId = recommendedAccountId
        self.recommendedAccountName = recommendedAccountName
        self.summaryNote = summaryNote
    }
}

public struct AffordabilityCreditCardCandidate: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID { cardId }
    public let cardId: UUID
    public let cardName: String
    public let availableLimit: Decimal
    public let totalLimit: Decimal
    public let bestPurchaseDay: Int
    public let closingDay: Int
    public let dueDay: Int
    public let firstInvoiceYearMonthKey: Int
    public let firstInvoiceLabel: String
    public let firstDueDate: Date
    public let fitsLimit: Bool
    public let isOnOrAfterBestDay: Bool

    public init(
        cardId: UUID,
        cardName: String,
        availableLimit: Decimal,
        totalLimit: Decimal,
        bestPurchaseDay: Int,
        closingDay: Int,
        dueDay: Int,
        firstInvoiceYearMonthKey: Int,
        firstInvoiceLabel: String,
        firstDueDate: Date,
        fitsLimit: Bool,
        isOnOrAfterBestDay: Bool
    ) {
        self.cardId = cardId
        self.cardName = cardName
        self.availableLimit = availableLimit
        self.totalLimit = totalLimit
        self.bestPurchaseDay = bestPurchaseDay
        self.closingDay = closingDay
        self.dueDay = dueDay
        self.firstInvoiceYearMonthKey = firstInvoiceYearMonthKey
        self.firstInvoiceLabel = firstInvoiceLabel
        self.firstDueDate = firstDueDate
        self.fitsLimit = fitsLimit
        self.isOnOrAfterBestDay = isOnOrAfterBestDay
    }
}

public struct AffordabilityCreditCardOption: Codable, Hashable, Sendable {
    public let isViable: Bool
    public let recommendedCard: AffordabilityCreditCardCandidate?
    public let allEvaluatedCards: [AffordabilityCreditCardCandidate]
    public let requestedInstallments: Int?
    public let recommendedInstallments: Int
    public let firstInstallmentAmount: Decimal
    public let regularInstallmentAmount: Decimal
    public let compromisedFutureMonths: [String]
    public let summaryNote: String

    public init(
        isViable: Bool,
        recommendedCard: AffordabilityCreditCardCandidate?,
        allEvaluatedCards: [AffordabilityCreditCardCandidate],
        requestedInstallments: Int?,
        recommendedInstallments: Int,
        firstInstallmentAmount: Decimal,
        regularInstallmentAmount: Decimal,
        compromisedFutureMonths: [String],
        summaryNote: String
    ) {
        self.isViable = isViable
        self.recommendedCard = recommendedCard
        self.allEvaluatedCards = allEvaluatedCards
        self.requestedInstallments = requestedInstallments
        self.recommendedInstallments = recommendedInstallments
        self.firstInstallmentAmount = firstInstallmentAmount
        self.regularInstallmentAmount = regularInstallmentAmount
        self.compromisedFutureMonths = compromisedFutureMonths
        self.summaryNote = summaryNote
    }
}

public struct AffordabilityFinancingOption: Codable, Hashable, Sendable {
    public let isViable: Bool
    public let termMonths: Int
    public let monthlyInterestRatePercent: Decimal
    public let estimatedMonthlyInstallment: Decimal
    public let totalPaidAmount: Decimal
    public let totalInterestAmount: Decimal
    public let currentDTIPercent: Decimal
    public let projectedDTIPercent: Decimal
    public let monthlyFreeMarginBefore: Decimal
    public let monthlyFreeMarginAfter: Decimal
    public let summaryNote: String

    public init(
        isViable: Bool,
        termMonths: Int,
        monthlyInterestRatePercent: Decimal,
        estimatedMonthlyInstallment: Decimal,
        totalPaidAmount: Decimal,
        totalInterestAmount: Decimal,
        currentDTIPercent: Decimal,
        projectedDTIPercent: Decimal,
        monthlyFreeMarginBefore: Decimal,
        monthlyFreeMarginAfter: Decimal,
        summaryNote: String
    ) {
        self.isViable = isViable
        self.termMonths = termMonths
        self.monthlyInterestRatePercent = monthlyInterestRatePercent
        self.estimatedMonthlyInstallment = estimatedMonthlyInstallment
        self.totalPaidAmount = totalPaidAmount
        self.totalInterestAmount = totalInterestAmount
        self.currentDTIPercent = currentDTIPercent
        self.projectedDTIPercent = projectedDTIPercent
        self.monthlyFreeMarginBefore = monthlyFreeMarginBefore
        self.monthlyFreeMarginAfter = monthlyFreeMarginAfter
        self.summaryNote = summaryNote
    }
}

public struct AffordabilityBudgetImpact: Codable, Hashable, Sendable, Identifiable {
    public var id: String { "\(kind)_\(name)" }
    public let kind: String
    public let name: String
    public let limitAmount: Decimal
    public let currentSpentAmount: Decimal
    public let projectedSpentAmount: Decimal
    public let overrunAmount: Decimal
    public let formattedMessage: String

    public init(
        kind: String,
        name: String,
        limitAmount: Decimal,
        currentSpentAmount: Decimal,
        projectedSpentAmount: Decimal,
        overrunAmount: Decimal,
        formattedMessage: String
    ) {
        self.kind = kind
        self.name = name
        self.limitAmount = limitAmount
        self.currentSpentAmount = currentSpentAmount
        self.projectedSpentAmount = projectedSpentAmount
        self.overrunAmount = overrunAmount
        self.formattedMessage = formattedMessage
    }
}

public struct AffordabilityReport: Codable, Hashable, Sendable {
    public let query: AffordabilityQuery
    public let resolvedCategoryId: UUID
    public let resolvedCategoryName: String
    public let verdict: AffordabilityVerdict
    public let headline: String
    public let recommendedActionSummary: String
    public let cashOption: AffordabilityCashOption
    public let creditCardOption: AffordabilityCreditCardOption
    public let financingOption: AffordabilityFinancingOption?
    public let budgetImpacts: [AffordabilityBudgetImpact]
    public let rejectionReasons: [String]
    public let cautionNotes: [String]

    public init(
        query: AffordabilityQuery,
        resolvedCategoryId: UUID,
        resolvedCategoryName: String,
        verdict: AffordabilityVerdict,
        headline: String,
        recommendedActionSummary: String,
        cashOption: AffordabilityCashOption,
        creditCardOption: AffordabilityCreditCardOption,
        financingOption: AffordabilityFinancingOption?,
        budgetImpacts: [AffordabilityBudgetImpact],
        rejectionReasons: [String],
        cautionNotes: [String]
    ) {
        self.query = query
        self.resolvedCategoryId = resolvedCategoryId
        self.resolvedCategoryName = resolvedCategoryName
        self.verdict = verdict
        self.headline = headline
        self.recommendedActionSummary = recommendedActionSummary
        self.cashOption = cashOption
        self.creditCardOption = creditCardOption
        self.financingOption = financingOption
        self.budgetImpacts = budgetImpacts
        self.rejectionReasons = rejectionReasons
        self.cautionNotes = cautionNotes
    }
}

// MARK: - Motor Determinístico Read-Only de Viabilidade Financeira

@MainActor
public enum AffordabilityEngine {

    // MARK: - Utilitários Decimal Exatos (Centavos)

    public static func toDecimal(_ value: Double) -> Decimal {
        guard value.isFinite else { return .zero }
        let cents = Int((value * 100.0).rounded())
        return Decimal(cents) / Decimal(100)
    }

    public static func toDouble(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    public static func roundCents(_ value: Decimal) -> Decimal {
        var input = value
        var output = Decimal.zero
        NSDecimalRound(&output, &input, 2, .plain)
        return output
    }

    public static func formatBRL(_ value: Decimal) -> String {
        BRLFormatters.currency(toDouble(roundCents(value)))
    }

    /// Divide `total` em `count` parcelas exatas em `Decimal`, absorvendo centavos residuais na 1ª parcela.
    public static func splitInstallmentsDecimal(total: Decimal, count: Int) -> [Decimal] {
        let cleanCount = max(1, count)
        let absTotal = total < .zero ? -total : total
        let totalCents = Int((toDouble(absTotal) * 100.0).rounded())
        let baseCents = totalCents / cleanCount
        let remainderCents = totalCents % cleanCount

        var parts: [Decimal] = []
        parts.reserveCapacity(cleanCount)
        for index in 0..<cleanCount {
            let cents = index == 0 ? (baseCents + remainderCents) : baseCents
            parts.append(Decimal(cents) / Decimal(100))
        }
        return parts
    }

    /// Calcula a parcela mensal na Tabela PRICE usando aritmética determinística arredondada em centavos.
    public static func calculatePriceInstallment(
        principal: Decimal,
        monthlyRatePercent: Decimal,
        termMonths: Int
    ) -> Decimal {
        let n = max(1, termMonths)
        let pv = max(.zero, principal)
        guard pv > .zero else { return .zero }

        let rDouble = toDouble(monthlyRatePercent) / 100.0
        if rDouble <= 0.000_000_1 {
            return roundCents(pv / Decimal(n))
        }
        let factor = pow(1.0 + rDouble, Double(n))
        guard factor > 1.0 else {
            return roundCents(pv / Decimal(n))
        }
        let pmtDouble = toDouble(pv) * (rDouble * factor) / (factor - 1.0)
        return toDecimal(pmtDouble)
    }

    // MARK: - Avaliação Completa Read-Only

    public static func evaluate(
        query: AffordabilityQuery,
        store: FinancialDataStore,
        referenceNow: Date? = nil
    ) -> AffordabilityReport {
        let now = referenceNow ?? store.effectiveCurrentDate
        let cleanAmount = roundCents(query.amount < .zero ? -query.amount : query.amount)

        let resolvedCategoryId = resolveExpenseCategoryId(for: query, store: store)
        let resolvedCategoryName = store.category(for: resolvedCategoryId)?.name ?? "Outras Despesas"

        var normalizedQuery = query
        normalizedQuery.amount = cleanAmount
        normalizedQuery.categoryId = resolvedCategoryId

        // 1. Simulação À Vista (Caixa + Vale Intramês + Próxima Data Segura)
        let cashOption = simulateCashOption(
            query: normalizedQuery,
            resolvedCategoryId: resolvedCategoryId,
            store: store,
            referenceNow: now
        )

        // 2. Simulação no Cartão de Crédito (Limites, Melhor Ciclo e Cascata 1x..24x)
        let creditCardOption = simulateCreditCardOption(
            query: normalizedQuery,
            store: store,
            referenceNow: now
        )

        // 3. Simulação de Financiamento (PRICE + DTI + Margem Livre)
        let shouldSimulateFinancing: Bool = {
            if normalizedQuery.preferredMethod == .financing { return true }
            if let inst = normalizedQuery.installments, inst > 24 { return true }
            if normalizedQuery.preferredMethod == .auto && cleanAmount >= Decimal(10_000) && !cashOption.isViableOnTargetDate && !creditCardOption.isViable {
                return true
            }
            return false
        }()

        let financingOption: AffordabilityFinancingOption? = shouldSimulateFinancing
            ? simulateFinancingOption(query: normalizedQuery, store: store, referenceNow: now)
            : nil

        // 4. Impacto em Orçamentos (Tetos de Categoria, Cotas e Sobra Planejada)
        let effectiveCompetenceAmountForBudget: Decimal = {
            switch normalizedQuery.preferredMethod {
            case .cash:
                return cleanAmount
            case .creditCard:
                return creditCardOption.firstInstallmentAmount
            case .financing:
                return financingOption?.estimatedMonthlyInstallment ?? cleanAmount
            case .auto:
                if cashOption.isViableOnTargetDate {
                    return cleanAmount
                } else if creditCardOption.isViable {
                    return creditCardOption.firstInstallmentAmount
                } else if let fin = financingOption {
                    return fin.estimatedMonthlyInstallment
                }
                return cleanAmount
            }
        }()

        let budgetImpacts = evaluateBudgetImpacts(
            query: normalizedQuery,
            competenceExpenseAmount: effectiveCompetenceAmountForBudget,
            resolvedCategoryId: resolvedCategoryId,
            store: store,
            referenceNow: now
        )

        // 5. Consolidação Determinística do Veredito Geral, Motivos e Recomendações
        let decision = synthesizeDecision(
            query: normalizedQuery,
            cashOption: cashOption,
            creditCardOption: creditCardOption,
            financingOption: financingOption,
            budgetImpacts: budgetImpacts,
            store: store
        )

        return AffordabilityReport(
            query: normalizedQuery,
            resolvedCategoryId: resolvedCategoryId,
            resolvedCategoryName: resolvedCategoryName,
            verdict: decision.verdict,
            headline: decision.headline,
            recommendedActionSummary: decision.recommendedSummary,
            cashOption: cashOption,
            creditCardOption: creditCardOption,
            financingOption: financingOption,
            budgetImpacts: budgetImpacts,
            rejectionReasons: decision.rejectionReasons,
            cautionNotes: decision.cautionNotes
        )
    }

    // MARK: - 1. Simulação À Vista (Read-Only)

    private static func simulateCashOption(
        query: AffordabilityQuery,
        resolvedCategoryId: UUID,
        store: FinancialDataStore,
        referenceNow: Date
    ) -> AffordabilityCashOption {
        let cal = store.calendar
        let amountDouble = toDouble(query.amount)

        // Escolhe a conta com maior saldo atual (ou primeira disponível)
        let bestAccount: BankAccount? = store.accounts.max { a, b in
            store.currentBalance(forAccount: a.id) < store.currentBalance(forAccount: b.id)
        } ?? store.accounts.first
        let fallbackAccountId = bestAccount?.id ?? UUID()

        let evalOnTarget = runReadOnlyIntraMonthCheck(
            purchaseDate: query.targetDate,
            amountDouble: amountDouble,
            categoryId: resolvedCategoryId,
            accountId: fallbackAccountId,
            store: store,
            referenceNow: referenceNow
        )

        let triggersDeficit = evalOnTarget.analysis.alertLevel == .confirmedDeficit || evalOnTarget.analysis.minimumBalance < -0.005
        let breaksClosingWithProvisions = evalOnTarget.analysis.closingBalanceWithProvisions < -0.005
        let breaksNextMonthOpening = !evalOnTarget.subsequentMonthStaysHealthy
        let isViableNow = !triggersDeficit && !breaksClosingWithProvisions && !breaksNextMonthOpening

        var foundSafeDate: Date? = nil
        if !isViableNow {
            let startDay = cal.startOfDay(for: query.targetDate)
            for offset in 1...90 {
                guard let candidateDay = cal.date(byAdding: .day, value: offset, to: startDay),
                      let candidateNoon = cal.date(bySettingHour: 12, minute: 0, second: 0, of: candidateDay) else {
                    continue
                }
                let check = runReadOnlyIntraMonthCheck(
                    purchaseDate: candidateNoon,
                    amountDouble: amountDouble,
                    categoryId: resolvedCategoryId,
                    accountId: fallbackAccountId,
                    store: store,
                    referenceNow: referenceNow
                )
                let noDeficit = check.analysis.alertLevel == .none && check.analysis.minimumBalance >= -0.005
                let healthyWithProvisions = check.analysis.closingBalanceWithProvisions >= -0.005
                if noDeficit && healthyWithProvisions && check.subsequentMonthStaysHealthy {
                    foundSafeDate = candidateNoon
                    break
                }
            }
        }

        let minBalDec = toDecimal(evalOnTarget.analysis.minimumBalance)
        let closeBalDec = toDecimal(evalOnTarget.analysis.closingBalance)
        let closeProvDec = toDecimal(evalOnTarget.analysis.closingBalanceWithProvisions)

        let note: String = {
            if isViableNow {
                return "À vista em \(BRLFormatters.shortDate(query.targetDate)) mantém o caixa positivo (mínimo de \(formatBRL(minBalDec)) e fechamento projetado c/ provisões de \(formatBRL(closeProvDec)))."
            } else if let safe = foundSafeDate {
                let deficitInfo = triggersDeficit
                    ? "geraria Vale Intramês (mínimo de \(formatBRL(minBalDec)))"
                    : "deixaria o fechamento c/ provisões em \(formatBRL(closeProvDec))"
                return "Comprar em \(BRLFormatters.shortDate(query.targetDate)) \(deficitInfo). Próxima data segura à vista: \(BRLFormatters.shortDate(safe))."
            } else {
                return "Compra à vista de \(formatBRL(query.amount)) compromete o caixa (\(formatBRL(minBalDec))) sem janela segura nos próximos 90 dias."
            }
        }()

        return AffordabilityCashOption(
            isViableOnTargetDate: isViableNow,
            triggersIntraMonthDeficit: triggersDeficit,
            minimumBalanceAfterPurchase: minBalDec,
            projectedClosingBalanceAfterPurchase: closeBalDec,
            projectedClosingWithProvisionsAfterPurchase: closeProvDec,
            nextSafeDate: foundSafeDate,
            recommendedAccountId: bestAccount?.id,
            recommendedAccountName: bestAccount?.name,
            summaryNote: note
        )
    }

    private static func runReadOnlyIntraMonthCheck(
        purchaseDate: Date,
        amountDouble: Double,
        categoryId: UUID,
        accountId: UUID,
        store: FinancialDataStore,
        referenceNow: Date
    ) -> (analysis: IntraMonthCashFlowAnalysis, subsequentMonthStaysHealthy: Bool) {
        let cal = store.calendar
        let monthStart = store.startOfMonth(for: purchaseDate)
        let isClosed = store.isMonthPriorToCurrent(monthStart, referenceNow: referenceNow)
        let prevMonthEnd = cal.date(byAdding: .second, value: -1, to: monthStart) ?? monthStart

        let openingBalance = store.accumulatedConsolidatedBalance(
            throughMonth: prevMonthEnd,
            includeProjectedUnpaid: !isClosed
        )

        let baseRemainingProvisions = isClosed ? 0.0 : store.totalRemainingProvision(for: monthStart, referenceNow: referenceNow)
        let categoryRemainingAbsorbed: Double = {
            guard !isClosed else { return 0.0 }
            let env = store.provisionEnvelopes(for: monthStart).first(where: { $0.category.id == categoryId })
            guard let env, env.remainingProvision > 0 else { return 0.0 }
            return min(env.remainingProvision, amountDouble)
        }()
        let adjustedRemainingProvisions = max(0.0, baseRemainingProvisions - categoryRemainingAbsorbed)

        let syntheticTx = FinancialTransaction(
            name: "[Simulação Read-Only]",
            amount: amountDouble,
            date: purchaseDate,
            type: .expense,
            isPaid: purchaseDate <= referenceNow,
            categoryId: categoryId,
            accountId: accountId
        )

        var simulatedMonthTxs = store.transactionsForMonth(monthStart)
        simulatedMonthTxs.append(syntheticTx)

        let analysis = IntraMonthCashFlowEngine.analyze(
            monthReference: monthStart,
            openingBalance: openingBalance,
            currentMonthRemainingProvisions: adjustedRemainingProvisions,
            monthTransactions: simulatedMonthTxs,
            isClosedMonth: isClosed,
            referenceNow: referenceNow,
            calendar: cal,
            isVisible: { tx in
                if tx.id == syntheticTx.id { return true }
                return store.isTransactionVisibleInCurrentScenario(tx)
            },
            effectiveSignedAmount: { tx in
                if tx.id == syntheticTx.id { return -abs(amountDouble) }
                return store.effectiveSignedTransactionAmountInBRL(for: tx)
            }
        )

        // Verifica também se o mês imediatamente seguinte não herda saldo negativo com as provisões
        var nextMonthHealthy = true
        if let nextMonthStart = cal.date(byAdding: .month, value: 1, to: monthStart) {
            let nextBaseAnalysis = store.buildIntraMonthCashFlowAnalysis(for: nextMonthStart, referenceNow: referenceNow)
            let shiftedMin = nextBaseAnalysis.minimumBalance - amountDouble
            let shiftedClosing = nextBaseAnalysis.closingBalanceWithProvisions - amountDouble
            // Só reprova se o mês seguinte já tinha movimentações reais que dependiam desse saldo e ficaria negativo
            if nextBaseAnalysis.minimumBalance >= -0.005 && (shiftedMin < -0.005 || shiftedClosing < -0.005) {
                nextMonthHealthy = false
            }
        }

        return (analysis, nextMonthHealthy)
    }

    // MARK: - 2. Simulação no Cartão de Crédito (Read-Only)

    private static func simulateCreditCardOption(
        query: AffordabilityQuery,
        store: FinancialDataStore,
        referenceNow: Date
    ) -> AffordabilityCreditCardOption {
        let cal = store.calendar
        guard !store.creditCards.isEmpty else {
            return AffordabilityCreditCardOption(
                isViable: false,
                recommendedCard: nil,
                allEvaluatedCards: [],
                requestedInstallments: query.installments,
                recommendedInstallments: max(1, min(24, query.installments ?? 1)),
                firstInstallmentAmount: query.amount,
                regularInstallmentAmount: query.amount,
                compromisedFutureMonths: [],
                summaryNote: "Nenhum cartão de crédito cadastrado na base."
            )
        }

        let purchaseDay = cal.component(.day, from: query.targetDate)
        let eligibleCards = store.creditCards.filter { !$0.isArchived }
        let candidates: [AffordabilityCreditCardCandidate] = eligibleCards.map { card in
            let avail = toDecimal(store.availableLimit(for: card.id))
            let total = toDecimal(card.totalLimit)
            let alloc = CreditCardEngine.allocateInvoice(forPurchaseDate: query.targetDate, card: card, calendar: cal)
            let label = CreditCardEngine.shortInvoiceLabel(year: alloc.year, month: alloc.month, calendar: cal)
            let fits = avail >= query.amount
            let onOrAfterBest: Bool = {
                if card.bestPurchaseDay > card.closingDay {
                    return purchaseDay >= card.bestPurchaseDay
                } else if card.bestPurchaseDay == card.closingDay {
                    return purchaseDay >= card.closingDay
                } else {
                    return purchaseDay > card.closingDay || purchaseDay >= card.bestPurchaseDay
                }
            }()
            return AffordabilityCreditCardCandidate(
                cardId: card.id,
                cardName: card.name,
                availableLimit: avail,
                totalLimit: total,
                bestPurchaseDay: card.bestPurchaseDay,
                closingDay: card.closingDay,
                dueDay: card.dueDay,
                firstInvoiceYearMonthKey: alloc.yearMonthKey,
                firstInvoiceLabel: label,
                firstDueDate: alloc.dueDate,
                fitsLimit: fits,
                isOnOrAfterBestDay: onOrAfterBest
            )
        }

        let viableCards = candidates.filter(\.fitsLimit).sorted { a, b in
            if a.firstDueDate != b.firstDueDate {
                return a.firstDueDate > b.firstDueDate
            }
            return a.availableLimit > b.availableLimit
        }

        guard let bestCardCandidate = viableCards.first ?? candidates.max(by: { $0.availableLimit < $1.availableLimit }),
              let cardModel = store.creditCard(for: bestCardCandidate.cardId) else {
            return AffordabilityCreditCardOption(
                isViable: false,
                recommendedCard: nil,
                allEvaluatedCards: candidates,
                requestedInstallments: query.installments,
                recommendedInstallments: 1,
                firstInstallmentAmount: query.amount,
                regularInstallmentAmount: query.amount,
                compromisedFutureMonths: [],
                summaryNote: "Não foi possível avaliar cartões."
            )
        }

        let clampedRequested: Int? = query.installments.map { max(1, min(24, $0)) }
        guard bestCardCandidate.fitsLimit else {
            let reqCount = clampedRequested ?? 1
            let split = splitInstallmentsDecimal(total: query.amount, count: reqCount)
            return AffordabilityCreditCardOption(
                isViable: false,
                recommendedCard: bestCardCandidate,
                allEvaluatedCards: candidates,
                requestedInstallments: clampedRequested,
                recommendedInstallments: reqCount,
                firstInstallmentAmount: split.first ?? query.amount,
                regularInstallmentAmount: split.last ?? query.amount,
                compromisedFutureMonths: [],
                summaryNote: "Limite insuficiente nos cartões ativos (maior disponível: \(bestCardCandidate.cardName) com \(formatBRL(bestCardCandidate.availableLimit)) vs. \(formatBRL(query.amount)))."
            )
        }

        // Calcula sobra mensal de referência para meses futuros sem lançamentos explícitos
        let baselineMonthlySurplus = computeBaselineMonthlySurplus(store: store, referenceDate: query.targetDate)

        func compromisedMonths(forInstallments count: Int) -> [String] {
            let parts = splitInstallmentsDecimal(total: query.amount, count: count)
            let startAlloc = CreditCardEngine.allocateInvoice(forPurchaseDate: query.targetDate, card: cardModel, calendar: cal)
            var badMonths: [String] = []
            var cumulativePaidBeforeDueMonth = 0.0

            for idx in 0..<count {
                let partDec = parts[idx]
                let partDouble = toDouble(partDec)
                let ym = CreditCardEngine.addMonths(idx, toYear: startAlloc.year, month: startAlloc.month)
                let dates = CreditCardEngine.closingAndDueDates(forInvoiceYear: ym.year, month: ym.month, card: cardModel, calendar: cal)
                let dueMonthStart = store.startOfMonth(for: dates.dueDate)
                let kpi = store.buildUnifiedFinancialKPISummary(referenceDate: dueMonthStart, isAnnual: false)

                // Saldo bancário projetado após consumir orçamentos e parcelas anteriores já vencidas
                let projectedCashBuffer = kpi.balanceIfAllBudgetsConsumed - cumulativePaidBeforeDueMonth - partDouble

                // Sobra planejada mensal daquele ciclo de vencimento
                let existingUnpaidInvoicesInDueMonth = unpaidInvoicesTotalDueInMonth(ymKey: ym.yearMonthKey, store: store)
                let monthSurplusCapacity: Double = {
                    if kpi.projectedIncome > 0.01 || kpi.recordedExpense > 0.01 {
                        // Se as faturas de cartão ainda não estão lançadas como pagamento agendado em transações, desconta faturas abertas do mês
                        let hasScheduledInvoicePayment = store.transactionsForMonth(dueMonthStart).contains { $0.isCreditCardInvoicePayment }
                        let invoiceDeduction = hasScheduledInvoicePayment ? 0.0 : existingUnpaidInvoicesInDueMonth
                        return kpi.surplusAfterPlanning - invoiceDeduction
                    } else {
                        return baselineMonthlySurplus - existingUnpaidInvoicesInDueMonth
                    }
                }()

                let hurtsMonthlySurplus = (kpi.projectedIncome > 0.01 || baselineMonthlySurplus > 0.01) && (monthSurplusCapacity - partDouble < -0.005)
                let hurtsCashBuffer = projectedCashBuffer < -0.005

                if hurtsMonthlySurplus && hurtsCashBuffer {
                    badMonths.append(CreditCardEngine.shortInvoiceLabel(year: ym.year, month: ym.month, calendar: cal))
                } else if hurtsMonthlySurplus && idx > 0 {
                    badMonths.append(CreditCardEngine.shortInvoiceLabel(year: ym.year, month: ym.month, calendar: cal))
                } else if hurtsCashBuffer && kpi.projectedIncome <= 0.01 && baselineMonthlySurplus <= 0.01 {
                    badMonths.append(CreditCardEngine.shortInvoiceLabel(year: ym.year, month: ym.month, calendar: cal))
                }

                cumulativePaidBeforeDueMonth += partDouble
            }
            return badMonths
        }

        // Se o usuário pediu um parcelamento específico, testa primeiro; caso contrário (ou se falhar), busca o menor saudável
        let candidateCounts = [1, 2, 3, 4, 5, 6, 8, 10, 12, 15, 18, 24]
        var chosenCount: Int? = nil

        if let req = clampedRequested, compromisedMonths(forInstallments: req).isEmpty {
            chosenCount = req
        } else {
            for c in candidateCounts {
                if compromisedMonths(forInstallments: c).isEmpty {
                    chosenCount = c
                    break
                }
            }
        }

        let finalCount = chosenCount ?? (clampedRequested ?? 12)
        let splitParts = splitInstallmentsDecimal(total: query.amount, count: finalCount)
        let firstPart = splitParts.first ?? query.amount
        let regularPart = splitParts.last ?? query.amount
        let badForRequestedOrFinal = compromisedMonths(forInstallments: clampedRequested ?? finalCount)
        let isCardViable = chosenCount != nil

        let cycleHint = bestCardCandidate.isOnOrAfterBestDay
            ? "ótimo ciclo (após melhor dia \(bestCardCandidate.bestPurchaseDay), 1ª fatura em \(bestCardCandidate.firstInvoiceLabel))"
            : "1ª fatura em \(bestCardCandidate.firstInvoiceLabel) (melhor dia do cartão: dia \(bestCardCandidate.bestPurchaseDay))"

        let note: String = {
            if isCardViable {
                if let req = clampedRequested, req != finalCount {
                    return "Em \(req)x comprometeria a sobra de \(badForRequestedOrFinal.joined(separator: ", ")). Recomendado parcelar em \(finalCount)x de \(formatBRL(regularPart)) no \(bestCardCandidate.cardName) (\(cycleHint))."
                }
                return "Viável em \(finalCount)x de \(formatBRL(regularPart)) no \(bestCardCandidate.cardName) (limite livre: \(formatBRL(bestCardCandidate.availableLimit)), \(cycleHint))."
            } else {
                return "Mesmo parcelando em até 24x no \(bestCardCandidate.cardName), as parcelas comprometeriam os meses: \(badForRequestedOrFinal.prefix(4).joined(separator: ", "))."
            }
        }()

        return AffordabilityCreditCardOption(
            isViable: isCardViable,
            recommendedCard: bestCardCandidate,
            allEvaluatedCards: candidates,
            requestedInstallments: clampedRequested,
            recommendedInstallments: finalCount,
            firstInstallmentAmount: firstPart,
            regularInstallmentAmount: regularPart,
            compromisedFutureMonths: isCardViable ? (clampedRequested != nil && clampedRequested != finalCount ? badForRequestedOrFinal : []) : badForRequestedOrFinal,
            summaryNote: note
        )
    }

    private static func unpaidInvoicesTotalDueInMonth(ymKey: Int, store: FinancialDataStore) -> Double {
        let comps = CreditCardEngine.yearMonthComponents(fromKey: ymKey)
        var total = 0.0
        for card in store.creditCards {
            if let summary = store.invoiceSummary(for: card.id, year: comps.year, month: comps.month),
               summary.status != .paid {
                total += summary.totalAmount
            }
        }
        return total
    }

    private static func computeBaselineMonthlySurplus(store: FinancialDataStore, referenceDate: Date) -> Double {
        let monthStart = store.startOfMonth(for: referenceDate)
        let kpi = store.buildUnifiedFinancialKPISummary(referenceDate: monthStart, isAnnual: false)
        let activeIncomeSourcesMonthly = store.incomeSources
            .filter(\.isActive)
            .reduce(0.0) { acc, src in
                acc + store.convertToBRL(src.monthlyEquivalentNetAmount, currencyCode: src.currencyCode)
            }
        let incomeBaseline = max(kpi.habitualIncome > 0 ? kpi.habitualIncome : kpi.projectedIncome, activeIncomeSourcesMonthly)
        guard incomeBaseline > 0.01 else {
            return kpi.surplusAfterPlanning
        }
        let recurringOutflow = kpi.fixedExpenses + kpi.remainingBudgetsAndQuotas + store.totalMonthlySinkingFundContribution
        return incomeBaseline - recurringOutflow
    }

    // MARK: - 3. Simulação de Financiamento (PRICE + DTI)

    private static func simulateFinancingOption(
        query: AffordabilityQuery,
        store: FinancialDataStore,
        referenceNow: Date
    ) -> AffordabilityFinancingOption {
        let term = max(6, query.installments ?? 48)
        let ratePct = query.monthlyInterestRatePercent ?? Decimal(string: "1.49")!
        let pmt = calculatePriceInstallment(principal: query.amount, monthlyRatePercent: ratePct, termMonths: term)
        let totalPaid = roundCents(pmt * Decimal(term))
        let totalInterest = max(.zero, roundCents(totalPaid - query.amount))

        let monthStart = store.startOfMonth(for: query.targetDate)
        let debtBreakdown = store.buildPeriodDebtServiceBreakdown(referenceDate: monthStart, isAnnual: false)
        let kpi = store.buildUnifiedFinancialKPISummary(referenceDate: monthStart, isAnnual: false)

        let activeIncomeSourcesMonthly = store.incomeSources
            .filter(\.isActive)
            .reduce(0.0) { acc, src in
                acc + store.convertToBRL(src.monthlyEquivalentNetAmount, currencyCode: src.currencyCode)
            }
        let monthlyIncomeDouble = max(debtBreakdown.periodIncome, max(kpi.projectedIncome, activeIncomeSourcesMonthly))
        let monthlyIncomeDec = toDecimal(monthlyIncomeDouble)
        let currentDebtServiceDec = toDecimal(debtBreakdown.totalDebtService)

        let currentDTI: Decimal = monthlyIncomeDec > .zero
            ? roundCents((currentDebtServiceDec / monthlyIncomeDec) * Decimal(100))
            : .zero
        let projectedDTI: Decimal = monthlyIncomeDec > .zero
            ? roundCents(((currentDebtServiceDec + pmt) / monthlyIncomeDec) * Decimal(100))
            : Decimal(100)

        let freeMarginBeforeDouble: Double = {
            if kpi.projectedIncome > 0.01 {
                return kpi.surplusAfterPlanning
            } else if monthlyIncomeDouble > 0.01 {
                return monthlyIncomeDouble - debtBreakdown.totalOutflows - kpi.remainingBudgetsAndQuotas
            }
            return debtBreakdown.freeMargin
        }()
        let freeMarginBeforeDec = toDecimal(freeMarginBeforeDouble)
        let freeMarginAfterDec = roundCents(freeMarginBeforeDec - pmt)

        // Saudável até 30% DTI (ou até 35% com margem livre positiva)
        let isViable = freeMarginAfterDec >= .zero && projectedDTI <= Decimal(35)
        let rateFormatted = String(format: "%.2f%%", toDouble(ratePct)).replacingOccurrences(of: ".", with: ",")
        let projDTIFormatted = String(format: "%.1f%%", toDouble(projectedDTI)).replacingOccurrences(of: ".", with: ",")
        let currDTIFormatted = String(format: "%.1f%%", toDouble(currentDTI)).replacingOccurrences(of: ".", with: ",")

        let note: String = {
            if isViable {
                return "Financiamento estimado em \(term)x de \(formatBRL(pmt)) (PRICE \(rateFormatted) a.m.): DTI vai de \(currDTIFormatted) para \(projDTIFormatted), mantendo margem livre de \(formatBRL(freeMarginAfterDec))/mês."
            } else if freeMarginAfterDec < .zero {
                return "Parcela estimada de \(formatBRL(pmt)) (\(term)x a \(rateFormatted) a.m.) excede sua margem livre mensal de \(formatBRL(freeMarginBeforeDec)), gerando déficit de \(formatBRL( absDecimal(freeMarginAfterDec) ))/mês."
            } else {
                return "Parcela de \(formatBRL(pmt)) eleva o comprometimento de renda com dívidas (DTI) de \(currDTIFormatted) para \(projDTIFormatted) (acima do teto seguro de 35%)."
            }
        }()

        return AffordabilityFinancingOption(
            isViable: isViable,
            termMonths: term,
            monthlyInterestRatePercent: ratePct,
            estimatedMonthlyInstallment: pmt,
            totalPaidAmount: totalPaid,
            totalInterestAmount: totalInterest,
            currentDTIPercent: currentDTI,
            projectedDTIPercent: projectedDTI,
            monthlyFreeMarginBefore: freeMarginBeforeDec,
            monthlyFreeMarginAfter: freeMarginAfterDec,
            summaryNote: note
        )
    }

    // MARK: - 4. Impacto em Orçamentos, Cotas e Sobra Planejada

    private static func evaluateBudgetImpacts(
        query: AffordabilityQuery,
        competenceExpenseAmount: Decimal,
        resolvedCategoryId: UUID,
        store: FinancialDataStore,
        referenceNow: Date
    ) -> [AffordabilityBudgetImpact] {
        var impacts: [AffordabilityBudgetImpact] = []
        let monthStart = store.startOfMonth(for: query.targetDate)

        // 1) Teto da Categoria (CategoryProvisionEnvelope)
        if let env = store.provisionEnvelopes(for: monthStart).first(where: { $0.category.id == resolvedCategoryId }),
           env.estimatedAmount > 0.01 {
            let limitDec = toDecimal(env.estimatedAmount)
            let spentDec = toDecimal(env.realizedExpense)
            let projectedDec = roundCents(spentDec + competenceExpenseAmount)
            if projectedDec > limitDec {
                let overrun = roundCents(projectedDec - limitDec)
                impacts.append(
                    AffordabilityBudgetImpact(
                        kind: "categoria",
                        name: env.category.name,
                        limitAmount: limitDec,
                        currentSpentAmount: spentDec,
                        projectedSpentAmount: projectedDec,
                        overrunAmount: overrun,
                        formattedMessage: "Estoura o teto da categoria '\(env.category.name)' em \(formatBRL(overrun)) (teto: \(formatBRL(limitDec)), gasto atual: \(formatBRL(spentDec)), após compra: \(formatBRL(projectedDec)))."
                    )
                )
            }
        }

        // 2) Cotas Específicas da Categoria (CategoryQuotaEnvelope) se o nome do item coincidir
        let normItem = normalizeText(query.itemName)
        for quota in store.allQuotaEnvelopes(for: monthStart) where quota.categoryId == resolvedCategoryId {
            let normQuota = normalizeText(quota.name)
            if !normQuota.isEmpty && (normItem.contains(normQuota) || normQuota.contains(normItem)),
               quota.totalEstimatedAmount > 0.01 {
                let limitDec = toDecimal(quota.totalEstimatedAmount)
                let spentDec = toDecimal(quota.realizedExpense)
                let projectedDec = roundCents(spentDec + competenceExpenseAmount)
                if projectedDec > limitDec {
                    let overrun = roundCents(projectedDec - limitDec)
                    impacts.append(
                        AffordabilityBudgetImpact(
                            kind: "cota",
                            name: quota.name,
                            limitAmount: limitDec,
                            currentSpentAmount: spentDec,
                            projectedSpentAmount: projectedDec,
                            overrunAmount: overrun,
                            formattedMessage: "Excede a cota '\(quota.name)' em \(formatBRL(overrun)) (planejado: \(formatBRL(limitDec)))."
                        )
                    )
                }
            }
        }

        // 3) Sobra Planejada do Mês
        let kpi = store.buildUnifiedFinancialKPISummary(referenceDate: monthStart, isAnnual: false)
        if kpi.projectedIncome > 0.01 {
            // Desconta eventual absorção já provisionada na categoria para não contar duas vezes
            let absorbedByCategoryCeiling: Decimal = {
                if let env = store.provisionEnvelopes(for: monthStart).first(where: { $0.category.id == resolvedCategoryId }),
                   env.remainingProvision > 0.01 {
                    return min(toDecimal(env.remainingProvision), competenceExpenseAmount)
                }
                return .zero
            }()
            let netExtraImpactOnSurplus = max(.zero, competenceExpenseAmount - absorbedByCategoryCeiling)
            let surplusBefore = toDecimal(kpi.surplusAfterPlanning)
            let surplusAfter = roundCents(surplusBefore - netExtraImpactOnSurplus)
            if surplusAfter < .zero && netExtraImpactOnSurplus > .zero {
                let deficit = absDecimal(surplusAfter)
                impacts.append(
                    AffordabilityBudgetImpact(
                        kind: "sobra_mensal",
                        name: "Sobra Planejada (\(BRLFormatters.monthYear(monthStart)))",
                        limitAmount: max(.zero, surplusBefore),
                        currentSpentAmount: .zero,
                        projectedSpentAmount: netExtraImpactOnSurplus,
                        overrunAmount: deficit,
                        formattedMessage: "Compromete a Sobra Planejada de \(BRLFormatters.monthYear(monthStart)), deixando déficit orçamentário mensal de \(formatBRL(deficit))."
                    )
                )
            }
        }

        return impacts
    }

    // MARK: - 5. Síntese Determinística do Veredito

    private static func synthesizeDecision(
        query: AffordabilityQuery,
        cashOption: AffordabilityCashOption,
        creditCardOption: AffordabilityCreditCardOption,
        financingOption: AffordabilityFinancingOption?,
        budgetImpacts: [AffordabilityBudgetImpact],
        store: FinancialDataStore
    ) -> (
        verdict: AffordabilityVerdict,
        headline: String,
        recommendedSummary: String,
        rejectionReasons: [String],
        cautionNotes: [String]
    ) {
        var rejectionReasons: [String] = []
        var cautionNotes: [String] = budgetImpacts.map(\.formattedMessage)
        let hasCategoryOverrun = budgetImpacts.contains { $0.kind == "categoria" || $0.kind == "cota" }

        switch query.preferredMethod {
        case .cash:
            if cashOption.isViableOnTargetDate && !hasCategoryOverrun {
                let accLabel = cashOption.recommendedAccountName.map { " via \($0)" } ?? ""
                return (
                    .approved,
                    "Compra à vista cabe no seu caixa sem gerar Vale Intramês",
                    "Sim, é possível pagar \(formatBRL(query.amount)) à vista em \(BRLFormatters.shortDate(query.targetDate))\(accLabel), mantendo fechamento projetado c/ provisões de \(formatBRL(cashOption.projectedClosingWithProvisionsAfterPurchase)).",
                    [],
                    cautionNotes
                )
            } else if cashOption.isViableOnTargetDate && hasCategoryOverrun {
                return (
                    .approvedWithCaution,
                    "Caixa comporta à vista, mas estoura teto orçamentário da categoria",
                    "Seu caixa suporta pagar \(formatBRL(query.amount)) à vista em \(BRLFormatters.shortDate(query.targetDate)), porém haverá estouro no teto planejado da categoria.",
                    [],
                    cautionNotes
                )
            } else if let safeDate = cashOption.nextSafeDate {
                return (
                    .approvedWithCaution,
                    "Hoje geraria Vale Intramês — viável aguardando \(BRLFormatters.shortDate(safeDate))",
                    "Comprar hoje causaria aperto no caixa (\(formatBRL(cashOption.minimumBalanceAfterPurchase))). Recomendo aguardar até **\(BRLFormatters.shortDate(safeDate))** para pagar à vista com caixa saudável" + (creditCardOption.isViable ? ", ou parcelar em \(creditCardOption.recommendedInstallments)x de \(formatBRL(creditCardOption.regularInstallmentAmount)) no \(creditCardOption.recommendedCard?.cardName ?? "cartão")." : "."),
                    [],
                    [cashOption.summaryNote] + cautionNotes
                )
            } else if creditCardOption.isViable, let card = creditCardOption.recommendedCard {
                return (
                    .approvedWithCaution,
                    "À vista compromete o caixa — viável no cartão em \(creditCardOption.recommendedInstallments)x",
                    "Pagar à vista deixaria o caixa negativo (\(formatBRL(cashOption.minimumBalanceAfterPurchase))). Alternativa saudável: parcelar em **\(creditCardOption.recommendedInstallments)x de \(formatBRL(creditCardOption.regularInstallmentAmount))** no **\(card.cardName)**.",
                    [],
                    [cashOption.summaryNote] + cautionNotes
                )
            } else {
                rejectionReasons.append(cashOption.summaryNote)
                rejectionReasons.append(contentsOf: budgetImpacts.map(\.formattedMessage))
                return (
                    .notRecommended,
                    "Compra à vista não recomendada neste momento",
                    "Pagar \(formatBRL(query.amount)) à vista compromete seu fluxo de caixa e orçamento sem janela segura nos próximos 90 dias.",
                    deduplicated(rejectionReasons),
                    []
                )
            }

        case .creditCard:
            let requestedMatchesRecommended = query.installments == nil || query.installments == creditCardOption.recommendedInstallments
            if creditCardOption.isViable, let card = creditCardOption.recommendedCard {
                if requestedMatchesRecommended && !hasCategoryOverrun {
                    return (
                        .approved,
                        "Parcelamento aprovado no \(card.cardName)",
                        "Sim, é viável comprar em **\(creditCardOption.recommendedInstallments)x de \(formatBRL(creditCardOption.regularInstallmentAmount))** no **\(card.cardName)** (1ª fatura: \(card.firstInvoiceLabel)), respeitando limite e sobra futura.",
                        [],
                        cautionNotes
                    )
                } else {
                    if !requestedMatchesRecommended {
                        cautionNotes.insert(creditCardOption.summaryNote, at: 0)
                    }
                    return (
                        .approvedWithCaution,
                        "Viável no \(card.cardName) ajustando para \(creditCardOption.recommendedInstallments)x",
                        "Recomendo ajustar para **\(creditCardOption.recommendedInstallments)x de \(formatBRL(creditCardOption.regularInstallmentAmount))** no **\(card.cardName)** para não comprometer a sobra planejada dos próximos meses.",
                        [],
                        deduplicated(cautionNotes)
                    )
                }
            } else {
                rejectionReasons.append(creditCardOption.summaryNote)
                rejectionReasons.append(contentsOf: budgetImpacts.map(\.formattedMessage))
                return (
                    .notRecommended,
                    "Compra no cartão não recomendada",
                    creditCardOption.summaryNote,
                    deduplicated(rejectionReasons),
                    []
                )
            }

        case .financing:
            if let fin = financingOption {
                if fin.isViable && fin.projectedDTIPercent <= Decimal(30) && !hasCategoryOverrun {
                    return (
                        .approved,
                        "Financiamento cabe na margem mensal com DTI saudável",
                        fin.summaryNote,
                        [],
                        cautionNotes
                    )
                } else if fin.monthlyFreeMarginAfter >= .zero && fin.projectedDTIPercent <= Decimal(38) {
                    cautionNotes.insert(fin.summaryNote, at: 0)
                    return (
                        .approvedWithCaution,
                        "Financiamento possível, mas exige atenção ao DTI",
                        fin.summaryNote,
                        [],
                        deduplicated(cautionNotes)
                    )
                } else {
                    rejectionReasons.append(fin.summaryNote)
                    rejectionReasons.append(contentsOf: budgetImpacts.map(\.formattedMessage))
                    return (
                        .notRecommended,
                        "Financiamento compromete margem mensal / limite de DTI",
                        fin.summaryNote,
                        deduplicated(rejectionReasons),
                        []
                    )
                }
            }
            return (
                .notRecommended,
                "Financiamento indisponível para os parâmetros informados",
                "Não foi possível validar margem suficiente para o financiamento.",
                ["Margem livre insuficiente."],
                []
            )

        case .auto:
            // Prioridade 1: À vista na data desejada sem estourar categoria
            if cashOption.isViableOnTargetDate && !hasCategoryOverrun {
                let cardAlt: String = {
                    if creditCardOption.isViable, let card = creditCardOption.recommendedCard, creditCardOption.recommendedInstallments <= 6 {
                        return " Se preferir preservar liquidez sem juros, também cabe em \(creditCardOption.recommendedInstallments)x de \(formatBRL(creditCardOption.regularInstallmentAmount)) no \(card.cardName)."
                    }
                    return ""
                }()
                return (
                    .approved,
                    "Compra aprovada — cabe à vista com folga",
                    "Sim, é possível! Recomendo pagar **à vista em \(BRLFormatters.shortDate(query.targetDate))** (\(cashOption.recommendedAccountName ?? "conta principal")), mantendo caixa saudável.\(cardAlt)",
                    [],
                    cautionNotes
                )
            }

            // Prioridade 2: Cartão de crédito em parcelamento curto/saudável
            if creditCardOption.isViable, let card = creditCardOption.recommendedCard {
                let requestedMismatch = query.installments != nil && query.installments != creditCardOption.recommendedInstallments
                let verdict: AffordabilityVerdict = (!hasCategoryOverrun && !requestedMismatch && creditCardOption.recommendedInstallments <= 6) ? .approved : .approvedWithCaution
                let safeCashHint = cashOption.nextSafeDate.map { " À vista, a próxima data segura seria \(BRLFormatters.shortDate($0))." } ?? ""
                return (
                    verdict,
                    verdict == .approved
                        ? "Viável no \(card.cardName) em \(creditCardOption.recommendedInstallments)x"
                        : "Possível com ajuste de pagamento (\(creditCardOption.recommendedInstallments)x no \(card.cardName))",
                    "Recomendo parcelar em **\(creditCardOption.recommendedInstallments)x de \(formatBRL(creditCardOption.regularInstallmentAmount))** no **\(card.cardName)** (1ª fatura: \(card.firstInvoiceLabel)) para preservar o caixa.\(safeCashHint)",
                    [],
                    deduplicated((cashOption.isViableOnTargetDate ? [] : [cashOption.summaryNote]) + cautionNotes)
                )
            }

            // Prioridade 3: À vista aguardando próxima data segura
            if let safeDate = cashOption.nextSafeDate {
                return (
                    .approvedWithCaution,
                    "Viável à vista a partir de \(BRLFormatters.shortDate(safeDate))",
                    "Hoje geraria Vale Intramês, mas você pode comprar **à vista a partir de \(BRLFormatters.shortDate(safeDate))** mantendo o caixa saudável.",
                    [],
                    deduplicated([cashOption.summaryNote] + cautionNotes)
                )
            }

            // Prioridade 4: Financiamento (quando aplicável)
            if let fin = financingOption, fin.isViable {
                return (
                    .approvedWithCaution,
                    "Viável apenas via financiamento (\(fin.termMonths)x de \(formatBRL(fin.estimatedMonthlyInstallment)))",
                    fin.summaryNote,
                    [],
                    deduplicated([cashOption.summaryNote, fin.summaryNote] + cautionNotes)
                )
            }

            rejectionReasons.append(cashOption.summaryNote)
            if !store.creditCards.isEmpty {
                rejectionReasons.append(creditCardOption.summaryNote)
            }
            if let fin = financingOption, !fin.isViable {
                rejectionReasons.append(fin.summaryNote)
            }
            rejectionReasons.append(contentsOf: budgetImpacts.map(\.formattedMessage))

            return (
                .notRecommended,
                "Compra não recomendada no cenário atual",
                "No momento, essa compra de \(formatBRL(query.amount)) comprometeria seu fluxo de caixa, limites ou metas mensais.",
                deduplicated(rejectionReasons),
                []
            )
        }
    }

    // MARK: - Inferência Determinística de Categoria

    public static func resolveExpenseCategoryId(for query: AffordabilityQuery, store: FinancialDataStore) -> UUID {
        if let explicit = query.categoryId, store.categories.contains(where: { $0.id == explicit }) {
            return explicit
        }

        // 1) Tenta motor determinístico de regras de conciliação do usuário
        if let match = ReconciliationRulesEngine.firstMatch(
            rules: store.reconciliationRules,
            name: query.itemName,
            amount: toDouble(query.amount)
        ), let catId = match.appliedCategoryId, store.categories.contains(where: { $0.id == catId }) {
            return catId
        }

        // 2) Heurística por palavras-chave contra as categorias cadastradas
        let norm = normalizeText(query.itemName)
        let expenseCategories = store.categories.filter { $0.type == .expense }

        for cat in expenseCategories {
            let catNorm = normalizeText(cat.name)
            if !catNorm.isEmpty && (norm.contains(catNorm) || catNorm.contains(norm)) {
                return cat.id
            }
        }

        let keywordMap: [(keywords: [String], categorySubstrings: [String])] = [
            (["iphone", "macbook", "notebook", "celular", "monitor", "placa de video", "ps5", "console", "fone", "airpods", "ipad", "tv", "smartwatch", "eletronico"], ["eletron", "compras", "lazer", "tecnolog"]),
            (["carro", "moto", "veiculo", "pneu", "ipva", "combustivel", "uber"], ["transporte", "veicul", "auto"]),
            (["geladeira", "fogao", "lava", "sofa", "cama", "ar condicionado", "moveis", "eletro"], ["moradia", "casa", "lar"]),
            (["viagem", "passagem", "hotel", "hospedagem", "ferias"], ["lazer", "viagem"]),
            (["curso", "livro", "faculdade", "pos", "certificacao"], ["educa"]),
            (["mercado", "restaurante", "ifood", "jantar", "cafeteira"], ["alimenta"])
        ]

        for entry in keywordMap where entry.keywords.contains(where: { norm.contains($0) }) {
            for sub in entry.categorySubstrings {
                if let matched = expenseCategories.first(where: { normalizeText($0.name).contains(sub) }) {
                    return matched.id
                }
            }
        }

        return store.fallbackCategoryId(for: .expense)
    }

    private static func normalizeText(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "pt_BR"))
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func absDecimal(_ value: Decimal) -> Decimal {
        value < .zero ? -value : value
    }

    private static func deduplicated(_ items: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for item in items where !item.isEmpty {
            if seen.insert(item).inserted {
                out.append(item)
            }
        }
        return out
    }
}
