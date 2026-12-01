import Foundation
import SwiftUI

// MARK: - Gestão de Perfis Financeiros Isolados (Workspaces) e Repasses Bidirecionais Desacoplados

extension FinancialDataStore {

    // MARK: - Acessores e Navegação de Perfis

    /// Perfil principal ("Casa" / Global). Sempre garantido após migração inicial.
    public var mainProfile: FinancialProfile {
        if let main = profiles.first(where: { $0.isMain }) {
            return main
        }
        return FinancialProfile(
            name: "Casa",
            icon: "house.fill",
            accentColorHex: "#2DD4BF",
            isMain: true,
            internalAccountId: nil,
            isArchived: false
        )
    }

    public var mainProfileId: UUID {
        mainProfile.id
    }

    /// Perfil atualmente selecionado pelo usuário na interface.
    public var activeProfile: FinancialProfile {
        if let current = profiles.first(where: { $0.id == activeProfileId && !$0.isArchived }) {
            return current
        }
        return mainProfile
    }

    public var isActiveProfileMain: Bool {
        activeProfile.isMain
    }

    // MARK: - Coleções Reativas Filtradas pelo Perfil Ativo (Sub-Ledger Isolado)

    public var activeAccounts: [BankAccount] {
        let targetId = activeProfile.id
        let fallbackMainId = mainProfileId
        return accounts.filter { ($0.profileId ?? fallbackMainId) == targetId }
    }

    public var activeAccountIds: Set<UUID> {
        Set(activeAccounts.map(\.id))
    }

    public var activeTransactions: [FinancialTransaction] {
        let targetId = activeProfile.id
        let fallbackMainId = mainProfileId
        return transactions.filter { ($0.profileId ?? fallbackMainId) == targetId }
    }

    public var activeProvisions: [CategoryProvision] {
        let targetId = activeProfile.id
        let fallbackMainId = mainProfileId
        return provisions.filter { ($0.profileId ?? fallbackMainId) == targetId }
    }

    public var activeBudgets: [CategoryProvision] {
        activeProvisions
    }

    public var activeCategoryQuotas: [CategoryQuotaRule] {
        let targetId = activeProfile.id
        let fallbackMainId = mainProfileId
        return categoryQuotas.filter { ($0.profileId ?? fallbackMainId) == targetId }
    }

    public var activeCreditCards: [CreditCard] {
        isActiveProfileMain ? creditCards : []
    }

    public var activeInvestments: [InvestmentItem] {
        isActiveProfileMain ? investments : []
    }

    public var activeContracts: [CreditContract] {
        isActiveProfileMain ? contracts : []
    }

    public var activeSinkingFunds: [SinkingFund] {
        isActiveProfileMain ? sinkingFunds : []
    }

    /// Perfis disponíveis para seleção na barra lateral (Principal primeiro, seguido pelos secundários ativos).
    public var selectableProfiles: [FinancialProfile] {
        let active = profiles.filter { !$0.isArchived }
        let main = active.filter(\.isMain)
        let secondary = active
            .filter { !$0.isMain }
            .sorted { $0.createdAt < $1.createdAt }
        return main + secondary
    }

    public var secondaryProfiles: [FinancialProfile] {
        profiles
            .filter { !$0.isMain && !$0.isArchived }
            .sorted { $0.createdAt < $1.createdAt }
    }

    public var archivedSecondaryProfiles: [FinancialProfile] {
        profiles
            .filter { !$0.isMain && $0.isArchived }
            .sorted { $0.createdAt < $1.createdAt }
    }

    public func profile(for id: UUID?) -> FinancialProfile? {
        guard let id else { return nil }
        return profiles.first(where: { $0.id == id })
    }

    /// Retorna a Carteira Interna provisionada para um perfil secundário (ou primeira conta do perfil).
    public func internalWalletAccount(for profileId: UUID) -> BankAccount? {
        if let prof = profile(for: profileId), let walletId = prof.internalAccountId,
           let wallet = accounts.first(where: { $0.id == walletId }) {
            return wallet
        }
        return accounts.first(where: { $0.profileId == profileId })
    }

    /// Alterna o perfil ativo e ajusta a tela atual caso o destino não faça parte do modo simplificado.
    public func switchActiveProfile(to profileId: UUID) {
        guard let target = profiles.first(where: { $0.id == profileId && !$0.isArchived }) else { return }
        if activeProfileId != target.id {
            activeProfileId = target.id
        }
        if !target.isMain {
            let allowedSecondaryDestinations: Set<SidebarDestination> = [
                .dashboard, .transactions, .analytics, .settings
            ]
            if !allowedSecondaryDestinations.contains(selectedDestination) {
                selectedDestination = .dashboard
            }
        }
        invalidateDerivedCaches()
    }

    // MARK: - Provisionamento Desacoplado e Ciclo de Vida de Perfis

    /// Cria um novo perfil secundário isolado e provisiona automaticamente sua Carteira Interna
    /// com saldo inicial `0,00`, sem gerar nenhuma transação automática.
    @discardableResult
    public func createSecondaryProfile(
        name: String,
        icon: String = "person.fill",
        accentColorHex: String = "#818CF8"
    ) -> FinancialProfile {
        _ = migrateLegacyDataToMainProfileIfNeeded()
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let safeName = trimmed.isEmpty ? "Novo Perfil" : trimmed
        let newProfileId = UUID()

        let wallet = BankAccount(
            name: "Carteira \(safeName)",
            bankPresetId: nil,
            customImagePath: nil,
            iconSymbol: "wallet.bifold.fill",
            colorHex: accentColorHex,
            initialBalance: 0.0,
            currencyCode: "BRL",
            profileId: newProfileId
        )

        let profile = FinancialProfile(
            id: newProfileId,
            name: safeName,
            icon: icon,
            accentColorHex: accentColorHex,
            isMain: false,
            internalAccountId: wallet.id,
            isArchived: false
        )

        accounts.append(wallet)
        profiles.append(profile)
        save()
        cloudSyncService?.recordLocalMutation(entityName: "financial_profiles", entityId: profile.id, operation: .upsert, entity: profile)
        cloudSyncService?.recordLocalMutation(entityName: "bank_accounts", entityId: wallet.id, operation: .upsert, entity: wallet)
        return profile
    }

    /// Atualiza nome, ícone e cor de um perfil (sincronizando a estética de sua carteira interna quando secundário).
    public func updateProfile(_ updated: FinancialProfile) {
        guard let idx = profiles.firstIndex(where: { $0.id == updated.id }) else { return }
        var clean = updated
        let trimmed = clean.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { clean.name = trimmed }
        clean.isMain = profiles[idx].isMain
        profiles[idx] = clean

        if !clean.isMain,
           let walletId = clean.internalAccountId,
           let accIdx = accounts.firstIndex(where: { $0.id == walletId }) {
            accounts[accIdx].name = "Carteira \(clean.name)"
            accounts[accIdx].colorHex = clean.accentColorHex
            cloudSyncService?.recordLocalMutation(entityName: "bank_accounts", entityId: walletId, operation: .upsert, entity: accounts[accIdx])
        }
        save()
        cloudSyncService?.recordLocalMutation(entityName: "financial_profiles", entityId: clean.id, operation: .upsert, entity: clean)
    }

    /// Arquiva um perfil secundário preservando todo o histórico e transações espelhadas.
    public func archiveProfile(_ profileId: UUID) {
        guard let idx = profiles.firstIndex(where: { $0.id == profileId && !$0.isMain }) else { return }
        profiles[idx].isArchived = true
        let archivedProfile = profiles[idx]
        if activeProfileId == profileId {
            switchActiveProfile(to: mainProfileId)
        } else {
            invalidateDerivedCaches()
        }
        save()
        cloudSyncService?.recordLocalMutation(entityName: "financial_profiles", entityId: archivedProfile.id, operation: .upsert, entity: archivedProfile)
    }

    /// Reativa um perfil secundário previamente arquivado.
    public func unarchiveProfile(_ profileId: UUID) {
        guard let idx = profiles.firstIndex(where: { $0.id == profileId && !$0.isMain }) else { return }
        profiles[idx].isArchived = false
        let restoredProfile = profiles[idx]
        _ = migrateLegacyDataToMainProfileIfNeeded()
        save()
        cloudSyncService?.recordLocalMutation(entityName: "financial_profiles", entityId: restoredProfile.id, operation: .upsert, entity: restoredProfile)
    }

    // MARK: - Repasse Bidirecional Desacoplado (Global ↔ Perfil)

    /// Cria um repasse **Global → Perfil Secundário** ("Destinar a um Perfil"):
    /// - No perfil Global: lança uma despesa na conta e categoria selecionadas (comportamento orçamentário normal).
    /// - No perfil de destino: espelha uma receita na Carteira Interna do perfil, vinculada atomicamente via `linkedProfileTransactionId`.
    /// Suporta lançamento único (`.single`), repetido mensal (`.repeated`) e recorrente contínuo (`.recurring`).
    @discardableResult
    public func createProfileTransfer(
        fromSourceProfileId sourceProfileId: UUID? = nil,
        toTargetProfileId targetProfileId: UUID,
        name: String,
        details: String = "",
        amount: Double,
        date: Date,
        firstOccurrencePaid: Bool = true,
        categoryId: UUID,
        sourceAccountId: UUID,
        recurrenceMode: TransactionRecurrenceMode = .single,
        recurrenceFrequency: RecurrenceFrequency = .monthly,
        installmentsOrMonthsCount: Int = 1,
        ignoreInConsolidated: Bool = false,
        currencyCode: String? = nil,
        exchangeRateToBRL: Double? = nil,
        referenceNow: Date? = nil
    ) -> [(source: FinancialTransaction, mirror: FinancialTransaction)] {
        _ = migrateLegacyDataToMainProfileIfNeeded()
        let resolvedSourceProfileId = sourceProfileId ?? mainProfileId
        guard targetProfileId != resolvedSourceProfileId,
              let targetProfile = profile(for: targetProfileId),
              !targetProfile.isArchived,
              let targetWallet = internalWalletAccount(for: targetProfileId) else {
            return []
        }

        let sourceProfileName = profile(for: resolvedSourceProfileId)?.name ?? "Global"
        return createPairedProfileTransferOccurrences(
            name: name,
            sourceDetails: details.isEmpty ? "Repasse para perfil \(targetProfile.name)" : details,
            mirrorDetails: details.isEmpty ? "Repasse recebido de \(sourceProfileName)" : details,
            amount: amount,
            date: date,
            firstOccurrencePaid: firstOccurrencePaid,
            categoryId: categoryId,
            sourceAccountId: sourceAccountId,
            sourceProfileId: resolvedSourceProfileId,
            mirrorAccountId: targetWallet.id,
            mirrorProfileId: targetProfileId,
            recurrenceMode: recurrenceMode,
            recurrenceFrequency: recurrenceFrequency,
            installmentsOrMonthsCount: installmentsOrMonthsCount,
            ignoreInConsolidated: ignoreInConsolidated,
            currencyCode: currencyCode,
            exchangeRateToBRL: exchangeRateToBRL,
            referenceNow: referenceNow
        )
    }

    /// Cria uma devolução **Perfil Secundário → Global** ("Devolver para Global"):
    /// - No perfil secundário: cria uma despesa na Carteira Interna do perfil.
    /// - No perfil Global: espelha uma receita na conta bancária global escolhida via `linkedProfileTransactionId`.
    /// Suporta lançamento único (`.single`), repetido mensal (`.repeated`) e recorrente contínuo (`.recurring`).
    @discardableResult
    public func createReturnToGlobalTransfer(
        fromProfileId sourceProfileId: UUID,
        toGlobalAccountId destinationGlobalAccountId: UUID,
        name: String,
        details: String = "",
        amount: Double,
        date: Date,
        firstOccurrencePaid: Bool = true,
        categoryId: UUID,
        recurrenceMode: TransactionRecurrenceMode = .single,
        recurrenceFrequency: RecurrenceFrequency = .monthly,
        installmentsOrMonthsCount: Int = 1,
        ignoreInConsolidated: Bool = false,
        currencyCode: String? = nil,
        exchangeRateToBRL: Double? = nil,
        referenceNow: Date? = nil
    ) -> [(source: FinancialTransaction, mirror: FinancialTransaction)] {
        _ = migrateLegacyDataToMainProfileIfNeeded()
        guard let sourceProfile = profile(for: sourceProfileId),
              !sourceProfile.isMain,
              let sourceWallet = internalWalletAccount(for: sourceProfileId),
              accounts.contains(where: { $0.id == destinationGlobalAccountId }) else {
            return []
        }

        return createPairedProfileTransferOccurrences(
            name: name,
            sourceDetails: details.isEmpty ? "Devolução para \(mainProfile.name)" : details,
            mirrorDetails: details.isEmpty ? "Devolução recebida de \(sourceProfile.name)" : details,
            amount: amount,
            date: date,
            firstOccurrencePaid: firstOccurrencePaid,
            categoryId: categoryId,
            sourceAccountId: sourceWallet.id,
            sourceProfileId: sourceProfileId,
            mirrorAccountId: destinationGlobalAccountId,
            mirrorProfileId: mainProfileId,
            recurrenceMode: recurrenceMode,
            recurrenceFrequency: recurrenceFrequency,
            installmentsOrMonthsCount: installmentsOrMonthsCount,
            ignoreInConsolidated: ignoreInConsolidated,
            currencyCode: currencyCode,
            exchangeRateToBRL: exchangeRateToBRL,
            referenceNow: referenceNow
        )
    }

    private func createPairedProfileTransferOccurrences(
        name: String,
        sourceDetails: String,
        mirrorDetails: String,
        amount: Double,
        date: Date,
        firstOccurrencePaid: Bool,
        categoryId: UUID,
        sourceAccountId: UUID,
        sourceProfileId: UUID,
        mirrorAccountId: UUID,
        mirrorProfileId: UUID,
        recurrenceMode: TransactionRecurrenceMode,
        recurrenceFrequency: RecurrenceFrequency,
        installmentsOrMonthsCount: Int,
        ignoreInConsolidated: Bool,
        currencyCode: String?,
        exchangeRateToBRL: Double?,
        referenceNow: Date?
    ) -> [(source: FinancialTransaction, mirror: FinancialTransaction)] {
        let cleanAmount = abs(amount)
        guard cleanAmount > 0 else { return [] }

        let occurrenceCount: Int
        switch recurrenceMode {
        case .single:
            occurrenceCount = 1
        case .installment, .repeated:
            occurrenceCount = max(installmentsOrMonthsCount, 2)
        case .recurring:
            occurrenceCount = recurrenceFrequency.defaultInitialHorizonCount
        }

        let sourceGroupId: UUID? = (recurrenceMode == .single) ? nil : UUID()
        let mirrorGroupId: UUID? = (recurrenceMode == .single) ? nil : UUID()
        let effectiveMode: TransactionRecurrenceMode = (recurrenceMode == .installment) ? .repeated : recurrenceMode

        let resolvedReferenceNow = referenceNow ?? effectiveCurrentDate
        var pairs: [(source: FinancialTransaction, mirror: FinancialTransaction)] = []

        for index in 0..<occurrenceCount {
            let occDate: Date
            if effectiveMode == .recurring {
                occDate = recurrenceFrequency.nextDate(from: date, occurrenceIndex: index, calendar: calendar)
            } else {
                occDate = calendar.date(byAdding: .month, value: index, to: date) ?? date
            }
            let paidStatus = (index == 0 && !isDateInFuture(occDate, referenceNow: resolvedReferenceNow)) ? firstOccurrencePaid : false

            let sourceId = UUID()
            let mirrorId = UUID()

            let instIndex: Int? = (effectiveMode == .single) ? nil : (index + 1)
            let instTotal: Int? = (effectiveMode == .repeated) ? occurrenceCount : nil
            let freq: RecurrenceFrequency? = (effectiveMode == .single) ? nil : (effectiveMode == .repeated ? .monthly : recurrenceFrequency)
            let canceledFlag: Bool? = (effectiveMode == .recurring) ? false : nil

            let sourceTx = FinancialTransaction(
                id: sourceId,
                name: name,
                details: sourceDetails,
                amount: cleanAmount,
                date: occDate,
                type: .expense,
                isPaid: paidStatus,
                categoryId: categoryId,
                accountId: sourceAccountId,
                ignoreInConsolidated: ignoreInConsolidated,
                recurrenceMode: effectiveMode,
                recurrenceFrequency: freq,
                isCanceledRecurringSeries: canceledFlag,
                seriesGroupId: sourceGroupId,
                installmentIndex: instIndex,
                installmentTotal: instTotal,
                transactionOrigin: .profileTransfer,
                linkedEntityID: mirrorId,
                currencyCode: currencyCode,
                exchangeRateToBRL: exchangeRateToBRL,
                profileId: sourceProfileId,
                targetProfileId: mirrorProfileId,
                linkedProfileTransactionId: mirrorId
            )

            let mirrorTx = FinancialTransaction(
                id: mirrorId,
                name: name,
                details: mirrorDetails,
                amount: cleanAmount,
                date: occDate,
                type: .income,
                isPaid: paidStatus,
                categoryId: categoryId,
                accountId: mirrorAccountId,
                ignoreInConsolidated: ignoreInConsolidated,
                recurrenceMode: effectiveMode,
                recurrenceFrequency: freq,
                isCanceledRecurringSeries: canceledFlag,
                seriesGroupId: mirrorGroupId,
                installmentIndex: instIndex,
                installmentTotal: instTotal,
                transactionOrigin: .profileTransfer,
                linkedEntityID: sourceId,
                currencyCode: currencyCode,
                exchangeRateToBRL: exchangeRateToBRL,
                profileId: mirrorProfileId,
                targetProfileId: sourceProfileId,
                linkedProfileTransactionId: sourceId
            )

            transactions.append(sourceTx)
            transactions.append(mirrorTx)
            pairs.append((source: sourceTx, mirror: mirrorTx))
        }

        sortTransactions()
        save()
        for pair in pairs {
            cloudSyncService?.recordLocalMutation(entityName: "financial_transactions", entityId: pair.source.id, operation: .upsert, entity: pair.source)
            cloudSyncService?.recordLocalMutation(entityName: "financial_transactions", entityId: pair.mirror.id, operation: .upsert, entity: pair.mirror)
        }
        return pairs
    }

    // MARK: - Sincronização Atômica de Transações Espelhadas

    /// Propaga alterações de valor, data, status, categoria e título de uma transação de repasse para sua contraparte espelhada.
    func syncMirroredProfileTransaction(from sourceTxId: UUID) -> FinancialTransaction? {
        guard let sourceTx = transactions.first(where: { $0.id == sourceTxId }),
              let mirrorId = sourceTx.linkedProfileTransactionId,
              let mirrorIdx = transactions.firstIndex(where: { $0.id == mirrorId }) else {
            return nil
        }

        let baseCleanName = Self.stripInstallmentSuffixForProfileSync(from: sourceTx.name)
        transactions[mirrorIdx].name = baseCleanName
        transactions[mirrorIdx].amount = sourceTx.amount
        transactions[mirrorIdx].date = sourceTx.date
        transactions[mirrorIdx].isPaid = sourceTx.isPaid
        transactions[mirrorIdx].categoryId = sourceTx.categoryId
        transactions[mirrorIdx].ignoreInConsolidated = sourceTx.ignoreInConsolidated
        transactions[mirrorIdx].currencyCode = sourceTx.currencyCode
        transactions[mirrorIdx].exchangeRateToBRL = sourceTx.exchangeRateToBRL
        return transactions[mirrorIdx]
    }

    private static func stripInstallmentSuffixForProfileSync(from title: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\s*\(\d+/\d+\)\s*$"#) else { return title }
        let range = NSRange(title.startIndex..<title.endIndex, in: title)
        let stripped = regex.stringByReplacingMatches(in: title, options: [], range: range, withTemplate: "")
        return stripped.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Cancela também a série recorrente espelhada quando uma ponta de repasse recorrente é cancelada.
    func syncCancelMirroredRecurringSeries(from sourceTx: FinancialTransaction, includeCurrent: Bool) {
        guard let mirrorId = sourceTx.linkedProfileTransactionId,
              let mirrorTx = transactions.first(where: { $0.id == mirrorId }),
              let mirrorGroupId = mirrorTx.seriesGroupId else {
            return
        }
        let cutoffDate = calendar.startOfDay(for: sourceTx.date)
        var deletedIds: [UUID] = []
        transactions.removeAll { tx in
            guard tx.seriesGroupId == mirrorGroupId else { return false }
            if includeCurrent && tx.id == mirrorId {
                deletedIds.append(tx.id)
                return true
            }
            let txDay = calendar.startOfDay(for: tx.date)
            if txDay > cutoffDate && !tx.isPaid {
                deletedIds.append(tx.id)
                return true
            }
            return false
        }
        for idx in transactions.indices where transactions[idx].seriesGroupId == mirrorGroupId {
            transactions[idx].isCanceledRecurringSeries = true
            cloudSyncService?.recordLocalMutation(entityName: "financial_transactions", entityId: transactions[idx].id, operation: .upsert, entity: transactions[idx])
        }
        for delId in deletedIds {
            cloudSyncService?.recordLocalMutation(entityName: "financial_transactions", entityId: delId, operation: .delete)
        }
    }
}
