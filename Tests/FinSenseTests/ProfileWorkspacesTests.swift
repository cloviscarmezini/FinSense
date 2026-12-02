import XCTest
@testable import FinSense

@MainActor
final class ProfileWorkspacesTests: XCTestCase {

    private func makeIsolatedStore() -> FinancialDataStore {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("FinSenseProfileTests_\(UUID().uuidString)")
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

    // MARK: - 1. Provisionamento Desacoplado

    func testSecondaryProfileCreationProvisionsDecoupledInternalWalletWithZeroBalanceAndZeroTransactions() {
        let store = makeIsolatedStore()
        XCTAssertTrue(store.isActiveProfileMain)
        XCTAssertEqual(store.transactions.count, 0)

        let brenda = store.createSecondaryProfile(
            name: "Brenda",
            icon: "heart.fill",
            accentColorHex: "#F472B6"
        )

        XCTAssertFalse(brenda.isMain)
        XCTAssertNotNil(brenda.internalAccountId)
        XCTAssertEqual(store.transactions.count, 0, "Criação de perfil não deve gerar transações automáticas.")

        let wallet = store.internalWalletAccount(for: brenda.id)
        XCTAssertNotNil(wallet)
        XCTAssertEqual(wallet?.profileId, brenda.id)
        XCTAssertEqual(wallet?.initialBalance ?? -1, 0.0, accuracy: 0.001)
        XCTAssertEqual(store.currentBalance(forAccount: wallet!.id), 0.0, accuracy: 0.001)

        // Saldo global não muda e perfil ativo só muda quando solicitado explicitamente
        XCTAssertTrue(store.isActiveProfileMain)
        store.switchActiveProfile(to: brenda.id)
        XCTAssertEqual(store.activeProfile.id, brenda.id)
        XCTAssertEqual(store.activeAccounts.map(\.id), [wallet!.id])
        XCTAssertEqual(store.totalCheckingBalanceNow, 0.0, accuracy: 0.001)
    }

    // MARK: - 2. Isolamento Total entre Sub-Ledgers (Saldos, Orçamentos, Vale Intramês e Analytics)

    func testSecondaryProfileIsCompletelyIsolatedFromGlobalBalancesBudgetsIntraMonthAndAnalytics() {
        let store = makeIsolatedStore()
        let refDate = date(year: 2026, month: 12, day: 5)
        store.simulatedCurrentDate = refDate
        store.selectedMonth = refDate

        let globalAcc = BankAccount(name: "Conta Itaú Casa", initialBalance: 5_000.0, profileId: store.mainProfileId)
        store.accounts.append(globalAcc)
        let foodCatId = store.fallbackCategoryId(for: .expense)

        // Provisão de R$ 1.000,00 no perfil Global
        store.setCategoryProvision(categoryId: foodCatId, estimatedAmount: 1_000.0, for: refDate, repeatForFutureMonths: false)

        // Cria perfil secundário e muda para ele
        let clovis = store.createSecondaryProfile(name: "Clovis", icon: "person.fill", accentColorHex: "#818CF8")
        store.switchActiveProfile(to: clovis.id)

        // Categorias permanecem compartilhadas entre os perfis
        XCTAssertNotNil(store.category(for: foodCatId))

        let clovisWalletId = store.internalWalletAccount(for: clovis.id)!.id
        // Despesa pesada de R$ 2.500 e provisão local de R$ 400 dentro de Clovis
        _ = store.createTransaction(
            name: "Viagem Solo",
            amount: 2_500.0,
            date: refDate,
            type: .expense,
            isPaid: true,
            categoryId: foodCatId,
            accountId: clovisWalletId,
            referenceNow: refDate,
            profileId: clovis.id
        )
        store.setCategoryProvision(categoryId: foodCatId, estimatedAmount: 400.0, for: refDate, repeatForFutureMonths: false)

        XCTAssertEqual(store.totalCheckingBalanceNow, -2_500.0, accuracy: 0.01)
        XCTAssertEqual(store.monthlyExpense(for: refDate), 2_500.0, accuracy: 0.01)
        XCTAssertEqual(store.totalRemainingProvision(for: refDate, referenceNow: refDate), 0.0, accuracy: 0.01) // Teto local de 400 totalmente consumido

        // Volta para o Global ("Casa"): NENHUM vazamento do perfil secundário!
        store.switchActiveProfile(to: store.mainProfileId)
        XCTAssertEqual(store.totalCheckingBalanceNow, 5_000.0, accuracy: 0.01)
        XCTAssertEqual(store.monthlyExpense(for: refDate), 0.0, accuracy: 0.01)
        XCTAssertEqual(store.totalRemainingProvision(for: refDate, referenceNow: refDate), 1_000.0, accuracy: 0.01)

        let globalIntra = store.buildIntraMonthCashFlowAnalysis(for: refDate, referenceNow: refDate)
        XCTAssertEqual(globalIntra.alertLevel, .none)
        XCTAssertEqual(globalIntra.closingBalance, 5_000.0, accuracy: 0.01)

        let analyticsRange = (start: date(year: 2026, month: 12, day: 1, hour: 0), end: date(year: 2026, month: 12, day: 31, hour: 23))
        let globalAnalyticsTxs = MultidimensionalAnalyticsEngine.filteredTransactions(
            in: analyticsRange,
            filter: AnalyticsFilterState(),
            store: store
        )
        XCTAssertTrue(globalAnalyticsTxs.isEmpty, "Despesas de perfil secundário não devem aparecer no Analytics do perfil Global.")
    }

    // MARK: - 3. Repasse Global -> Perfil (Previsto vs Pago)

    func testBidirectionalGlobalToProfileTransferPendingAndSettledStates() {
        let store = makeIsolatedStore()
        let refDate = date(year: 2026, month: 12, day: 10)
        store.simulatedCurrentDate = refDate
        store.selectedMonth = refDate

        let globalAcc = BankAccount(name: "Conta Corrente Casa", initialBalance: 4_000.0, profileId: store.mainProfileId)
        store.accounts.append(globalAcc)
        let expCatId = store.fallbackCategoryId(for: .expense)
        let clovis = store.createSecondaryProfile(name: "Clovis")
        let clovisWallet = store.internalWalletAccount(for: clovis.id)!

        // Repasse inicialmente pendente (Previsto) de R$ 1.500,00
        let pairs = store.createProfileTransfer(
            fromSourceProfileId: store.mainProfileId,
            toTargetProfileId: clovis.id,
            name: "Mesada Dezembro",
            amount: 1_500.0,
            date: refDate,
            firstOccurrencePaid: false,
            categoryId: expCatId,
            sourceAccountId: globalAcc.id,
            recurrenceMode: .single,
            referenceNow: refDate
        )

        XCTAssertEqual(pairs.count, 1)
        let sourceTx = pairs[0].source
        let mirrorTx = pairs[0].mirror
        XCTAssertEqual(sourceTx.linkedProfileTransactionId, mirrorTx.id)
        XCTAssertEqual(mirrorTx.linkedProfileTransactionId, sourceTx.id)
        XCTAssertEqual(sourceTx.transactionOrigin, .profileTransfer)
        XCTAssertEqual(mirrorTx.transactionOrigin, .profileTransfer)

        // No Global: impacta despesa prevista do mês, mas conta continua com 4.000 até pagar
        XCTAssertEqual(store.monthlyExpense(for: refDate), 1_500.0, accuracy: 0.01)
        XCTAssertEqual(store.totalCheckingBalanceNow, 4_000.0, accuracy: 0.01)
        XCTAssertEqual(store.accumulatedConsolidatedBalance(throughMonth: refDate, includeProjectedUnpaid: true), 2_500.0, accuracy: 0.01)

        // No Perfil de destino ("Clovis"): aparece como Previsto (+1.500 pendente), carteira realizada segue R$ 0,00
        store.switchActiveProfile(to: clovis.id)
        XCTAssertEqual(store.monthlyPendingIncome(for: refDate), 1_500.0, accuracy: 0.01)
        XCTAssertEqual(store.totalCheckingBalanceNow, 0.0, accuracy: 0.01)

        // Confirma pagamento/repasse pelo Global
        store.switchActiveProfile(to: store.mainProfileId)
        XCTAssertTrue(store.toggleTransactionPaid(sourceTx.id, referenceNow: refDate))

        XCTAssertEqual(store.totalCheckingBalanceNow, 2_500.0, accuracy: 0.01)
        store.switchActiveProfile(to: clovis.id)
        XCTAssertEqual(store.totalCheckingBalanceNow, 1_500.0, accuracy: 0.01)
        XCTAssertEqual(store.currentBalance(forAccount: clovisWallet.id), 1_500.0, accuracy: 0.01)
        XCTAssertEqual(store.monthlyReceivedIncome(for: refDate), 1_500.0, accuracy: 0.01)
    }

    // MARK: - 4. Devolução Perfil -> Global

    func testBidirectionalReturnFromSecondaryProfileToGlobalAccount() {
        let store = makeIsolatedStore()
        let refDate = date(year: 2026, month: 12, day: 12)
        store.simulatedCurrentDate = refDate

        let globalAcc = BankAccount(name: "Itaú Principal", initialBalance: 2_000.0, profileId: store.mainProfileId)
        store.accounts.append(globalAcc)
        let expCatId = store.fallbackCategoryId(for: .expense)
        let brenda = store.createSecondaryProfile(name: "Brenda")
        let brendaWallet = store.internalWalletAccount(for: brenda.id)!

        // Primeiro envia R$ 1.000 do Global para Brenda (já pago)
        _ = store.createProfileTransfer(
            toTargetProfileId: brenda.id,
            name: "Verba Mensal",
            amount: 1_000.0,
            date: refDate,
            firstOccurrencePaid: true,
            categoryId: expCatId,
            sourceAccountId: globalAcc.id,
            referenceNow: refDate
        )
        XCTAssertEqual(store.currentBalance(forAccount: globalAcc.id), 1_000.0, accuracy: 0.01)
        XCTAssertEqual(store.currentBalance(forAccount: brendaWallet.id), 1_000.0, accuracy: 0.01)

        // Agora Brenda devolve R$ 350 para o Global
        let returnPairs = store.createReturnToGlobalTransfer(
            fromProfileId: brenda.id,
            toGlobalAccountId: globalAcc.id,
            name: "Devolução Sobra",
            amount: 350.0,
            date: refDate,
            firstOccurrencePaid: true,
            categoryId: expCatId,
            referenceNow: refDate
        )
        XCTAssertEqual(returnPairs.count, 1)

        // Carteira Brenda fica com R$ 650,00; Itaú Global sobe para R$ 1.350,00 atomicamente
        XCTAssertEqual(store.currentBalance(forAccount: brendaWallet.id), 650.0, accuracy: 0.01)
        XCTAssertEqual(store.currentBalance(forAccount: globalAcc.id), 1_350.0, accuracy: 0.01)
    }

    // MARK: - 5. Propagação Atômica de Edição, Estorno e Exclusão

    func testAtomicPropagationOnEditReversalAndDeletionAcrossMirroredTransactions() {
        let store = makeIsolatedStore()
        let refDate = date(year: 2026, month: 12, day: 15)
        let newDate = date(year: 2026, month: 12, day: 14)
        store.simulatedCurrentDate = refDate

        let globalAcc = BankAccount(name: "Banco Global", initialBalance: 3_000.0, profileId: store.mainProfileId)
        store.accounts.append(globalAcc)
        let catId = store.fallbackCategoryId(for: .expense)
        let clovis = store.createSecondaryProfile(name: "Clovis")
        let clovisWallet = store.internalWalletAccount(for: clovis.id)!

        let pairs = store.createProfileTransfer(
            toTargetProfileId: clovis.id,
            name: "Repasse Recorrente",
            amount: 500.0,
            date: refDate,
            firstOccurrencePaid: true,
            categoryId: catId,
            sourceAccountId: globalAcc.id,
            recurrenceMode: .repeated,
            installmentsOrMonthsCount: 3,
            referenceNow: refDate
        )
        XCTAssertEqual(pairs.count, 3)

        // Edita 1ª ocorrência para R$ 750,00 em nova data
        var editedFirst = pairs[0].source
        editedFirst.amount = 750.0
        editedFirst.date = newDate
        store.updateTransaction(editedFirst, scope: .onlyThis, referenceNow: refDate)

        let updatedMirror = store.transactions.first(where: { $0.id == pairs[0].mirror.id })
        XCTAssertEqual(updatedMirror?.amount ?? 0, 750.0, accuracy: 0.01)
        XCTAssertTrue(Calendar.current.isDate(updatedMirror!.date, inSameDayAs: newDate))
        XCTAssertEqual(store.currentBalance(forAccount: clovisWallet.id), 750.0, accuracy: 0.01)

        // Estorna o pagamento (volta para pendente em ambos os perfis)
        XCTAssertTrue(store.toggleTransactionPaid(pairs[0].source.id, referenceNow: refDate))
        let reversedMirror = store.transactions.first(where: { $0.id == pairs[0].mirror.id })
        XCTAssertEqual(reversedMirror?.isPaid, false)
        XCTAssertEqual(store.currentBalance(forAccount: globalAcc.id), 3_000.0, accuracy: 0.01)
        XCTAssertEqual(store.currentBalance(forAccount: clovisWallet.id), 0.0, accuracy: 0.01)

        // Exclui toda a série pela ponta secundária -> remove todas as 6 transações pareadas atomicamente
        store.deleteTransaction(pairs[0].mirror.id, scope: .allInSeries)
        XCTAssertTrue(store.transactions.isEmpty)
    }

    // MARK: - 7. Saldo Previsto do Fim do Mês isolado por perfil

    func testProjectedMonthEndBalanceIsIsolatedPerProfile() {
        let store = makeIsolatedStore()
        let refDate = date(year: 2026, month: 12, day: 5)
        store.simulatedCurrentDate = refDate
        store.selectedMonth = refDate

        let globalAcc = BankAccount(name: "Global", initialBalance: 5_000.0, profileId: store.mainProfileId)
        store.accounts.append(globalAcc)
        let catId = store.fallbackCategoryId(for: .expense)
        let clovis = store.createSecondaryProfile(name: "Clovis")
        let wallet = store.internalWalletAccount(for: clovis.id)!

        let globalKPI = store.buildUnifiedFinancialKPISummary(referenceDate: refDate, isAnnual: false)
        XCTAssertEqual(globalKPI.balanceIfAllBudgetsConsumed, 5_000.0, accuracy: 0.01)

        store.switchActiveProfile(to: clovis.id)
        let emptyKPI = store.buildUnifiedFinancialKPISummary(referenceDate: refDate, isAnnual: false)
        XCTAssertEqual(emptyKPI.balanceIfAllBudgetsConsumed, 0.0, accuracy: 0.01)
        XCTAssertEqual(emptyKPI.projectedAccountBalance, 0.0, accuracy: 0.01)

        _ = store.createTransaction(
            name: "Gasto Perfil", amount: 300.0, date: refDate, type: .expense, isPaid: true,
            categoryId: catId, accountId: wallet.id, referenceNow: refDate, profileId: clovis.id
        )
        let kpi = store.buildUnifiedFinancialKPISummary(referenceDate: refDate, isAnnual: false)
        XCTAssertEqual(kpi.balanceIfAllBudgetsConsumed, -300.0, accuracy: 0.01)

        store.switchActiveProfile(to: store.mainProfileId)
        let globalAfter = store.buildUnifiedFinancialKPISummary(referenceDate: refDate, isAnnual: false)
        XCTAssertEqual(globalAfter.balanceIfAllBudgetsConsumed, 5_000.0, accuracy: 0.01)
    }

    // MARK: - 6. Migração Legada Segura & Exportação/Importação

    func testLegacyMigrationAndFullArchiveRoundTripPreserveProfiles() throws {
        let store = makeIsolatedStore()
        let refDate = date(year: 2026, month: 12, day: 1)

        // Simula base legada sem nenhum perfil nem profileId definido
        let legacyAcc = BankAccount(name: "Conta Antiga", initialBalance: 1_234.56)
        let catId = store.fallbackCategoryId(for: .expense)
        let legacyTx = FinancialTransaction(
            name: "Compra Legada",
            amount: 100.0,
            date: refDate,
            type: .expense,
            isPaid: true,
            categoryId: catId,
            accountId: legacyAcc.id
        )
        let legacyProv = CategoryProvision(categoryId: catId, year: 2026, month: 12, estimatedAmount: 500.0)
        store.profiles = []
        store.accounts = [legacyAcc]
        store.transactions = [legacyTx]
        store.provisions = [legacyProv]

        XCTAssertTrue(store.migrateLegacyDataToMainProfileIfNeeded())
        XCTAssertEqual(store.profiles.count, 1)
        XCTAssertEqual(store.mainProfile.isMain, true)
        XCTAssertEqual(store.accounts.first?.profileId, store.mainProfileId)
        XCTAssertEqual(store.transactions.first?.profileId, store.mainProfileId)
        XCTAssertEqual(store.provisions.first?.profileId, store.mainProfileId)

        // Adiciona perfil secundário e exporta pacote completo
        let childProfile = store.createSecondaryProfile(name: "Projeto", icon: "briefcase.fill", accentColorHex: "#38BDF8")
        guard let archiveData = store.exportFullDatabaseArchive(compress: true) else {
            XCTFail("Falha ao exportar arquivo completo.")
            return
        }

        // Importa em uma segunda base limpa e verifica integridade dos perfis
        let targetStore = makeIsolatedStore()
        let package = try targetStore.prepareDatabaseImportPackage(from: archiveData)
        let result = targetStore.executeSelectiveDatabaseImportSync(
            package: package,
            selectedTargets: Set(ExportDataTarget.allCases)
        )
        XCTAssertGreaterThan(result.totalImportedItems, 0)
        XCTAssertTrue(targetStore.profiles.contains(where: { $0.id == childProfile.id && !$0.isMain && $0.name == "Projeto" }))
    }

    func testCrossStoreExportImportRemapsMainProfileAndPreservesTransferLinks() throws {
        let src = makeIsolatedStore()
        let refDate = date(year: 2026, month: 12, day: 5)
        let globalAcc = BankAccount(name: "Conta Casa", initialBalance: 2_000.0, profileId: src.mainProfileId)
        src.accounts.append(globalAcc)
        let catId = src.fallbackCategoryId(for: .expense)
        let child = src.createSecondaryProfile(name: "Clovis")
        _ = src.createProfileTransfer(
            toTargetProfileId: child.id,
            name: "Repasse Backup",
            amount: 450.0,
            date: refDate,
            firstOccurrencePaid: true,
            categoryId: catId,
            sourceAccountId: globalAcc.id,
            referenceNow: refDate
        )
        src.setCategoryProvision(categoryId: catId, estimatedAmount: 800.0, for: refDate, repeatForFutureMonths: false)

        let archive = try XCTUnwrap(src.exportFullDatabaseArchive(compress: true))

        // Base destino já possui seu próprio Perfil Principal com UUID distinto
        let dst = makeIsolatedStore()
        let dstMainId = dst.mainProfileId
        XCTAssertNotEqual(dstMainId, src.mainProfileId)

        let pkg = try dst.prepareDatabaseImportPackage(from: archive)
        _ = dst.executeSelectiveDatabaseImportSync(package: pkg, selectedTargets: Set(ExportDataTarget.allCases))

        // Deve manter exatamente 1 perfil principal (sem duplicar "Casa") e 1 secundário "Clovis"
        XCTAssertEqual(dst.profiles.filter(\.isMain).count, 1)
        XCTAssertEqual(dst.mainProfileId, dstMainId)
        XCTAssertEqual(dst.secondaryProfiles.count, 1)
        XCTAssertEqual(dst.secondaryProfiles.first?.name, "Clovis")

        // Saldo do Global e do secundário preservados após importação
        XCTAssertEqual(dst.totalCheckingBalanceNow, 1_550.0, accuracy: 0.01)
        dst.switchActiveProfile(to: dst.secondaryProfiles[0].id)
        XCTAssertEqual(dst.totalCheckingBalanceNow, 450.0, accuracy: 0.01)
        XCTAssertEqual(dst.activeTransactions.first?.profileId, dst.secondaryProfiles[0].id)
        XCTAssertNotNil(dst.activeTransactions.first?.linkedProfileTransactionId)
    }

    func testResetProfilesAndProfileFilteredSelectiveImport() throws {
        let src = makeIsolatedStore()
        let refDate = date(year: 2026, month: 12, day: 5)
        let globalAcc = BankAccount(name: "Conta Casa", initialBalance: 2_000.0, profileId: src.mainProfileId)
        src.accounts.append(globalAcc)
        let catId = src.fallbackCategoryId(for: .expense)

        let pClovis = src.createSecondaryProfile(name: "Clovis")
        let pBrenda = src.createSecondaryProfile(name: "Brenda")
        let wClovis = src.internalWalletAccount(for: pClovis.id)!
        let wBrenda = src.internalWalletAccount(for: pBrenda.id)!

        _ = src.createTransaction(
            name: "Mercado Casa", amount: 200.0, date: refDate, type: .expense, isPaid: true,
            categoryId: catId, accountId: globalAcc.id, referenceNow: refDate, profileId: src.mainProfileId
        )
        _ = src.createTransaction(
            name: "Almoço Clovis", amount: 80.0, date: refDate, type: .expense, isPaid: true,
            categoryId: catId, accountId: wClovis.id, referenceNow: refDate, profileId: pClovis.id
        )
        _ = src.createTransaction(
            name: "Livro Brenda", amount: 50.0, date: refDate, type: .expense, isPaid: true,
            categoryId: catId, accountId: wBrenda.id, referenceNow: refDate, profileId: pBrenda.id
        )

        // 1. Exporta tudo (incluindo todos os perfis)
        let exportedJSON = try XCTUnwrap(src.exportGranularDatabaseJSON())

        // 2. Importa selecionando apenas o perfil "Clovis"
        let dst = makeIsolatedStore()
        let pkg = try dst.prepareDatabaseImportPackage(from: exportedJSON)
        XCTAssertEqual(pkg.availableProfiles.count, 3)
        XCTAssertEqual(pkg.transactionCount(forProfile: pClovis), 1)
        XCTAssertEqual(pkg.transactionCount(forProfile: pBrenda), 1)

        _ = dst.executeSelectiveDatabaseImportSync(
            package: pkg,
            selectedTargets: Set(ExportDataTarget.allCases),
            selectedProfileIds: [pClovis.id]
        )

        // Apenas Clovis deve ter sido importado (além do perfil principal local)
        XCTAssertEqual(dst.secondaryProfiles.map(\.name), ["Clovis"])
        XCTAssertEqual(dst.transactions.count, 1)
        XCTAssertEqual(dst.transactions.first?.name, "Almoço Clovis")

        // 3. Recomeçar do zero deletando apenas os perfis secundários
        XCTAssertTrue(ResetDataTarget.allCases.contains(.profiles))
        dst.resetSelectedData([.profiles])
        XCTAssertTrue(dst.secondaryProfiles.isEmpty)
        XCTAssertTrue(dst.transactions.isEmpty)
        XCTAssertEqual(dst.activeProfileId, dst.mainProfileId)
    }

    func testImportMergesGlobalAccountAndNeverCreatesDuplicateGlobalAccount() throws {
        let src = makeIsolatedStore()
        let refDate = date(year: 2026, month: 12, day: 10)
        let srcGlobalAcc = BankAccount(name: "Conta Principal", bankPresetId: "itau", initialBalance: 1_000.0, profileId: src.mainProfileId)
        src.accounts.append(srcGlobalAcc)
        let catId = src.fallbackCategoryId(for: .expense)
        _ = src.createTransaction(
            name: "Compra Global", amount: 120.0, date: refDate, type: .expense, isPaid: true,
            categoryId: catId, accountId: srcGlobalAcc.id, referenceNow: refDate, profileId: src.mainProfileId
        )

        let exportedJSON = try XCTUnwrap(src.exportGranularDatabaseJSON())

        // Base destino já possui uma conta global "Conta Principal" com bankPresetId diferente (nil)
        let dst = makeIsolatedStore()
        let dstGlobalAcc = BankAccount(name: "Conta Principal", bankPresetId: nil, initialBalance: 500.0, profileId: dst.mainProfileId)
        dst.accounts.append(dstGlobalAcc)

        let pkg = try dst.prepareDatabaseImportPackage(from: exportedJSON)
        _ = dst.executeSelectiveDatabaseImportSync(package: pkg, selectedTargets: Set(ExportDataTarget.allCases))

        // Não deve criar segunda conta global nem segundo perfil principal
        XCTAssertEqual(dst.profiles.filter(\.isMain).count, 1)
        XCTAssertEqual(dst.accounts.count, 1)
        XCTAssertEqual(dst.accounts.first?.id, dstGlobalAcc.id)
        XCTAssertEqual(dst.transactions.first?.accountId, dstGlobalAcc.id)
        XCTAssertEqual(dst.transactions.first?.profileId, dst.mainProfileId)
    }
}
