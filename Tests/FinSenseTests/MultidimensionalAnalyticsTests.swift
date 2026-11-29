import XCTest
@testable import FinSense

@MainActor
final class MultidimensionalAnalyticsTests: XCTestCase {

    private func makeIsolatedStore() -> FinancialDataStore {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinSenseAnalyticsTests_\(UUID().uuidString)")
        return FinancialDataStore(customDirectory: tempDir, seedStatementOnFirstLaunch: false)
    }

    private func date(year: Int, month: Int, day: Int, hour: Int = 12) -> Date {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        return Calendar.current.date(from: comps) ?? Date()
    }

    // MARK: - 1. Custom Date Range & Comparative Range Resolution

    func testCustomRangeAndComparativeRangeResolution() {
        let store = makeIsolatedStore()
        let cal = store.calendar

        var filter = AnalyticsFilterState()
        filter.periodPreset = .custom
        filter.customStartDate = date(year: 2026, month: 3, day: 10)
        filter.customEndDate = date(year: 2026, month: 4, day: 20)

        let resolved = MultidimensionalAnalyticsEngine.resolveDateRange(
            for: filter,
            referenceDate: date(year: 2026, month: 5, day: 1),
            store: store
        )

        XCTAssertEqual(cal.component(.month, from: resolved.start), 3)
        XCTAssertEqual(cal.component(.day, from: resolved.start), 10)
        XCTAssertEqual(cal.component(.month, from: resolved.end), 4)
        XCTAssertEqual(cal.component(.day, from: resolved.end), 20)
        XCTAssertEqual(resolved.months.count, 2) // Mar, Abr

        // Previous period shifts backwards by the exact duration
        let prevRange = MultidimensionalAnalyticsEngine.resolveComparisonRange(
            for: (resolved.start, resolved.end),
            mode: .previousPeriod,
            calendar: cal
        )
        XCTAssertNotNil(prevRange)
        if let prevRange {
            XCTAssertTrue(prevRange.end < resolved.start)
            let currentDuration = resolved.end.timeIntervalSince(resolved.start)
            let prevDuration = prevRange.end.timeIntervalSince(prevRange.start)
            XCTAssertEqual(currentDuration, prevDuration, accuracy: 2.0)
        }

        // Same period last year shifts -1 year
        let yoyRange = MultidimensionalAnalyticsEngine.resolveComparisonRange(
            for: (resolved.start, resolved.end),
            mode: .samePeriodLastYear,
            calendar: cal
        )
        XCTAssertNotNil(yoyRange)
        if let yoyRange {
            XCTAssertEqual(cal.component(.year, from: yoyRange.start), 2025)
            XCTAssertEqual(cal.component(.month, from: yoyRange.start), 3)
            XCTAssertEqual(cal.component(.year, from: yoyRange.end), 2025)
            XCTAssertEqual(cal.component(.month, from: yoyRange.end), 4)
        }

        // Off returns nil
        let offRange = MultidimensionalAnalyticsEngine.resolveComparisonRange(
            for: (resolved.start, resolved.end),
            mode: .off,
            calendar: cal
        )
        XCTAssertNil(offRange)
    }

    // MARK: - 2. Comparative Delta Calculation & KPI Deltas

    func testComparativeDeltaCalculationAndKPIs() {
        let store = makeIsolatedStore()
        let account = BankAccount(name: "Conta Principal", initialBalance: 5000)
        store.accounts = [account]
        let foodCatId = store.fallbackCategoryId(for: .expense, matchingSubstring: "Alimentação")
        let salaryCatId = store.fallbackCategoryId(for: .income)

        // Previous month (Feb 2026): Income 10,000 | Expense 4,000
        // Current month (Mar 2026): Income 12,000 (+20%) | Expense 5,000 (+25%)
        store.transactions = [
            FinancialTransaction(
                name: "Salário Fev",
                amount: 10_000,
                date: date(year: 2026, month: 2, day: 5),
                type: .income,
                isPaid: true,
                categoryId: salaryCatId,
                accountId: account.id
            ),
            FinancialTransaction(
                name: "Mercado Fev",
                amount: 4_000,
                date: date(year: 2026, month: 2, day: 12),
                type: .expense,
                isPaid: true,
                categoryId: foodCatId,
                accountId: account.id
            ),
            FinancialTransaction(
                name: "Salário Mar",
                amount: 12_000,
                date: date(year: 2026, month: 3, day: 5),
                type: .income,
                isPaid: true,
                categoryId: salaryCatId,
                accountId: account.id
            ),
            FinancialTransaction(
                name: "Mercado Mar",
                amount: 5_000,
                date: date(year: 2026, month: 3, day: 12),
                type: .expense,
                isPaid: true,
                categoryId: foodCatId,
                accountId: account.id
            )
        ]

        XCTAssertEqual(MultidimensionalAnalyticsEngine.computeDeltaPercent(current: 12_000, previous: 10_000) ?? 0, 20.0, accuracy: 0.01)
        XCTAssertEqual(MultidimensionalAnalyticsEngine.computeDeltaPercent(current: 5_000, previous: 4_000) ?? 0, 25.0, accuracy: 0.01)
        XCTAssertNil(MultidimensionalAnalyticsEngine.computeDeltaPercent(current: 100, previous: 0))

        var filter = AnalyticsFilterState()
        filter.periodPreset = .thisMonth
        filter.comparisonMode = .previousPeriod

        let refDate = date(year: 2026, month: 3, day: 20)
        let range = MultidimensionalAnalyticsEngine.resolveDateRange(for: filter, referenceDate: refDate, store: store)
        let compRange = MultidimensionalAnalyticsEngine.resolveComparisonRange(for: (range.start, range.end), mode: filter.comparisonMode, calendar: store.calendar)!

        let currentTxs = MultidimensionalAnalyticsEngine.filteredTransactions(in: (range.start, range.end), filter: filter, store: store)
        let compTxs = MultidimensionalAnalyticsEngine.filteredTransactions(in: compRange, filter: filter, store: store)

        let kpis = MultidimensionalAnalyticsEngine.buildKPIs(
            for: .cashFlow,
            filter: filter,
            currentTxs: currentTxs,
            comparisonTxs: compTxs,
            range: range,
            store: store
        )

        XCTAssertEqual(kpis.count, 4)
        XCTAssertEqual(kpis[0].title, "Saldo Líquido do Recorte")
        XCTAssertEqual(kpis[0].deltaPercent ?? 0, 16.67, accuracy: 0.05)
        XCTAssertEqual(kpis[1].title, "Taxa de Poupança")
        XCTAssertEqual(kpis[1].deltaPercent ?? 0, -1.67, accuracy: 0.05)
    }

    // MARK: - 3. Regime Toggle (Competência vs Caixa)

    func testRegimeAccrualVsCash() {
        let store = makeIsolatedStore()
        let account = BankAccount(name: "Conta", initialBalance: 5000)
        let card = CreditCard(name: "Cartão Teste", totalLimit: 5000, closingDay: 20, dueDay: 5, defaultPaymentAccountId: account.id)
        store.accounts = [account]
        store.creditCards = [card]
        let catId = store.fallbackCategoryId(for: .expense)

        // 1) Compra no cartão em março (R$ 450)
        let cardPurchase = FinancialTransaction(
            name: "Loja Online",
            amount: 450,
            date: date(year: 2026, month: 3, day: 10),
            type: .expense,
            isPaid: false,
            categoryId: catId,
            accountId: account.id,
            creditCardId: card.id,
            creditCardInvoiceYearMonthKey: 202604
        )
        // 2) Pagamento da fatura de março via conta (R$ 900)
        let invoicePayment = FinancialTransaction(
            name: "Pagamento Fatura Cartão",
            amount: 900,
            date: date(year: 2026, month: 3, day: 5),
            type: .expense,
            isPaid: true,
            categoryId: catId,
            accountId: account.id,
            transactionOrigin: .creditCardInvoicePayment
        )
        // 3) Despesa direta em conta (R$ 150)
        let cashExpense = FinancialTransaction(
            name: "Farmácia",
            amount: 150,
            date: date(year: 2026, month: 3, day: 15),
            type: .expense,
            isPaid: true,
            categoryId: catId,
            accountId: account.id
        )

        store.transactions = [cardPurchase, invoicePayment, cashExpense]

        var filter = AnalyticsFilterState()
        filter.periodPreset = .thisMonth
        let ref = date(year: 2026, month: 3, day: 25)
        let range = MultidimensionalAnalyticsEngine.resolveDateRange(for: filter, referenceDate: ref, store: store)

        // Competência: inclui compra no cartão + despesa em conta (450 + 150 = 600), exclui pagamento de fatura
        filter.accountingRegime = .accrual
        let accrualTxs = MultidimensionalAnalyticsEngine.filteredTransactions(in: (range.start, range.end), filter: filter, store: store)
        let accrualTotal = accrualTxs.reduce(0.0) { $0 + MultidimensionalAnalyticsEngine.normalizedAmountBRL(for: $1, filter: filter, store: store) }
        XCTAssertEqual(accrualTxs.count, 2)
        XCTAssertEqual(accrualTotal, 600.0, accuracy: 0.01)

        // Caixa: exclui compra no cartão, inclui pagamento da fatura + despesa em conta (900 + 150 = 1050)
        filter.accountingRegime = .cash
        let cashTxs = MultidimensionalAnalyticsEngine.filteredTransactions(in: (range.start, range.end), filter: filter, store: store)
        let cashTotal = cashTxs.reduce(0.0) { $0 + MultidimensionalAnalyticsEngine.normalizedAmountBRL(for: $1, filter: filter, store: store) }
        XCTAssertEqual(cashTxs.count, 2)
        XCTAssertEqual(cashTotal, 1050.0, accuracy: 0.01)
    }

    // MARK: - 4. Exclusion Toggles (Amortizations, Reimbursables, PaidOnly)

    func testExclusionToggles() {
        let store = makeIsolatedStore()
        let account = BankAccount(name: "Conta", initialBalance: 10_000)
        store.accounts = [account]
        let catId = store.fallbackCategoryId(for: .expense)

        let normalPaid = FinancialTransaction(
            name: "Supermercado",
            amount: 300,
            date: date(year: 2026, month: 3, day: 5),
            type: .expense,
            isPaid: true,
            categoryId: catId,
            accountId: account.id
        )
        let unpaid = FinancialTransaction(
            name: "Conta de Luz Prevista",
            amount: 200,
            date: date(year: 2026, month: 3, day: 20),
            type: .expense,
            isPaid: false,
            categoryId: catId,
            accountId: account.id
        )
        let extraAmort = FinancialTransaction(
            name: "Amortização Extra",
            amount: 2_000,
            date: date(year: 2026, month: 3, day: 10),
            type: .expense,
            isPaid: true,
            categoryId: catId,
            accountId: account.id,
            transactionOrigin: .financingAmortization
        )
        // Reembolsável: 500 total, 400 reembolsável (100 pessoal)
        let reimbursable = FinancialTransaction(
            name: "Jantar Viagem Empresa",
            amount: 500,
            date: date(year: 2026, month: 3, day: 12),
            type: .expense,
            isPaid: true,
            categoryId: catId,
            accountId: account.id,
            isReimbursable: true,
            reimbursableAmount: 400
        )

        store.transactions = [normalPaid, unpaid, extraAmort, reimbursable]

        var filter = AnalyticsFilterState()
        filter.periodPreset = .thisMonth
        let range = MultidimensionalAnalyticsEngine.resolveDateRange(for: filter, referenceDate: date(year: 2026, month: 3, day: 25), store: store)

        // Default: ignoreExtraordinaryAmortizations = true, ignoreReimbursables = false, paidOnly = false
        let txsDefault = MultidimensionalAnalyticsEngine.filteredTransactions(in: (range.start, range.end), filter: filter, store: store)
        let sumDefault = txsDefault.reduce(0.0) { $0 + MultidimensionalAnalyticsEngine.normalizedAmountBRL(for: $1, filter: filter, store: store) }
        // 300 (normalPaid) + 200 (unpaid) + 100 (personal share of reimbursable) = 600
        XCTAssertEqual(txsDefault.count, 3)
        XCTAssertEqual(sumDefault, 600.0, accuracy: 0.01)

        // Include amortizations
        filter.ignoreExtraordinaryAmortizations = false
        let txsWithAmort = MultidimensionalAnalyticsEngine.filteredTransactions(in: (range.start, range.end), filter: filter, store: store)
        XCTAssertEqual(txsWithAmort.count, 4)

        // Ignore reimbursables + paidOnly
        filter.ignoreExtraordinaryAmortizations = true
        filter.ignoreReimbursables = true
        filter.paidOnly = true
        let txsStrict = MultidimensionalAnalyticsEngine.filteredTransactions(in: (range.start, range.end), filter: filter, store: store)
        XCTAssertEqual(txsStrict.count, 1)
        XCTAssertEqual(txsStrict.first?.name, "Supermercado")
    }

    // MARK: - 5. Credit Card 12-Month Installment Cascade & Biggest Relief Month

    func testCreditCardInstallmentCascadeAndReliefMonth() {
        let store = makeIsolatedStore()
        let account = BankAccount(name: "Conta", initialBalance: 5000)
        let card = CreditCard(name: "Nubank", totalLimit: 10_000, closingDay: 25, dueDay: 5, defaultPaymentAccountId: account.id)
        store.accounts = [account]
        store.creditCards = [card]
        let catId = store.fallbackCategoryId(for: .expense)

        let groupId = UUID()
        // 3 parcelas de R$ 1.000 em Jan, Fev, Mar 2026 -> alívio de R$ 1.000 em Abr 2026
        store.transactions = [
            FinancialTransaction(
                name: "Notebook (1/3)",
                amount: 1000,
                date: date(year: 2026, month: 1, day: 10),
                type: .expense,
                isPaid: false,
                categoryId: catId,
                accountId: account.id,
                recurrenceMode: .installment,
                seriesGroupId: groupId,
                installmentIndex: 1,
                installmentTotal: 3,
                creditCardId: card.id,
                creditCardInvoiceYearMonthKey: 202601
            ),
            FinancialTransaction(
                name: "Notebook (2/3)",
                amount: 1000,
                date: date(year: 2026, month: 1, day: 10),
                type: .expense,
                isPaid: false,
                categoryId: catId,
                accountId: account.id,
                recurrenceMode: .installment,
                seriesGroupId: groupId,
                installmentIndex: 2,
                installmentTotal: 3,
                creditCardId: card.id,
                creditCardInvoiceYearMonthKey: 202602
            ),
            FinancialTransaction(
                name: "Notebook (3/3)",
                amount: 1000,
                date: date(year: 2026, month: 1, day: 10),
                type: .expense,
                isPaid: false,
                categoryId: catId,
                accountId: account.id,
                recurrenceMode: .installment,
                seriesGroupId: groupId,
                installmentIndex: 3,
                installmentTotal: 3,
                creditCardId: card.id,
                creditCardInvoiceYearMonthKey: 202603
            )
        ]

        let filter = AnalyticsFilterState()
        let cascade = MultidimensionalAnalyticsEngine.buildInstallmentCascade(
            filter: filter,
            referenceDate: date(year: 2026, month: 1, day: 15),
            store: store
        )

        XCTAssertEqual(cascade.points.count, 3)
        XCTAssertEqual(cascade.biggestReliefAmount, 1000.0, accuracy: 0.01)
        XCTAssertEqual(cascade.biggestReliefMonthLabel, CreditCardEngine.shortInvoiceLabel(year: 2026, month: 4))
    }

    // MARK: - 6. Debts Interest vs Principal Breakdown

    func testDebtInterestVsPrincipalSeparation() {
        let store = makeIsolatedStore()
        let account = BankAccount(name: "Conta", initialBalance: 20_000)
        store.accounts = [account]
        let catId = store.fallbackCategoryId(for: .expense)

        let contractId = UUID()
        let regularPayment = FinancialTransaction(
            name: "Parcela Financiamento",
            amount: 1_000,
            date: date(year: 2026, month: 3, day: 10),
            type: .expense,
            isPaid: true,
            categoryId: catId,
            accountId: account.id,
            linkedContractId: contractId,
            transactionOrigin: .standard
        )
        let extraAmort = FinancialTransaction(
            name: "Amortização Extraordinária",
            amount: 5_000,
            date: date(year: 2026, month: 3, day: 15),
            type: .expense,
            isPaid: true,
            categoryId: catId,
            accountId: account.id,
            linkedContractId: contractId,
            transactionOrigin: .financingAmortization
        )
        store.transactions = [regularPayment, extraAmort]

        var filter = AnalyticsFilterState()
        filter.periodPreset = .thisMonth
        filter.ignoreExtraordinaryAmortizations = false

        let range = MultidimensionalAnalyticsEngine.resolveDateRange(for: filter, referenceDate: date(year: 2026, month: 3, day: 20), store: store)
        let txs = MultidimensionalAnalyticsEngine.filteredTransactions(in: (range.start, range.end), filter: filter, store: store)

        let points = MultidimensionalAnalyticsEngine.buildDebtInterestVsPrincipal(
            months: range.months,
            transactions: txs,
            filter: filter,
            store: store
        )

        XCTAssertEqual(points.count, 1)
        if let point = points.first {
            // Without active contract model, fallback interest ratio = 0.35 -> 350 interest, 650 regular principal + 5000 extra = 5650
            XCTAssertEqual(point.interestPaid, 350.0, accuracy: 0.01)
            XCTAssertEqual(point.principalAmortized, 5_650.0, accuracy: 0.01)
            XCTAssertEqual(point.transactions.count, 2)
        }
    }

    // MARK: - 7. Drill-Down Exact Transaction Matching

    func testDrillDownExactTransactionMatching() {
        let store = makeIsolatedStore()
        let account = BankAccount(name: "Conta", initialBalance: 5000)
        store.accounts = [account]
        let incomeCatId = store.fallbackCategoryId(for: .income)
        let foodCatId = store.fallbackCategoryId(for: .expense, matchingSubstring: "Alimentação")

        let txSalary = FinancialTransaction(
            name: "Salário",
            amount: 8_000,
            date: date(year: 2026, month: 3, day: 5),
            type: .income,
            isPaid: true,
            categoryId: incomeCatId,
            accountId: account.id
        )
        let txIfood1 = FinancialTransaction(
            name: "iFood",
            amount: 120,
            date: date(year: 2026, month: 3, day: 7),
            type: .expense,
            isPaid: true,
            categoryId: foodCatId,
            accountId: account.id
        )
        let txIfood2 = FinancialTransaction(
            name: "iFood",
            amount: 80,
            date: date(year: 2026, month: 3, day: 14),
            type: .expense,
            isPaid: true,
            categoryId: foodCatId,
            accountId: account.id
        )
        store.transactions = [txSalary, txIfood1, txIfood2]

        var filter = AnalyticsFilterState()
        filter.periodPreset = .thisMonth
        let range = MultidimensionalAnalyticsEngine.resolveDateRange(for: filter, referenceDate: date(year: 2026, month: 3, day: 20), store: store)
        let txs = MultidimensionalAnalyticsEngine.filteredTransactions(in: (range.start, range.end), filter: filter, store: store)

        let waterfall = MultidimensionalAnalyticsEngine.buildIncomeWaterfall(transactions: txs, filter: filter, store: store)
        XCTAssertEqual(waterfall.first?.label, "Receita Total")
        XCTAssertEqual(waterfall.first?.transactions.map(\.id), [txSalary.id])

        let pareto = MultidimensionalAnalyticsEngine.buildMerchantPareto(transactions: txs, filter: filter, store: store)
        XCTAssertEqual(pareto.count, 1)
        XCTAssertEqual(pareto.first?.name, "iFood")
        XCTAssertEqual(pareto.first?.totalAmount ?? 0, 200.0, accuracy: 0.01)
        XCTAssertEqual(Set(pareto.first?.transactions.map(\.id) ?? []), Set([txIfood1.id, txIfood2.id]))
    }
}
