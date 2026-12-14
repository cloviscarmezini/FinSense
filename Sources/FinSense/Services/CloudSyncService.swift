// Sources/FinSense/Services/CloudSyncService.swift
import Foundation
import Combine
import CryptoKit
import Network
import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

@MainActor
public final class CloudSyncService: ObservableObject {
    @Published public var syncStatus: SyncStatus = .disabled
    @Published public var isSyncing: Bool = false
    @Published public var syncProgress: Double = 0.0
    @Published public var pendingMutationsCount: Int = 0
    @Published public var lastSyncDate: Date? = nil
    @Published public var hasRemoteUpdates: Bool = false
    @Published public var remoteLatestRevision: Int64 = 0

    // Progressão de Envio Inicial (Seed)
    @Published public var isSeeding: Bool = false
    @Published public var seedProgress: Double = 0.0
    @Published public var seedStatusText: String = ""

    // Configurações persistidas
    @AppStorage("cloud_sync_enabled") public var isEnabled: Bool = false {
        didSet {
            if !isEnabled {
                hasRemoteUpdates = false
                lastStatusETag = nil
            }
            evaluateInitialStatus()
            updateRemoteStatusPollingSchedule()
            if isEnabled {
                checkRemoteUpdatesIfNeeded(force: true)
            }
        }
    }
    @AppStorage("cloud_sync_auto_sync") public var isAutoSyncEnabled: Bool = true {
        didSet {
            if isAutoSyncEnabled && canSync && pendingMutationsCount > 0 {
                scheduleSync(delaySeconds: 1.0)
            }
        }
    }
    public var baseURLString: String {
        AppConfiguration.shared.apiBaseURL
    }
    @AppStorage("cloud_sync_client_id") public var clientId: String = UUID().uuidString
    @AppStorage("cloud_sync_last_revision") public var lastServerRevision: Int = 0 {
        didSet {
            if oldValue != lastServerRevision {
                lastStatusETag = nil
            }
        }
    }

    public var canSync: Bool {
        AuthService.shared.isAuthenticated && isEnabled
    }

    private var outboxQueue: [LocalSyncMutation] = []
    private let outboxFileURL: URL
    private var debounceTimer: AnyCancellable? = nil
    private var authCancellable: AnyCancellable? = nil
    private var statusPollingTimer: AnyCancellable? = nil
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var isCheckingRemoteStatus: Bool = false
    private var lastRemoteCheckAt: Date = .distantPast
    private var lastStatusETag: String? = nil
    private var consecutiveStatusCheckFailures: Int = 0
    private var isAppActive: Bool = true
    private let networkMonitor = NWPathMonitor()
    private var isNetworkAvailable: Bool = true
    private weak var store: FinancialDataStore?
    private let assetRegistryFileURL: URL
    private var assetRegistry: [String: String] = [:]
    private let fingerprintsFileURL: URL
    private var lastSyncedFingerprints: [String: String] = [:]

    public init(store: FinancialDataStore) {
        self.store = store
        self.outboxFileURL = store.storageDirectory.appendingPathComponent("sync_outbox_queue.json")
        self.assetRegistryFileURL = store.storageDirectory.appendingPathComponent("sync_asset_registry.json")
        self.fingerprintsFileURL = store.storageDirectory.appendingPathComponent("sync_fingerprints.json")
        loadAssetRegistry()
        loadFingerprints()
        loadOutboxQueue()
        startNetworkMonitoring()
        startAuthMonitoring()
        startLifecycleMonitoring()
        evaluateInitialStatus()
        updateRemoteStatusPollingSchedule()
    }

    deinit {
        statusPollingTimer?.cancel()
        debounceTimer?.cancel()
        networkMonitor.cancel()
        for obs in lifecycleObservers {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    public func resetSyncState() {
        lastServerRevision = 0
        lastSyncDate = nil
        syncProgress = 0.0
        hasRemoteUpdates = false
        remoteLatestRevision = 0
        lastStatusETag = nil
        outboxQueue.removeAll()
        saveOutboxQueue()
        lastSyncedFingerprints.removeAll()
        saveFingerprints()
        pendingMutationsCount = 0
        evaluateInitialStatus()
    }

    private func fingerprintKey(_ entityName: String, _ entityId: UUID) -> String {
        "\(entityName):\(entityId.uuidString.lowercased())"
    }

    private func canonicalPayloadFingerprint(_ payloadJSON: String) -> String? {
        guard let data = payloadJSON.data(using: .utf8),
              var obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        obj.removeValue(forKey: "updated_at")
        obj.removeValue(forKey: "updatedAt")
        obj.removeValue(forKey: "created_at")
        obj.removeValue(forKey: "createdAt")
        let keysToStripNull = obj.keys.filter { obj[$0] is NSNull }
        for k in keysToStripNull { obj.removeValue(forKey: k) }

        guard let canonicalData = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]) else {
            return nil
        }
        let digest = SHA256.hash(data: canonicalData)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func loadFingerprints() {
        guard let data = try? Data(contentsOf: fingerprintsFileURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        lastSyncedFingerprints = dict
    }

    private func saveFingerprints() {
        guard let data = try? JSONEncoder().encode(lastSyncedFingerprints) else { return }
        try? data.write(to: fingerprintsFileURL, options: .atomic)
    }

    private func entityDependencyPriority(_ entityName: String, operation: SyncOperation) -> Int {
        if operation == .delete {
            switch entityName {
            case "financial_transactions", "amortization_plans", "reconciliation_rules", "asset_items": return 1
            case "credit_card_invoices", "category_provisions", "category_quota_rules", "sinking_funds": return 2
            case "credit_cards", "credit_contracts", "investment_items", "debt_items": return 3
            default: return 4
            }
        }
        switch entityName {
        case "financial_profiles": return 0
        case "bank_accounts", "categories": return 1
        case "credit_cards": return 2
        case "credit_contracts", "investment_items", "debt_items": return 3
        case "credit_card_invoices", "amortization_plans", "category_provisions", "category_quota_rules", "sinking_funds": return 4
        case "financial_transactions": return 6
        default: return 5
        }
    }

    private func sortOutboxByDependency() {
        outboxQueue.sort { a, b in
            let pa = entityDependencyPriority(a.entityName, operation: a.operation)
            let pb = entityDependencyPriority(b.entityName, operation: b.operation)
            if pa != pb { return pa < pb }
            return a.updatedAt < b.updatedAt
        }
    }

    public func resetCloudData(targets: [String]? = nil) async throws {
        try await BackendAPIClient.shared.resetCloudData(baseURL: baseURLString, targets: targets)
        await MainActor.run {
            self.resetSyncState()
        }
    }

    private func startAuthMonitoring() {
        authCancellable = AuthService.shared.$isAuthenticated
            .receive(on: DispatchQueue.main)
            .sink { [weak self] isAuth in
                guard let self else { return }
                self.evaluateInitialStatus()
                self.updateRemoteStatusPollingSchedule()
                if isAuth {
                    if !self.isEnabled {
                        self.isEnabled = true
                    }
                    self.checkRemoteUpdatesIfNeeded(force: true)
                    if self.isAutoSyncEnabled {
                        self.scheduleSync(delaySeconds: 0.5)
                    }
                } else {
                    self.hasRemoteUpdates = false
                    self.lastStatusETag = nil
                }
            }
    }

    private func startLifecycleMonitoring() {
        #if canImport(AppKit)
        let didBecomeActive = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isAppActive = true
                self.updateRemoteStatusPollingSchedule()
                self.checkRemoteUpdatesIfNeeded(force: false)
            }
        }
        let didResignActive = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isAppActive = false
                self.updateRemoteStatusPollingSchedule()
            }
        }
        lifecycleObservers = [didBecomeActive, didResignActive]
        #endif
    }

    public func evaluateInitialStatus() {
        if !canSync {
            if syncStatus != .disabled { syncStatus = .disabled }
        } else if !outboxQueue.isEmpty {
            let reason = hasRemoteUpdates ? "Alterações locais e na nuvem pendentes" : "Alterações pendentes"
            let next: SyncStatus = .outOfSync(pendingCount: outboxQueue.count, reason: reason)
            if syncStatus != next { syncStatus = next }
        } else if hasRemoteUpdates {
            let next: SyncStatus = .remoteUpdatesAvailable(latestRevision: max(remoteLatestRevision, Int64(lastServerRevision)))
            if syncStatus != next { syncStatus = next }
        } else if let last = lastSyncDate {
            let next: SyncStatus = .synced(lastSync: last)
            if syncStatus != next { syncStatus = next }
        } else {
            syncStatus = .synced(lastSync: Date())
        }
    }

    private func currentPollingInterval() -> TimeInterval {
        let exponent = min(2, consecutiveStatusCheckFailures)
        return min(180.0, 45.0 * pow(2.0, Double(exponent)))
    }

    private func updateRemoteStatusPollingSchedule() {
        statusPollingTimer?.cancel()
        statusPollingTimer = nil

        guard canSync, isAppActive, isNetworkAvailable else { return }
        let interval = currentPollingInterval()
        statusPollingTimer = Timer.publish(every: interval, on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.checkRemoteUpdatesIfNeeded(force: false)
            }
    }

    public func checkRemoteUpdatesIfNeeded(force: Bool = false) {
        guard canSync, isNetworkAvailable, !isSyncing, !isSeeding, !isCheckingRemoteStatus else { return }
        if !force && Date().timeIntervalSince(lastRemoteCheckAt) < 12.0 {
            return
        }

        isCheckingRemoteStatus = true
        lastRemoteCheckAt = Date()
        let baseURL = baseURLString
        let currentClientId = clientId
        let sinceRev = Int64(lastServerRevision)
        let currentETag = lastStatusETag

        Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await BackendAPIClient.shared.fetchSyncStatus(
                    baseURL: baseURL,
                    clientId: currentClientId,
                    sinceRevision: sinceRev,
                    ifNoneMatch: currentETag
                )
                await MainActor.run {
                    self.isCheckingRemoteStatus = false
                    let hadFailures = self.consecutiveStatusCheckFailures > 0
                    self.consecutiveStatusCheckFailures = 0
                    if let etag = result.etag {
                        self.lastStatusETag = etag
                    }
                    if !result.notModified, let status = result.status {
                        self.applyRemoteStatusCheckResult(status)
                    }
                    if hadFailures {
                        self.updateRemoteStatusPollingSchedule()
                    }
                }
            } catch let err as URLError where err.code == .userAuthenticationRequired {
                await MainActor.run {
                    self.isCheckingRemoteStatus = false
                    self.syncStatus = .authError(message: "Sessão expirada. Faça login novamente.")
                }
            } catch {
                await MainActor.run {
                    self.isCheckingRemoteStatus = false
                    self.consecutiveStatusCheckFailures = min(self.consecutiveStatusCheckFailures + 1, 4)
                    self.updateRemoteStatusPollingSchedule()
                }
            }
        }
    }

    public func applyRemoteStatusCheckResult(_ result: CloudSyncStatusResponseDTO) {
        let remoteDetected = result.hasChanges || result.serverReset
        if remoteLatestRevision != result.latestRevision {
            remoteLatestRevision = result.latestRevision
        }
        if hasRemoteUpdates != remoteDetected {
            hasRemoteUpdates = remoteDetected
        }
        guard !isSyncing && !isSeeding else { return }
        evaluateInitialStatus()
    }

    private func startNetworkMonitoring() {
        networkMonitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                self.isNetworkAvailable = (path.status == .satisfied)
                self.updateRemoteStatusPollingSchedule()
                if self.isNetworkAvailable && self.canSync {
                    self.checkRemoteUpdatesIfNeeded(force: false)
                    if self.isAutoSyncEnabled {
                        self.scheduleSync(delaySeconds: 1.0)
                    }
                } else if !self.isNetworkAvailable && self.canSync {
                    self.syncStatus = .outOfSync(pendingCount: self.outboxQueue.count, reason: "Sem conexão com a internet")
                }
            }
        }
        let queue = DispatchQueue(label: "br.com.finsense.syncNetworkMonitor")
        networkMonitor.start(queue: queue)
    }

    // Helper para enfileirar sem duplicatas para a mesma entidade
    private func enqueueMutation(_ mutation: LocalSyncMutation) {
        if let existingIndex = outboxQueue.firstIndex(where: { $0.entityName == mutation.entityName && $0.entityId == mutation.entityId }) {
            outboxQueue[existingIndex] = mutation
        } else {
            outboxQueue.append(mutation)
        }
    }

    // Gravação da mutação local (acionada pelo FinancialDataStore)
    public func recordLocalMutation(
        entityName: String,
        entityId: UUID,
        operation: SyncOperation
    ) {
        recordLocalMutation(entityName: entityName, entityId: entityId, operation: operation, entity: Optional<String>.none)
    }

    public func recordLocalMutation<T: Codable>(
        entityName: String,
        entityId: UUID,
        operation: SyncOperation,
        entity: T? = nil
    ) {
        guard isEnabled else { return }

        let key = fingerprintKey(entityName, entityId)

        if operation == .delete {
            if let existing = outboxQueue.first(where: { $0.entityName == entityName && $0.entityId == entityId }),
               existing.isLocalOnlyCreation == true {
                // Entidade criada localmente nesta fila e nunca enviada ao servidor: cancela criação sem sincronizar delete
                outboxQueue.removeAll { $0.entityName == entityName && $0.entityId == entityId }
                saveOutboxQueue()
                pendingMutationsCount = outboxQueue.count
                evaluateInitialStatus()
                return
            }
        }

        let payloadJSON: String? = {
            guard let entity, operation != .delete else { return nil }
            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(entity),
                  let str = String(data: data, encoding: .utf8) else { return nil }
            return str
        }()

        if operation != .delete,
           let payloadJSON,
           let newFP = canonicalPayloadFingerprint(payloadJSON),
           let syncedFP = lastSyncedFingerprints[key],
           newFP == syncedFP {
            // Estado voltou a ser idêntico ao já sincronizado na nuvem: cancela alteração pendente
            outboxQueue.removeAll { $0.entityName == entityName && $0.entityId == entityId }
            saveOutboxQueue()
            pendingMutationsCount = outboxQueue.count
            evaluateInitialStatus()
            return
        }

        let existingLocalOnly = outboxQueue.first(where: { $0.entityName == entityName && $0.entityId == entityId })?.isLocalOnlyCreation ?? false
        let isLocalOnly = operation != .delete && (operation == .insert || existingLocalOnly)

        let mutation = LocalSyncMutation(
            entityName: entityName,
            entityId: entityId,
            operation: operation,
            updatedAt: Date(),
            payloadJSON: payloadJSON,
            isLocalOnlyCreation: isLocalOnly ? true : nil
        )

        enqueueMutation(mutation)
        saveOutboxQueue()
        pendingMutationsCount = outboxQueue.count
        syncStatus = .outOfSync(pendingCount: outboxQueue.count, reason: "Alterações locais pendentes")

        if canSync && isAutoSyncEnabled {
            scheduleSync(delaySeconds: 3.0)
        }
    }

    public func scheduleSync(delaySeconds: Double) {
        guard isAutoSyncEnabled else { return }
        guard canSync, isNetworkAvailable, !isSeeding else { return }
        debounceTimer?.cancel()
        debounceTimer = Just(())
            .delay(for: .seconds(delaySeconds), scheduler: RunLoop.main)
            .sink { [weak self] in
                self?.performSync()
            }
    }

    public func performSync() {
        guard canSync else {
            syncStatus = .disabled
            return
        }
        guard isNetworkAvailable else {
            syncStatus = .outOfSync(pendingCount: outboxQueue.count, reason: "Sem conexão com a internet")
            return
        }
        guard !isSyncing, !isSeeding else { return }

        isSyncing = true
        syncProgress = 0.05
        syncStatus = .syncing

        Task {
            await executeSyncPushPull()
        }
    }

    private func executeSyncPushPull() async {
        guard let store else {
            await MainActor.run {
                self.isSyncing = false
                self.syncProgress = 0.0
            }
            return
        }

        var totalMutationsTarget = outboxQueue.count
        var totalMutationsProcessed = 0
        var currentBatchSize = 250
        var consecutiveShrinkRetries = 0
        var remainingBatches = max(120, (outboxQueue.count / 50) + 20)
        var hasEnqueuedAutoSeed = false
        var hasSyncedAssetsThisRun = false

        while remainingBatches > 0 {
            remainingBatches -= 1

            if !hasSyncedAssetsThisRun {
                hasSyncedAssetsThisRun = true
                await syncPendingLocalAssetsIfNeeded(store: store)
                totalMutationsTarget = max(totalMutationsTarget, outboxQueue.count)
            }

            let localStoreIsEmpty = store.transactions.isEmpty && store.accounts.isEmpty && store.categories.isEmpty && store.contracts.isEmpty && store.investments.isEmpty && store.debts.isEmpty && store.sinkingFunds.isEmpty && store.whatIfScenarios.isEmpty && store.insights.isEmpty && store.monthlyReviews.isEmpty && store.reconciliationRules.isEmpty && store.assets.isEmpty && store.incomeSources.isEmpty && store.netWorthSnapshots.isEmpty && store.fireScenarios.isEmpty
            let effectiveSinceRevision: Int64
            if localStoreIsEmpty && lastServerRevision == 0 {
                effectiveSinceRevision = 0
            } else {
                effectiveSinceRevision = Int64(lastServerRevision)
            }

            sortOutboxByDependency()
            let batchToSend = Array(outboxQueue.prefix(currentBatchSize))
            let currentBatchCount = batchToSend.count

            await MainActor.run {
                if totalMutationsTarget > 0 {
                    let startRatio = Double(totalMutationsProcessed) / Double(totalMutationsTarget)
                    let endRatio = Double(totalMutationsProcessed + currentBatchCount) / Double(totalMutationsTarget)
                    let step = startRatio + (endRatio - startRatio) * 0.35
                    self.syncProgress = min(0.95, max(self.syncProgress, step))
                } else {
                    self.syncProgress = min(0.95, max(self.syncProgress, 0.25))
                }
            }

            let payload = SyncPushPullRequest(
                clientId: clientId,
                sinceRevision: effectiveSinceRevision,
                mutations: batchToSend.map { mut in
                    let opString: String = {
                        switch mut.operation {
                        case .upsert, .insert: return "INSERT"
                        case .update: return "UPDATE"
                        case .delete: return "DELETE"
                        }
                    }()

                    let dataMap: [String: AnyCodableValue]? = {
                        guard let json = mut.payloadJSON, let rawData = json.data(using: .utf8) else { return nil }
                        guard var decoded = try? JSONDecoder().decode([String: AnyCodableValue].self, from: rawData) else { return nil }
                        self.rewriteAssetReferencesInPayload(&decoded)
                        return decoded
                    }()

                    return SyncMutationDTO(
                        mutationId: mut.id,
                        entityName: mut.entityName,
                        entityId: mut.entityId,
                        operation: opString,
                        timestamp: ISO8601DateFormatter().string(from: mut.updatedAt),
                        data: dataMap
                    )
                }
            )

            do {
                let response = try await BackendAPIClient.shared.pushPull(
                    baseURL: baseURLString,
                    requestPayload: payload
                )

                let ackSet = Set(response.allAcknowledgedIds)
                for mut in batchToSend where ackSet.contains(mut.id) {
                    let key = fingerprintKey(mut.entityName, mut.entityId)
                    if mut.operation == .delete {
                        lastSyncedFingerprints.removeValue(forKey: key)
                    } else if let json = mut.payloadJSON, let fp = canonicalPayloadFingerprint(json) {
                        lastSyncedFingerprints[key] = fp
                    }
                }
                saveFingerprints()

                let previousOutboxCount = outboxQueue.count
                outboxQueue.removeAll { ackSet.contains($0.id) }
                saveOutboxQueue()
                pendingMutationsCount = outboxQueue.count

                let acknowledgedCount = previousOutboxCount - outboxQueue.count
                totalMutationsProcessed += acknowledgedCount

                await MainActor.run {
                    if totalMutationsTarget > 0 {
                        let ratio = Double(totalMutationsProcessed) / Double(totalMutationsTarget)
                        self.syncProgress = min(0.95, max(self.syncProgress, ratio * 0.90))
                    } else {
                        self.syncProgress = min(0.95, max(self.syncProgress, 0.65))
                    }
                }

                applyServerChanges(response, into: store)
                await downloadMissingRemoteAssetsIfNeeded(store: store)

                let serverIsEmpty = response.latestRevision == 0 && (response.serverChanges?.isEmpty ?? true) && (response.deltas?.isEmpty ?? true)
                let hasLocalData = !store.transactions.isEmpty || !store.accounts.isEmpty || !store.categories.isEmpty || !store.contracts.isEmpty || !store.investments.isEmpty || !store.debts.isEmpty || !store.provisions.isEmpty || !store.categoryQuotas.isEmpty || !store.sinkingFunds.isEmpty || !store.whatIfScenarios.isEmpty || !store.insights.isEmpty || !store.monthlyReviews.isEmpty || !store.reconciliationRules.isEmpty || !store.assets.isEmpty || !store.incomeSources.isEmpty || !store.netWorthSnapshots.isEmpty || !store.fireScenarios.isEmpty

                if !hasEnqueuedAutoSeed && serverIsEmpty && hasLocalData && outboxQueue.isEmpty {
                    hasEnqueuedAutoSeed = true
                    print("⚡️ [CloudSync] Conta conectada com dados locais e servidor vazio: enfileirando envio automático...")
                    enqueueAllLocalData()
                    totalMutationsTarget = outboxQueue.count
                    totalMutationsProcessed = 0
                    continue
                }

                lastServerRevision = Int(response.latestRevision)
                consecutiveShrinkRetries = 0

                if outboxQueue.isEmpty && !(response.hasMore ?? false) {
                    break
                } else if outboxQueue.count < previousOutboxCount || (response.hasMore ?? false) {
                    // Houve redução na fila ou há mais páginas no servidor: continua o loop
                    continue
                } else {
                    // Nenhuma mutação foi reconhecida (sem redução): encerra para evitar loop
                    break
                }
            } catch {
                let nsErr = error as NSError
                let isBatchReducible = currentBatchCount > 50 && consecutiveShrinkRetries < 3 && (
                    (error as? URLError)?.code == .timedOut ||
                    (error as? URLError)?.code == .networkConnectionLost ||
                    nsErr.code == 413 || nsErr.code == 502 || nsErr.code == 503 || nsErr.code == 504
                )
                if isBatchReducible {
                    currentBatchSize = max(50, currentBatchSize / 2)
                    consecutiveShrinkRetries += 1
                    continue
                }

                let msg = error.localizedDescription
                await MainActor.run {
                    self.syncStatus = .outOfSync(pendingCount: self.outboxQueue.count, reason: msg.isEmpty ? "Servidor indisponível" : msg)
                    self.isSyncing = false
                    self.syncProgress = 0.0
                }
                return
            }
        }

        let now = Date()
        await MainActor.run {
            self.lastSyncDate = now
            self.syncProgress = 1.0
            self.hasRemoteUpdates = false
            self.remoteLatestRevision = Int64(self.lastServerRevision)
            self.lastStatusETag = nil
            if self.outboxQueue.isEmpty {
                self.syncStatus = .synced(lastSync: now)
            } else {
                self.syncStatus = .outOfSync(pendingCount: self.outboxQueue.count, reason: "Alterações pendentes")
            }
        }

        // Breve pausa visual para que o usuário visualize a barra chegando a 100%
        try? await Task.sleep(nanoseconds: 250_000_000)

        await MainActor.run {
            self.isSyncing = false
        }
    }

    public func enqueueAllLocalData() {
        guard let store else { return }

        let profiles = store.profiles
        let accounts = store.accounts
        let creditCards = store.creditCards
        let creditCardInvoices = store.creditCardInvoices
        let categories = store.categories
        let contracts = store.contracts
        let plans = store.amortizationPlans
        let investments = store.investments
        let debts = store.debts
        let provisions = store.provisions
        let quotas = store.categoryQuotas
        let sinkingFunds = store.sinkingFunds
        let scenarios = store.whatIfScenarios
        let insights = store.insights
        let reviews = store.monthlyReviews
        let mlProfiles = store.mlBehavioralProfile.lastTrainedAt != nil ? [store.mlBehavioralProfile] : []
        let rules = store.reconciliationRules
        let assets = store.assets
        let incomeSources = store.incomeSources
        let netWorthSnapshots = store.netWorthSnapshots
        let fireScenarios = store.fireScenarios
        let transactions = store.transactions

        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601

        var allMutations: [LocalSyncMutation] = []

        func addItems<T: Codable>(items: [T], entityName: String, idKeyPath: KeyPath<T, UUID>) {
            for item in items {
                let entityId = item[keyPath: idKeyPath]
                let payloadJSON: String? = {
                    guard let data = try? encoder.encode(item) else { return nil }
                    return String(data: data, encoding: .utf8)
                }()
                let mutation = LocalSyncMutation(
                    entityName: entityName,
                    entityId: entityId,
                    operation: .insert,
                    updatedAt: Date(),
                    payloadJSON: payloadJSON
                )
                allMutations.append(mutation)
            }
        }

        // Enqueue in strict dependency order:
        addItems(items: profiles, entityName: "financial_profiles", idKeyPath: \.id)
        addItems(items: accounts, entityName: "bank_accounts", idKeyPath: \.id)
        addItems(items: creditCards, entityName: "credit_cards", idKeyPath: \.id)
        addItems(items: creditCardInvoices, entityName: "credit_card_invoices", idKeyPath: \.id)
        addItems(items: categories, entityName: "categories", idKeyPath: \.id)
        addItems(items: contracts, entityName: "credit_contracts", idKeyPath: \.id)
        addItems(items: plans, entityName: "amortization_plans", idKeyPath: \.id)
        addItems(items: investments, entityName: "investment_items", idKeyPath: \.id)
        addItems(items: debts, entityName: "debt_items", idKeyPath: \.id)
        addItems(items: provisions, entityName: "category_provisions", idKeyPath: \.id)
        addItems(items: quotas, entityName: "category_quota_rules", idKeyPath: \.id)
        addItems(items: sinkingFunds, entityName: "sinking_funds", idKeyPath: \.id)
        addItems(items: scenarios, entityName: "what_if_scenarios", idKeyPath: \.id)
        addItems(items: insights, entityName: "financial_insights", idKeyPath: \.id)
        addItems(items: reviews, entityName: "monthly_reviews", idKeyPath: \.id)
        addItems(items: mlProfiles, entityName: "ml_behavioral_profiles", idKeyPath: \.id)
        addItems(items: rules, entityName: "reconciliation_rules", idKeyPath: \.id)
        addItems(items: assets, entityName: "asset_items", idKeyPath: \.id)
        addItems(items: incomeSources, entityName: "income_sources", idKeyPath: \.id)
        addItems(items: netWorthSnapshots, entityName: "net_worth_snapshots", idKeyPath: \.id)
        addItems(items: fireScenarios, entityName: "fire_scenarios", idKeyPath: \.id)
        addItems(items: transactions, entityName: "financial_transactions", idKeyPath: \.id)

        for mutation in allMutations {
            enqueueMutation(mutation)
        }
        saveOutboxQueue()
        pendingMutationsCount = outboxQueue.count
    }

    private func applyServerChanges(_ response: SyncPushPullResponse, into store: FinancialDataStore) {
        let decoder = BackendAPIClient.makeFlexibleDateDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase

        var appliedChangesCount = 0

        if let changes = response.serverChanges, !changes.isEmpty {
            let total = changes.count
            for (idx, change) in changes.enumerated() {
                if idx % 10 == 0 || idx == total - 1 {
                    let sub = 0.75 + (Double(idx + 1) / Double(total)) * 0.20
                    self.syncProgress = min(0.98, max(self.syncProgress, sub))
                }

                let changeDate: Date = {
                    let f = ISO8601DateFormatter()
                    if let d = f.date(from: change.timestamp) { return d }
                    if let d = f.date(from: change.updatedAt) { return d }
                    return Date.distantPast
                }()

                // LWW: If local outbox has a pending mutation for this entity that is newer, retain local state
                if let pending = outboxQueue.first(where: { $0.entityId == change.entityId }) {
                    if pending.updatedAt >= changeDate {
                        continue
                    }
                }

                if change.operation == "DELETE" {
                    switch change.entityName {
                    case "financial_transactions": store.transactions.removeAll { $0.id == change.entityId }
                    case "financial_profiles": store.profiles.removeAll { $0.id == change.entityId }
                    case "bank_accounts": store.accounts.removeAll { $0.id == change.entityId }
                    case "credit_cards": store.creditCards.removeAll { $0.id == change.entityId }
                    case "credit_card_invoices": store.creditCardInvoices.removeAll { $0.id == change.entityId }
                    case "categories": store.categories.removeAll { $0.id == change.entityId }
                    case "investment_items": store.investments.removeAll { $0.id == change.entityId }
                    case "debt_items": store.debts.removeAll { $0.id == change.entityId }
                    case "credit_contracts": store.contracts.removeAll { $0.id == change.entityId }
                    case "amortization_plans": store.amortizationPlans.removeAll { $0.id == change.entityId }
                    case "category_provisions": store.provisions.removeAll { $0.id == change.entityId }
                    case "category_quota_rules": store.categoryQuotas.removeAll { $0.id == change.entityId }
                    case "sinking_funds": store.sinkingFunds.removeAll { $0.id == change.entityId }
                    case "what_if_scenarios": store.whatIfScenarios.removeAll { $0.id == change.entityId }
                    case "financial_insights": store.insights.removeAll { $0.id == change.entityId }
                    case "monthly_reviews": store.monthlyReviews.removeAll { $0.id == change.entityId }
                    case "reconciliation_rules": store.reconciliationRules.removeAll { $0.id == change.entityId }
                    case "asset_items": store.assets.removeAll { $0.id == change.entityId }
                    case "income_sources": store.incomeSources.removeAll { $0.id == change.entityId }
                    case "net_worth_snapshots": store.netWorthSnapshots.removeAll { $0.id == change.entityId }
                    case "fire_scenarios": store.fireScenarios.removeAll { $0.id == change.entityId }
                    default: break
                    }
                    appliedChangesCount += 1
                } else if let dataMap = change.data ?? change.payload,
                          let rawData = try? JSONEncoder().encode(dataMap) {
                    do {
                        switch change.entityName {
                        case "financial_transactions":
                            var item = try decoder.decode(FinancialTransaction.self, from: rawData)
                            if item.needsReview == true {
                                store.applyReconciliationRulesIfNeeded(to: &item)
                            }
                            if let idx = store.transactions.firstIndex(where: { $0.id == item.id }) { store.transactions[idx] = item }
                            else { store.transactions.append(item) }
                            appliedChangesCount += 1
                        case "financial_profiles":
                            let item = try decoder.decode(FinancialProfile.self, from: rawData)
                            mergeSyncedProfile(item, into: store)
                            appliedChangesCount += 1
                        case "bank_accounts":
                            let item = try decoder.decode(BankAccount.self, from: rawData)
                            if let idx = store.accounts.firstIndex(where: { $0.id == item.id }) { store.accounts[idx] = item }
                            else { store.accounts.append(item) }
                            appliedChangesCount += 1
                        case "credit_cards":
                            let item = try decoder.decode(CreditCard.self, from: rawData)
                            if let idx = store.creditCards.firstIndex(where: { $0.id == item.id }) { store.creditCards[idx] = item }
                            else { store.creditCards.append(item) }
                            appliedChangesCount += 1
                        case "credit_card_invoices":
                            let item = try decoder.decode(CreditCardInvoice.self, from: rawData)
                            if let idx = store.creditCardInvoices.firstIndex(where: { $0.id == item.id }) { store.creditCardInvoices[idx] = item }
                            else { store.creditCardInvoices.append(item) }
                            appliedChangesCount += 1
                        case "categories":
                            let item = try decoder.decode(CategoryItem.self, from: rawData)
                            if let idx = store.categories.firstIndex(where: { $0.id == item.id }) { store.categories[idx] = item }
                            else { store.categories.append(item) }
                            appliedChangesCount += 1
                        case "investment_items":
                            let item = try decoder.decode(InvestmentItem.self, from: rawData)
                            if let idx = store.investments.firstIndex(where: { $0.id == item.id }) { store.investments[idx] = item }
                            else { store.investments.append(item) }
                            appliedChangesCount += 1
                        case "debt_items":
                            let item = try decoder.decode(DebtItem.self, from: rawData)
                            if let idx = store.debts.firstIndex(where: { $0.id == item.id }) { store.debts[idx] = item }
                            else { store.debts.append(item) }
                            appliedChangesCount += 1
                        case "credit_contracts":
                            let item = try decoder.decode(CreditContract.self, from: rawData)
                            if let idx = store.contracts.firstIndex(where: { $0.id == item.id }) { store.contracts[idx] = item }
                            else { store.contracts.append(item) }
                            appliedChangesCount += 1
                        case "amortization_plans":
                            let item = try decoder.decode(AmortizationPlan.self, from: rawData)
                            if let idx = store.amortizationPlans.firstIndex(where: { $0.id == item.id }) { store.amortizationPlans[idx] = item }
                            else { store.amortizationPlans.append(item) }
                            store.syncPlannedAmortizationTransactions(for: item.contractId, saveAfter: false)
                            appliedChangesCount += 1
                        case "category_provisions":
                            let item = try decoder.decode(CategoryProvision.self, from: rawData)
                            if let idx = store.provisions.firstIndex(where: { $0.id == item.id }) { store.provisions[idx] = item }
                            else { store.provisions.append(item) }
                            appliedChangesCount += 1
                        case "category_quota_rules":
                            let item = try decoder.decode(CategoryQuotaRule.self, from: rawData)
                            if let idx = store.categoryQuotas.firstIndex(where: { $0.id == item.id }) { store.categoryQuotas[idx] = item }
                            else { store.categoryQuotas.append(item) }
                            appliedChangesCount += 1
                        case "sinking_funds":
                            let item = try decoder.decode(SinkingFund.self, from: rawData)
                            if let idx = store.sinkingFunds.firstIndex(where: { $0.id == item.id }) { store.sinkingFunds[idx] = item }
                            else { store.sinkingFunds.append(item) }
                            appliedChangesCount += 1
                        case "what_if_scenarios":
                            let item = try decoder.decode(WhatIfScenario.self, from: rawData)
                            if let idx = store.whatIfScenarios.firstIndex(where: { $0.id == item.id }) { store.whatIfScenarios[idx] = item }
                            else { store.whatIfScenarios.append(item) }
                            appliedChangesCount += 1
                        case "financial_insights":
                            let item = try decoder.decode(FinancialInsight.self, from: rawData)
                            if let idx = store.insights.firstIndex(where: { $0.id == item.id }) { store.insights[idx] = item }
                            else { store.insights.append(item) }
                            appliedChangesCount += 1
                        case "monthly_reviews":
                            let item = try decoder.decode(MonthlyReviewRecord.self, from: rawData)
                            if let idx = store.monthlyReviews.firstIndex(where: { $0.id == item.id }) { store.monthlyReviews[idx] = item }
                            else { store.monthlyReviews.append(item) }
                            appliedChangesCount += 1
                        case "ml_behavioral_profiles":
                            let item = try decoder.decode(MLBehavioralProfile.self, from: rawData)
                            store.mlBehavioralProfile = item
                            appliedChangesCount += 1
                        case "reconciliation_rules":
                            let item = try decoder.decode(ReconciliationRule.self, from: rawData)
                            if let idx = store.reconciliationRules.firstIndex(where: { $0.id == item.id }) { store.reconciliationRules[idx] = item }
                            else { store.reconciliationRules.append(item) }
                            appliedChangesCount += 1
                        case "asset_items":
                            let item = try decoder.decode(AssetItem.self, from: rawData)
                            if let idx = store.assets.firstIndex(where: { $0.id == item.id }) { store.assets[idx] = item }
                            else { store.assets.append(item) }
                            appliedChangesCount += 1
                        case "income_sources":
                            let item = try decoder.decode(IncomeSource.self, from: rawData)
                            if let idx = store.incomeSources.firstIndex(where: { $0.id == item.id }) { store.incomeSources[idx] = item }
                            else { store.incomeSources.append(item) }
                            appliedChangesCount += 1
                        case "net_worth_snapshots":
                            let item = try decoder.decode(NetWorthSnapshot.self, from: rawData)
                            if let idx = store.netWorthSnapshots.firstIndex(where: { $0.id == item.id }) { store.netWorthSnapshots[idx] = item }
                            else { store.netWorthSnapshots.append(item) }
                            appliedChangesCount += 1
                        case "fire_scenarios":
                            let item = try decoder.decode(FIREPlanScenario.self, from: rawData)
                            if let idx = store.fireScenarios.firstIndex(where: { $0.id == item.id }) { store.fireScenarios[idx] = item }
                            else { store.fireScenarios.append(item) }
                            appliedChangesCount += 1
                        default: break
                        }
                    } catch {
                        print("⚠️ [applyServerChanges] Falha ao decodificar \(change.entityName) id=\(change.entityId): \(error)")
                    }
                }
            }
        }

        if appliedChangesCount == 0, let deltas = response.deltas {
            applyDeltasToLocalStore(deltas, tombstones: response.tombstones ?? [], into: store)
        } else {
            _ = store.migrateLegacyDataToMainProfileIfNeeded()
            _ = store.reconcileQuotaRedemptionTransactionsIfNeeded(recordSyncMutations: true)
            store.invalidateDerivedCaches()
            store.save()
        }
    }

    private func applyDeltasToLocalStore(
        _ deltas: SyncDeltasContainerDTO,
        tombstones: [SyncTombstoneDTO],
        into store: FinancialDataStore
    ) {
        // Aplicação de tombstones com resolução de conflito LWW
        for tomb in tombstones {
            let tombDate = ISO8601DateFormatter().date(from: tomb.deletedAt) ?? Date.distantPast
            if let pending = outboxQueue.first(where: { $0.entityId == tomb.entityId }) {
                if pending.updatedAt >= tombDate && pending.operation != .delete {
                    // Local edit is newer than server delete
                    continue
                }
            }

            switch tomb.entityName {
            case "financial_transactions": store.transactions.removeAll { $0.id == tomb.entityId }
            case "financial_profiles": store.profiles.removeAll { $0.id == tomb.entityId }
            case "bank_accounts": store.accounts.removeAll { $0.id == tomb.entityId }
            case "credit_cards": store.creditCards.removeAll { $0.id == tomb.entityId }
            case "credit_card_invoices": store.creditCardInvoices.removeAll { $0.id == tomb.entityId }
            case "categories": store.categories.removeAll { $0.id == tomb.entityId }
            case "investment_items": store.investments.removeAll { $0.id == tomb.entityId }
            case "debt_items": store.debts.removeAll { $0.id == tomb.entityId }
            case "credit_contracts": store.contracts.removeAll { $0.id == tomb.entityId }
            case "amortization_plans": store.amortizationPlans.removeAll { $0.id == tomb.entityId }
            case "category_provisions": store.provisions.removeAll { $0.id == tomb.entityId }
            case "category_quota_rules": store.categoryQuotas.removeAll { $0.id == tomb.entityId }
            case "sinking_funds": store.sinkingFunds.removeAll { $0.id == tomb.entityId }
            case "what_if_scenarios": store.whatIfScenarios.removeAll { $0.id == tomb.entityId }
            case "financial_insights": store.insights.removeAll { $0.id == tomb.entityId }
            case "monthly_reviews": store.monthlyReviews.removeAll { $0.id == tomb.entityId }
            case "reconciliation_rules": store.reconciliationRules.removeAll { $0.id == tomb.entityId }
            case "asset_items": store.assets.removeAll { $0.id == tomb.entityId }
            case "income_sources": store.incomeSources.removeAll { $0.id == tomb.entityId }
            case "net_worth_snapshots": store.netWorthSnapshots.removeAll { $0.id == tomb.entityId }
            case "fire_scenarios": store.fireScenarios.removeAll { $0.id == tomb.entityId }
            default: break
            }
        }

        // Aplicação de regras antes de transações (para casar Apple Pay / pendentes no mesmo delta)
        if let rules = deltas.reconciliationRules {
            for item in rules {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.reconciliationRules.firstIndex(where: { $0.id == item.id }) { store.reconciliationRules[idx] = item }
                else { store.reconciliationRules.append(item) }
            }
        }

        // Aplicação de upserts preservando mutações locais mais recentes
        if let txs = deltas.financialTransactions {
            for rawItem in txs {
                if outboxQueue.contains(where: { $0.entityId == rawItem.id }) { continue }
                var item = rawItem
                if item.needsReview == true {
                    store.applyReconciliationRulesIfNeeded(to: &item)
                }
                if let idx = store.transactions.firstIndex(where: { $0.id == item.id }) { store.transactions[idx] = item }
                else { store.transactions.append(item) }
            }
        }
        if let profiles = deltas.financialProfiles {
            for item in profiles {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                mergeSyncedProfile(item, into: store)
            }
        }
        if let accounts = deltas.bankAccounts {
            for item in accounts {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.accounts.firstIndex(where: { $0.id == item.id }) { store.accounts[idx] = item }
                else { store.accounts.append(item) }
            }
        }
        if let cards = deltas.creditCards {
            for item in cards {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.creditCards.firstIndex(where: { $0.id == item.id }) { store.creditCards[idx] = item }
                else { store.creditCards.append(item) }
            }
        }
        if let invoices = deltas.creditCardInvoices {
            for item in invoices {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.creditCardInvoices.firstIndex(where: { $0.id == item.id }) { store.creditCardInvoices[idx] = item }
                else { store.creditCardInvoices.append(item) }
            }
        }
        if let categories = deltas.categories {
            for item in categories {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.categories.firstIndex(where: { $0.id == item.id }) { store.categories[idx] = item }
                else { store.categories.append(item) }
            }
        }
        if let investments = deltas.investmentItems {
            for item in investments {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.investments.firstIndex(where: { $0.id == item.id }) { store.investments[idx] = item }
                else { store.investments.append(item) }
            }
        }
        if let debts = deltas.debtItems {
            for item in debts {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.debts.firstIndex(where: { $0.id == item.id }) { store.debts[idx] = item }
                else { store.debts.append(item) }
            }
        }
        if let contracts = deltas.creditContracts {
            for item in contracts {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.contracts.firstIndex(where: { $0.id == item.id }) { store.contracts[idx] = item }
                else { store.contracts.append(item) }
            }
        }
        if let plans = deltas.amortizationPlans {
            for item in plans {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.amortizationPlans.firstIndex(where: { $0.id == item.id }) { store.amortizationPlans[idx] = item }
                else { store.amortizationPlans.append(item) }
                store.syncPlannedAmortizationTransactions(for: item.contractId, saveAfter: false)
            }
        }
        if let provisions = deltas.categoryProvisions {
            for item in provisions {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.provisions.firstIndex(where: { $0.id == item.id }) { store.provisions[idx] = item }
                else { store.provisions.append(item) }
            }
        }
        if let quotas = deltas.categoryQuotaRules {
            for item in quotas {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.categoryQuotas.firstIndex(where: { $0.id == item.id }) { store.categoryQuotas[idx] = item }
                else { store.categoryQuotas.append(item) }
            }
        }
        if let funds = deltas.sinkingFunds {
            for item in funds {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.sinkingFunds.firstIndex(where: { $0.id == item.id }) { store.sinkingFunds[idx] = item }
                else { store.sinkingFunds.append(item) }
            }
        }
        if let scenarios = deltas.whatIfScenarios {
            for item in scenarios {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.whatIfScenarios.firstIndex(where: { $0.id == item.id }) { store.whatIfScenarios[idx] = item }
                else { store.whatIfScenarios.append(item) }
            }
        }
        if let insights = deltas.financialInsights {
            for item in insights {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.insights.firstIndex(where: { $0.id == item.id }) { store.insights[idx] = item }
                else { store.insights.append(item) }
            }
        }
        if let reviews = deltas.monthlyReviews {
            for item in reviews {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.monthlyReviews.firstIndex(where: { $0.id == item.id }) { store.monthlyReviews[idx] = item }
                else { store.monthlyReviews.append(item) }
            }
        }
        if let profiles = deltas.mlBehavioralProfiles, let latestProfile = profiles.max(by: { $0.updatedAt < $1.updatedAt }) {
            if !outboxQueue.contains(where: { $0.entityId == latestProfile.id }) {
                store.mlBehavioralProfile = latestProfile
            }
        }
        if let assets = deltas.assetItems {
            for item in assets {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.assets.firstIndex(where: { $0.id == item.id }) { store.assets[idx] = item }
                else { store.assets.append(item) }
            }
        }
        if let incomeSources = deltas.incomeSources {
            for item in incomeSources {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.incomeSources.firstIndex(where: { $0.id == item.id }) { store.incomeSources[idx] = item }
                else { store.incomeSources.append(item) }
            }
        }
        if let snapshots = deltas.netWorthSnapshots {
            for item in snapshots {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.netWorthSnapshots.firstIndex(where: { $0.id == item.id }) { store.netWorthSnapshots[idx] = item }
                else { store.netWorthSnapshots.append(item) }
            }
        }
        if let fireScenarios = deltas.fireScenarios {
            for item in fireScenarios {
                if outboxQueue.contains(where: { $0.entityId == item.id }) { continue }
                if let idx = store.fireScenarios.firstIndex(where: { $0.id == item.id }) { store.fireScenarios[idx] = item }
                else { store.fireScenarios.append(item) }
            }
        }

        _ = store.migrateLegacyDataToMainProfileIfNeeded()
        reconcileCanceledRecurringSeries(in: store)
        _ = store.reconcileQuotaRedemptionTransactionsIfNeeded(recordSyncMutations: true)
        store.invalidateDerivedCaches()
        store.save()
    }

    private func reconcileCanceledRecurringSeries(in store: FinancialDataStore) {
        let canceledByGroup = Dictionary(grouping: store.transactions.filter { $0.seriesGroupId != nil && $0.isCanceledRecurringSeries == true }) { $0.seriesGroupId! }
        guard !canceledByGroup.isEmpty else { return }

        var maxCanceledDateByGroup: [UUID: Date] = [:]
        for (groupId, items) in canceledByGroup {
            if let maxD = items.map(\.date).max() {
                maxCanceledDateByGroup[groupId] = maxD
            }
        }

        store.transactions.removeAll { tx in
            guard let groupId = tx.seriesGroupId,
                  let maxDate = maxCanceledDateByGroup[groupId] else { return false }
            return !tx.isPaid && tx.isCanceledRecurringSeries != true && tx.date > maxDate
        }
        for idx in store.transactions.indices {
            if let groupId = store.transactions[idx].seriesGroupId, maxCanceledDateByGroup[groupId] != nil {
                store.transactions[idx].isCanceledRecurringSeries = true
            }
        }
    }

    private func mergeSyncedProfile(_ item: FinancialProfile, into store: FinancialDataStore) {
        if let idx = store.profiles.firstIndex(where: { $0.id == item.id }) {
            store.profiles[idx] = item
            return
        }
        if item.isMain, let localMainIdx = store.profiles.firstIndex(where: { $0.isMain }) {
            let oldMainId = store.profiles[localMainIdx].id
            store.profiles[localMainIdx] = item
            for i in store.accounts.indices where store.accounts[i].profileId == oldMainId {
                store.accounts[i].profileId = item.id
            }
            for i in store.transactions.indices {
                if store.transactions[i].profileId == oldMainId { store.transactions[i].profileId = item.id }
                if store.transactions[i].targetProfileId == oldMainId { store.transactions[i].targetProfileId = item.id }
            }
            for i in store.provisions.indices where store.provisions[i].profileId == oldMainId {
                store.provisions[i].profileId = item.id
            }
            for i in store.categoryQuotas.indices where store.categoryQuotas[i].profileId == oldMainId {
                store.categoryQuotas[i].profileId = item.id
            }
            if store.activeProfileId == oldMainId {
                store.activeProfileId = item.id
            }
            return
        }
        store.profiles.append(item)
    }

    public func triggerInitialSeed() {
        guard let store, canSync, !isSeeding else { return }

        isSeeding = true
        seedProgress = 0.0
        seedStatusText = "Iniciando preparação da base..."

        let profiles = store.profiles
        let accounts = store.accounts
        let creditCards = store.creditCards
        let creditCardInvoices = store.creditCardInvoices
        let categories = store.categories
        let transactions = store.transactions
        let investments = store.investments
        let debts = store.debts
        let contracts = store.contracts
        let provisions = store.provisions
        let quotas = store.categoryQuotas
        let sinkingFunds = store.sinkingFunds
        let scenarios = store.whatIfScenarios
        let insights = store.insights
        let reviews = store.monthlyReviews
        let mlProfiles = store.mlBehavioralProfile.lastTrainedAt != nil ? [store.mlBehavioralProfile] : []
        let rules = store.reconciliationRules
        let assets = store.assets
        let incomeSources = store.incomeSources
        let netWorthSnapshots = store.netWorthSnapshots
        let fireScenarios = store.fireScenarios
        let countParts: [Int] = [
            profiles.count, accounts.count, creditCards.count, creditCardInvoices.count,
            categories.count, transactions.count, investments.count,
            debts.count, contracts.count, provisions.count,
            quotas.count, sinkingFunds.count, scenarios.count,
            insights.count, reviews.count, mlProfiles.count,
            rules.count, assets.count, incomeSources.count,
            netWorthSnapshots.count, fireScenarios.count
        ]
        let totalCount = countParts.reduce(0, +)

        Task { [weak self] in
            guard let self else { return }

            let encoder = JSONEncoder()
            encoder.keyEncodingStrategy = .convertToSnakeCase
            encoder.dateEncodingStrategy = .iso8601

            var processed = 0
            var allMutations: [LocalSyncMutation] = []
            allMutations.reserveCapacity(totalCount)

            @MainActor
            func processBatch<T: Codable & Sendable>(items: [T], entityName: String, idKeyPath: KeyPath<T, UUID> & Sendable, progressLabel: String) async {
                let mutations = await Task.detached(priority: .userInitiated) { () -> [LocalSyncMutation] in
                    var batchList: [LocalSyncMutation] = []
                    batchList.reserveCapacity(items.count)
                    for item in items {
                        let entityId = item[keyPath: idKeyPath]
                        let payloadJSON: String? = {
                            guard let data = try? encoder.encode(item) else { return nil }
                            return String(data: data, encoding: .utf8)
                        }()
                        let mutation = LocalSyncMutation(
                            entityName: entityName,
                            entityId: entityId,
                            operation: .insert,
                            updatedAt: Date(),
                            payloadJSON: payloadJSON
                        )
                        batchList.append(mutation)
                    }
                    return batchList
                }.value

                allMutations.append(contentsOf: mutations)
                processed += items.count
                self.seedProgress = totalCount > 0 ? Double(processed) / Double(totalCount) : 1.0
                self.seedStatusText = "\(progressLabel) (\(processed)/\(totalCount))..."
                await Task.yield()
            }

            await processBatch(items: profiles, entityName: "financial_profiles", idKeyPath: \.id, progressLabel: "Perfis")
            await processBatch(items: accounts, entityName: "bank_accounts", idKeyPath: \.id, progressLabel: "Contas")
            await processBatch(items: creditCards, entityName: "credit_cards", idKeyPath: \.id, progressLabel: "Cartões de Crédito")
            await processBatch(items: creditCardInvoices, entityName: "credit_card_invoices", idKeyPath: \.id, progressLabel: "Faturas")
            await processBatch(items: categories, entityName: "categories", idKeyPath: \.id, progressLabel: "Categorias")
            await processBatch(items: transactions, entityName: "financial_transactions", idKeyPath: \.id, progressLabel: "Transações")
            await processBatch(items: investments, entityName: "investment_items", idKeyPath: \.id, progressLabel: "Investimentos")
            await processBatch(items: debts, entityName: "debt_items", idKeyPath: \.id, progressLabel: "Dívidas")
            await processBatch(items: contracts, entityName: "credit_contracts", idKeyPath: \.id, progressLabel: "Contratos")
            await processBatch(items: provisions, entityName: "category_provisions", idKeyPath: \.id, progressLabel: "Provisões")
            await processBatch(items: quotas, entityName: "category_quota_rules", idKeyPath: \.id, progressLabel: "Cotas")
            await processBatch(items: sinkingFunds, entityName: "sinking_funds", idKeyPath: \.id, progressLabel: "Sinking Funds")
            await processBatch(items: scenarios, entityName: "what_if_scenarios", idKeyPath: \.id, progressLabel: "Cenários What-If")
            await processBatch(items: insights, entityName: "financial_insights", idKeyPath: \.id, progressLabel: "Insights")
            await processBatch(items: reviews, entityName: "monthly_reviews", idKeyPath: \.id, progressLabel: "Revisões Mensais")
            await processBatch(items: mlProfiles, entityName: "ml_behavioral_profiles", idKeyPath: \.id, progressLabel: "Perfil ML")
            await processBatch(items: rules, entityName: "reconciliation_rules", idKeyPath: \.id, progressLabel: "Regras de Conciliação")
            await processBatch(items: assets, entityName: "asset_items", idKeyPath: \.id, progressLabel: "Patrimônio")
            await processBatch(items: incomeSources, entityName: "income_sources", idKeyPath: \.id, progressLabel: "Fontes de Renda")
            await processBatch(items: netWorthSnapshots, entityName: "net_worth_snapshots", idKeyPath: \.id, progressLabel: "Histórico Net Worth")
            await processBatch(items: fireScenarios, entityName: "fire_scenarios", idKeyPath: \.id, progressLabel: "Cenários FIRE")

            for mutation in allMutations {
                self.enqueueMutation(mutation)
            }
            self.saveOutboxQueue()
            self.pendingMutationsCount = self.outboxQueue.count
            self.isSeeding = false
            self.seedProgress = 1.0
            self.seedStatusText = ""
            self.syncStatus = .outOfSync(pendingCount: self.outboxQueue.count, reason: "Pronto para sincronizar")

            self.performSync()
        }
    }

    private func saveOutboxQueue() {
        guard let data = try? JSONEncoder().encode(outboxQueue) else { return }
        try? data.write(to: outboxFileURL, options: .atomic)
    }

    private func loadOutboxQueue() {
        guard let data = try? Data(contentsOf: outboxFileURL),
              let decoded = try? JSONDecoder().decode([LocalSyncMutation].self, from: data) else {
            self.outboxQueue = []
            return
        }

        // Deduplicação automática: preserva apenas a versão mais recente de cada entidade
        var deduped: [LocalSyncMutation] = []
        var seen = Set<String>()
        for mut in decoded.reversed() {
            let key = "\(mut.entityName)_\(mut.entityId)"
            if !seen.contains(key) {
                seen.insert(key)
                deduped.append(mut)
            }
        }
        self.outboxQueue = deduped.reversed()
        self.pendingMutationsCount = self.outboxQueue.count
    }

    // MARK: - Asset Bucket Sync (Upload & Download)
    private func loadAssetRegistry() {
        guard let data = try? Data(contentsOf: assetRegistryFileURL),
              let decoded = try? JSONDecoder().decode([String: String].self, from: data) else { return }
        self.assetRegistry = decoded
    }

    private func saveAssetRegistry() {
        guard let data = try? JSONEncoder().encode(assetRegistry) else { return }
        try? data.write(to: assetRegistryFileURL, options: [.atomic])
    }

    private static func mimeType(forPath path: String) -> String {
        switch URL(fileURLWithPath: path).pathExtension.lowercased() {
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "heic": return "image/heic"
        case "pdf": return "application/pdf"
        default: return "application/octet-stream"
        }
    }

    private func ensureAssetUploaded(localPath: String) async -> String? {
        guard !localPath.isEmpty,
              !localPath.hasPrefix("asset://"),
              !localPath.hasPrefix("http://"),
              !localPath.hasPrefix("https://") else { return nil }

        let fileURL = URL(fileURLWithPath: localPath)
        let fileName = fileURL.lastPathComponent
        if let existingRef = assetRegistry[fileName] {
            return existingRef
        }
        guard FileManager.default.fileExists(atPath: localPath) else { return nil }

        do {
            let assetId = try await BackendAPIClient.shared.uploadAssetFile(
                baseURL: baseURLString,
                fileURL: fileURL,
                mimeType: Self.mimeType(forPath: localPath)
            )
            let ref = "asset://\(assetId.uuidString)/\(fileName)"
            assetRegistry[fileName] = ref
            saveAssetRegistry()
            return ref
        } catch {
            print("⚠️ [CloudSync] Falha ao enviar asset \(fileName) para o bucket: \(error.localizedDescription)")
            return nil
        }
    }

    private func syncPendingLocalAssetsIfNeeded(store: FinancialDataStore) async {
        guard NSClassFromString("XCTestCase") == nil else { return }

        for account in store.accounts {
            if let path = account.customImagePath, !path.isEmpty, !path.hasPrefix("asset://") {
                let fileName = URL(fileURLWithPath: path).lastPathComponent
                let wasKnown = assetRegistry[fileName] != nil
                if await ensureAssetUploaded(localPath: path) != nil && !wasKnown {
                    if !outboxQueue.contains(where: { $0.entityName == "bank_accounts" && $0.entityId == account.id }) {
                        recordLocalMutation(entityName: "bank_accounts", entityId: account.id, operation: .upsert, entity: account)
                    }
                }
            }
        }
        for card in store.creditCards {
            if let path = card.customImagePath, !path.isEmpty, !path.hasPrefix("asset://") {
                let fileName = URL(fileURLWithPath: path).lastPathComponent
                let wasKnown = assetRegistry[fileName] != nil
                if await ensureAssetUploaded(localPath: path) != nil && !wasKnown {
                    if !outboxQueue.contains(where: { $0.entityName == "credit_cards" && $0.entityId == card.id }) {
                        recordLocalMutation(entityName: "credit_cards", entityId: card.id, operation: .upsert, entity: card)
                    }
                }
            }
        }
        for debt in store.debts {
            if let path = debt.customImagePath, !path.isEmpty, !path.hasPrefix("asset://") {
                let fileName = URL(fileURLWithPath: path).lastPathComponent
                let wasKnown = assetRegistry[fileName] != nil
                if await ensureAssetUploaded(localPath: path) != nil && !wasKnown {
                    if !outboxQueue.contains(where: { $0.entityName == "debt_items" && $0.entityId == debt.id }) {
                        recordLocalMutation(entityName: "debt_items", entityId: debt.id, operation: .upsert, entity: debt)
                    }
                }
            }
        }
        for tx in store.transactions {
            if let path = tx.attachmentPath, !path.isEmpty, !path.hasPrefix("asset://") {
                let fileName = URL(fileURLWithPath: path).lastPathComponent
                let wasKnown = assetRegistry[fileName] != nil
                if await ensureAssetUploaded(localPath: path) != nil && !wasKnown {
                    if !outboxQueue.contains(where: { $0.entityName == "financial_transactions" && $0.entityId == tx.id }) {
                        recordLocalMutation(entityName: "financial_transactions", entityId: tx.id, operation: .upsert, entity: tx)
                    }
                }
            }
        }
    }

    private func rewriteAssetReferencesInPayload(_ dict: inout [String: AnyCodableValue]) {
        for key in ["customImagePath", "custom_image_path", "attachmentPath", "attachment_path"] {
            if let val = dict[key]?.value as? String,
               !val.isEmpty,
               !val.hasPrefix("asset://") {
                let fileName = URL(fileURLWithPath: val).lastPathComponent
                if let assetRef = assetRegistry[fileName] {
                    dict[key] = .string(assetRef)
                }
            }
        }
    }

    private func downloadMissingRemoteAssetsIfNeeded(store: FinancialDataStore) async {
        guard NSClassFromString("XCTestCase") == nil else { return }

        func resolveAssetRef(_ ref: String) async -> String? {
            guard ref.hasPrefix("asset://") else { return nil }
            let trimmed = String(ref.dropFirst("asset://".count))
            let parts = trimmed.split(separator: "/", maxSplits: 1)
            guard let uuidPart = parts.first, let assetId = UUID(uuidString: String(uuidPart)) else { return nil }
            let fileName = parts.count > 1 ? String(parts[1]) : "\(assetId.uuidString).bin"
            let destURL = store.attachmentsDirectoryURL.appendingPathComponent(fileName)
            if FileManager.default.fileExists(atPath: destURL.path) {
                assetRegistry[fileName] = ref
                return destURL.path
            }
            do {
                let data = try await BackendAPIClient.shared.downloadAssetFile(baseURL: baseURLString, assetId: assetId)
                try data.write(to: destURL, options: [.atomic])
                assetRegistry[fileName] = ref
                saveAssetRegistry()
                return destURL.path
            } catch {
                return nil
            }
        }

        var changed = false
        for idx in store.accounts.indices {
            if let ref = store.accounts[idx].customImagePath, ref.hasPrefix("asset://"),
               let localPath = await resolveAssetRef(ref) {
                store.accounts[idx].customImagePath = localPath
                changed = true
            }
        }
        for idx in store.creditCards.indices {
            if let ref = store.creditCards[idx].customImagePath, ref.hasPrefix("asset://"),
               let localPath = await resolveAssetRef(ref) {
                store.creditCards[idx].customImagePath = localPath
                changed = true
            }
        }
        for idx in store.debts.indices {
            if let ref = store.debts[idx].customImagePath, ref.hasPrefix("asset://"),
               let localPath = await resolveAssetRef(ref) {
                store.debts[idx].customImagePath = localPath
                changed = true
            }
        }
        for idx in store.transactions.indices {
            if let ref = store.transactions[idx].attachmentPath, ref.hasPrefix("asset://"),
               let localPath = await resolveAssetRef(ref) {
                store.transactions[idx].attachmentPath = localPath
                changed = true
            }
        }
        if changed {
            store.save()
        }
    }

    // MARK: - Test Helpers
    public var outboxMutations: [LocalSyncMutation] {
        outboxQueue
    }

    public func enqueueMutationForTesting(_ mutation: LocalSyncMutation) {
        enqueueMutation(mutation)
        pendingMutationsCount = outboxQueue.count
    }

    public func applyServerChangesForTesting(_ response: SyncPushPullResponse, into store: FinancialDataStore) {
        applyServerChanges(response, into: store)
    }
}
