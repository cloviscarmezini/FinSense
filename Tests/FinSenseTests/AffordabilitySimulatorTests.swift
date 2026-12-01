import XCTest
@testable import FinSense

@MainActor
final class AffordabilitySimulatorTests: XCTestCase {

    private func makeIsolatedStore() -> FinancialDataStore {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinSenseAffordabilityTests_\(UUID().uuidString)")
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

    // MARK: - 1. Compra À Vista com Vale Intramês, Próxima Data Segura e Garantia Read-Only

    func testCashPurchaseTriggeringIntraMonthDeficitComputesNextSafeDateAndNeverMutatesStore() {
        let store = makeIsolatedStore()
        let refNow = date(year: 2026, month: 12, day: 1)
        store.simulatedCurrentDate = refNow

        let account = BankAccount(name: "Conta Itaú", initialBalance: 1_000.0)
        store.accounts = [account]
        let salaryCatId = store.fallbackCategoryId(for: .income)
        let expCatId = store.fallbackCategoryId(for: .expense)

        // Salário agendado no dia 10/12 de R$ 5.000,00
        let salaryTx = FinancialTransaction(
            name: "Salário Dezembro",
            amount: 5_000.0,
            date: date(year: 2026, month: 12, day: 10),
            type: .income,
            isPaid: false,
            categoryId: salaryCatId,
            accountId: account.id
        )
        store.transactions = [salaryTx]
        store.invalidateDerivedCaches()

        let txCountBefore = store.transactions.count

        // Tentar comprar Monitor de R$ 2.500 à vista no dia 03/12 -> gera déficit de -R$ 1.500 antes do salário
        let query = AffordabilityQuery(
            itemName: "Monitor 4K",
            amount: Decimal(2500),
            preferredMethod: .cash,
            targetDate: date(year: 2026, month: 12, day: 3),
            categoryId: expCatId
        )

        let report = AffordabilityEngine.evaluate(query: query, store: store, referenceNow: refNow)

        XCTAssertFalse(report.cashOption.isViableOnTargetDate)
        XCTAssertTrue(report.cashOption.triggersIntraMonthDeficit)
        XCTAssertEqual(report.cashOption.minimumBalanceAfterPurchase, Decimal(-1500))
        XCTAssertEqual(report.verdict, .approvedWithCaution)

        // Próxima data segura deve ser exatamente 10/12/2026 (após entrada do salário)
        XCTAssertNotNil(report.cashOption.nextSafeDate)
        if let safeDate = report.cashOption.nextSafeDate {
            XCTAssertEqual(store.calendar.component(.month, from: safeDate), 12)
            XCTAssertEqual(store.calendar.component(.day, from: safeDate), 10)
        }

        // Garantia absoluta read-only
        XCTAssertEqual(store.transactions.count, txCountBefore)
    }

    // MARK: - 2. Cartão de Crédito: Limite, Melhor Ciclo e Menor Parcelamento Saudável

    func testCreditCardPurchaseRespectsLimitBestCycleAndSmallestHealthyInstallmentCascade() {
        let store = makeIsolatedStore()
        let refNow = date(year: 2026, month: 12, day: 8)
        store.simulatedCurrentDate = refNow

        let account = BankAccount(name: "Conta Principal", initialBalance: 200.0)
        // Cartão A: limite insuficiente (R$ 1.500)
        let cardLow = CreditCard(
            name: "Cartão Básico",
            totalLimit: 1_500.0,
            closingDay: 10,
            bestPurchaseDay: 11,
            dueDay: 18,
            defaultPaymentAccountId: account.id
        )
        // Cartão B: limite suficiente (R$ 8.000) e compra em 08/12 já passou do melhor dia (06)
        let cardBest = CreditCard(
            name: "Cartão Black",
            totalLimit: 8_000.0,
            closingDay: 5,
            bestPurchaseDay: 6,
            dueDay: 15,
            defaultPaymentAccountId: account.id
        )
        store.accounts = [account]
        store.creditCards = [cardLow, cardBest]

        // Renda recorrente de R$ 5.000 e despesa fixa de R$ 4.400 -> Sobra planejada mensal de R$ 600/mês
        store.incomeSources = [
            IncomeSource(
                name: "Salário CLT",
                kind: .fixedSalary,
                grossAmount: 6_000.0,
                netAmount: 5_000.0,
                paymentDay: 5,
                frequency: .monthly,
                payerName: "Empresa"
            )
        ]
        let incomeCat = store.fallbackCategoryId(for: .income)
        let fixedCat = store.fallbackCategoryId(for: .expense)
        store.transactions = [
            FinancialTransaction(
                name: "Salário",
                amount: 5_000.0,
                date: date(year: 2026, month: 12, day: 5),
                type: .income,
                isPaid: true,
                categoryId: incomeCat,
                accountId: account.id,
                recurrenceMode: .recurring,
                recurrenceFrequency: .monthly
            ),
            FinancialTransaction(
                name: "Aluguel + Contas Fixas",
                amount: 4_400.0,
                date: date(year: 2026, month: 12, day: 6),
                type: .expense,
                isPaid: true,
                categoryId: fixedCat,
                accountId: account.id,
                recurrenceMode: .recurring,
                recurrenceFrequency: .monthly
            )
        ]
        store.invalidateDerivedCaches()

        // Usuário pede R$ 3.000 em 2x (R$ 1.500/mês > sobra de R$ 600/mês); menor parcelamento saudável = 5x de R$ 600
        let query = AffordabilityQuery(
            itemName: "iPhone 14 Pro",
            amount: Decimal(3000),
            preferredMethod: .creditCard,
            installments: 2,
            targetDate: refNow
        )

        let report = AffordabilityEngine.evaluate(query: query, store: store, referenceNow: refNow)

        XCTAssertTrue(report.creditCardOption.isViable)
        XCTAssertEqual(report.creditCardOption.recommendedCard?.cardId, cardBest.id)
        XCTAssertEqual(report.creditCardOption.recommendedCard?.isOnOrAfterBestDay, true)
        XCTAssertEqual(report.creditCardOption.recommendedInstallments, 5)
        XCTAssertEqual(report.creditCardOption.regularInstallmentAmount, Decimal(600))
        XCTAssertEqual(report.verdict, .approvedWithCaution)
    }

    // MARK: - 3. Simulação de Financiamento Impactando DTI

    func testFinancingSimulationImpactsDTIAndRejectsWhenExceedingSafeThreshold() {
        let store = makeIsolatedStore()
        let refNow = date(year: 2026, month: 12, day: 5)
        store.simulatedCurrentDate = refNow

        let account = BankAccount(name: "Conta", initialBalance: 3_000.0)
        store.accounts = [account]
        let incCat = store.fallbackCategoryId(for: .income)
        let expCat = store.fallbackCategoryId(for: .expense)

        let existingLoan = CreditContract(
            kind: .loan,
            name: "Empréstimo Atual",
            totalContractedAmount: 24_000.0,
            outstandingBalance: 18_000.0,
            installmentAmount: 1_200.0,
            billingDay: 10,
            totalInstallments: 24,
            monthlyInterestRate: 1.5,
            startDate: date(year: 2026, month: 6, day: 10),
            accountId: account.id,
            categoryId: expCat
        )
        store.contracts = [existingLoan]
        store.transactions = [
            FinancialTransaction(
                name: "Salário Mensal",
                amount: 6_000.0,
                date: date(year: 2026, month: 12, day: 5),
                type: .income,
                isPaid: true,
                categoryId: incCat,
                accountId: account.id
            ),
            FinancialTransaction(
                name: "Parcela Empréstimo Atual",
                amount: 1_200.0,
                date: date(year: 2026, month: 12, day: 10),
                type: .expense,
                isPaid: false,
                categoryId: expCat,
                accountId: account.id,
                linkedContractId: existingLoan.id
            )
        ]
        store.invalidateDerivedCaches()

        // Financiar R$ 80.000 em 48x a 1,49% a.m. -> parcela ~ R$ 2.348,89 -> DTI projetado ~ 59,1% (> 35%)
        let query = AffordabilityQuery(
            itemName: "Carro Seminovo",
            amount: Decimal(80_000),
            preferredMethod: .financing,
            installments: 48,
            targetDate: refNow,
            monthlyInterestRatePercent: Decimal(string: "1.49")
        )

        let report = AffordabilityEngine.evaluate(query: query, store: store, referenceNow: refNow)

        XCTAssertNotNil(report.financingOption)
        if let fin = report.financingOption {
            XCTAssertFalse(fin.isViable)
            XCTAssertEqual(fin.currentDTIPercent, Decimal(20))
            XCTAssertTrue(fin.projectedDTIPercent > Decimal(50))
        }
        XCTAssertEqual(report.verdict, .notRecommended)
        XCTAssertFalse(report.rejectionReasons.isEmpty)
    }

    // MARK: - 4. Veredito Negativo Detalhando Orçamento Comprometido

    func testNegativeVerdictDetailsCompromisedCategoryBudget() {
        let store = makeIsolatedStore()
        let refNow = date(year: 2026, month: 12, day: 10)
        store.simulatedCurrentDate = refNow

        let account = BankAccount(name: "Conta", initialBalance: 150.0)
        store.accounts = [account]

        let leisureCat = store.categories.first(where: { $0.type == .expense && $0.name.localizedCaseInsensitiveContains("Lazer") })
            ?? store.categories.first(where: { $0.type == .expense })!

        // Define teto mensal de R$ 500 para Lazer e já tem R$ 350 gastos
        store.provisions = [
            CategoryProvision(
                categoryId: leisureCat.id,
                year: 2026,
                month: 12,
                estimatedAmount: 500.0
            )
        ]
        store.transactions = [
            FinancialTransaction(
                name: "Show",
                amount: 350.0,
                date: date(year: 2026, month: 12, day: 4),
                type: .expense,
                isPaid: true,
                categoryId: leisureCat.id,
                accountId: account.id
            )
        ]
        store.invalidateDerivedCaches()

        // Compra de R$ 400 em Lazer -> gasto projetado R$ 750 (estouro de R$ 250) + caixa insuficiente
        let query = AffordabilityQuery(
            itemName: "Ingresso Festival",
            amount: Decimal(400),
            preferredMethod: .cash,
            targetDate: refNow,
            categoryId: leisureCat.id
        )

        let report = AffordabilityEngine.evaluate(query: query, store: store, referenceNow: refNow)

        XCTAssertEqual(report.verdict, .notRecommended)
        let catImpact = report.budgetImpacts.first(where: { $0.kind == "categoria" })
        XCTAssertNotNil(catImpact)
        XCTAssertEqual(catImpact?.overrunAmount, Decimal(250))
        XCTAssertTrue(report.rejectionReasons.contains(where: { $0.contains(leisureCat.name) }))
    }

    // MARK: - 5. ProductLinkExtractor: JSON-LD, OpenGraph, Regex e Fallback Sem Preço

    func testProductLinkExtractorJSONLDOpenGraphRegexAndGracefulFallback() {
        // 5A. JSON-LD (@type: Product + offers.price)
        let jsonLDHTML = """
        <html>
        <head>
            <script type="application/ld+json">
            {
              "@context": "https://schema.org/",
              "@type": "Product",
              "name": "Apple iPhone 15 128GB Preto",
              "offers": {
                "@type": "Offer",
                "priceCurrency": "BRL",
                "price": "4899.90"
              }
            }
            </script>
        </head>
        <body></body>
        </html>
        """
        let resJSONLD = ProductLinkExtractor.parseHTML(jsonLDHTML, url: URL(string: "https://www.amazon.com.br/dp/B0CHX1W1XY")!)
        XCTAssertEqual(resJSONLD.source, .jsonLD)
        XCTAssertEqual(resJSONLD.title, "Apple iPhone 15 128GB Preto")
        XCTAssertEqual(resJSONLD.priceBRL, Decimal(string: "4899.90"))
        XCTAssertNil(resJSONLD.blockedReason)

        // 5B. OpenGraph Meta Tags
        let ogHTML = """
        <html>
        <head>
            <meta property="og:title" content="Fone Sony WH-1000XM5 | Mercado Livre" />
            <meta property="product:price:amount" content="2.199,00" />
        </head>
        <body></body>
        </html>
        """
        let resOG = ProductLinkExtractor.parseHTML(ogHTML, url: URL(string: "https://produto.mercadolivre.com.br/MLB-999-fone-sony")!)
        XCTAssertEqual(resOG.source, .openGraph)
        XCTAssertEqual(resOG.title, "Fone Sony WH-1000XM5")
        XCTAssertEqual(resOG.priceBRL, Decimal(2199))

        // 5C. Regex Fallback em R$ (ignorando "10x de R$ ...")
        let regexHTML = """
        <html>
        <head><title>Mouse Logitech MX Master 3S - KaBuM!</title></head>
        <body>
            <p>Em até 10x de R$ 65,00 sem juros</p>
            <div class="price">R$ 549,90 à vista no PIX</div>
        </body>
        </html>
        """
        let resRegex = ProductLinkExtractor.parseHTML(regexHTML, url: URL(string: "https://www.kabum.com.br/produto/12345/mouse-logitech")!)
        XCTAssertEqual(resRegex.source, .regexFallback)
        XCTAssertEqual(resRegex.title, "Mouse Logitech MX Master 3S")
        XCTAssertEqual(resRegex.priceBRL, Decimal(string: "549.90"))

        // 5D. Fallback Gracioso quando não há preço / página anti-bot
        let noPriceHTML = """
        <html>
        <head><title>Cadeira Ergonômica Office Pro</title></head>
        <body><p>Consulte disponibilidade na sua região.</p></body>
        </html>
        """
        let resPartial = ProductLinkExtractor.parseHTML(noPriceHTML, url: URL(string: "https://loja.exemplo.com.br/cadeira-ergonomica-office-pro")!)
        XCTAssertEqual(resPartial.source, .partialNoPrice)
        XCTAssertEqual(resPartial.title, "Cadeira Ergonômica Office Pro")
        XCTAssertNil(resPartial.priceBRL)
        XCTAssertNotNil(resPartial.blockedReason)

        let captchaHTML = """
        <html><body>Digite os caracteres que você vê abaixo (opfcaptcha)</body></html>
        """
        let resBlocked = ProductLinkExtractor.parseHTML(captchaHTML, url: URL(string: "https://www.amazon.com.br/Notebook-Apple-MacBook-Air-M3/dp/B0CX23V2ZK")!)
        XCTAssertEqual(resBlocked.source, .blocked)
        XCTAssertNil(resBlocked.priceBRL)
        XCTAssertNotNil(resBlocked.title) // Extraído do slug da URL
        XCTAssertNotNil(resBlocked.blockedReason)
    }

    // MARK: - 6. Fluxo Conversacional Multi-Turno: Slot-Filling -> Relatório -> Confirmação Explícita

    func testConversationalSlotFillingAndExplicitDraftConfirmationCommit() async {
        let store = makeIsolatedStore()
        let refNow = date(year: 2026, month: 12, day: 5)
        store.simulatedCurrentDate = refNow

        let account = BankAccount(name: "Conta Nubank", initialBalance: 4_000.0)
        store.accounts = [account]
        store.invalidateDerivedCaches()

        let orchestrator = AIChatOrchestrator(registry: AIToolRegistry())
        orchestrator.forceDeterministicFallbackForTesting = true

        // Turno 1: Pergunta sem valor -> IA pede apenas o valor sem rodar cálculo prematuro
        let turn1 = await orchestrator.processTurnWithThinking(
            userPrompt: "Posso fazer uma compra à vista hoje?",
            store: store,
            modelLabel: "Teste Local",
            isThinkingEnabled: false
        )
        XCTAssertNil(turn1.affordabilityReport)
        XCTAssertTrue(turn1.responseMarkdown.localizedCaseInsensitiveContains("valor"))
        XCTAssertEqual(store.transactions.count, 0)

        // Turno 2: Usuário responde apenas "R$ 850" -> preenche slot e gera AffordabilityReport aprovado
        let turn2 = await orchestrator.processTurnWithThinking(
            userPrompt: "R$ 850",
            store: store,
            modelLabel: "Teste Local",
            isThinkingEnabled: false
        )
        XCTAssertNotNil(turn2.affordabilityReport)
        XCTAssertEqual(turn2.affordabilityReport?.verdict, .approved)
        XCTAssertEqual(turn2.affordabilityReport?.query.amount, Decimal(850))
        XCTAssertEqual(store.transactions.count, 0) // Read-only preservado!

        // Turno 3: Usuário aceita lançar -> gera Card de Confirmação (ainda sem gravar transação!)
        let turn3 = await orchestrator.processTurnWithThinking(
            userPrompt: "Lançar compra recomendada",
            store: store,
            modelLabel: "Teste Local",
            isThinkingEnabled: false
        )
        XCTAssertNotNil(turn3.affordabilityDraft)
        XCTAssertEqual(turn3.affordabilityDraft?.isCommitted, false)
        XCTAssertEqual(store.transactions.count, 0)

        // Confirmação explícita no Card ("Confirmar e Lançar") -> grava a transação no store com o link nas notas
        if var draft = turn3.affordabilityDraft {
            draft.productURLString = "https://www.kabum.com.br/produto/999"
            let msg = ChatMessage(role: .assistant, content: turn3.responseMarkdown, affordabilityDraft: draft)
            store.chatHistory.append(msg)

            let created = store.commitAffordabilityDraft(draft, inMessageId: msg.id)
            XCTAssertEqual(created.count, 1)
            XCTAssertEqual(store.transactions.count, 1)
            XCTAssertEqual(created.first?.amount ?? 0, 850.0, accuracy: 0.01)
            XCTAssertTrue(created.first?.details.contains("https://www.kabum.com.br/produto/999") == true)
            XCTAssertEqual(store.chatHistory.last?.affordabilityDraft?.isCommitted, true)
        }
    }
}
