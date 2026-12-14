import Foundation

public enum ProviderID: String, CaseIterable, Codable, Sendable, Identifiable {
    case antigravity = "antigravity"
    case opencode = "opencode"
    case claudeCode = "claude_code"

    public var id: String { rawValue }
}

public struct ProviderCapabilities: Equatable, Sendable {
    public let displayName: String
    public let shortLabel: String
    public let supportsQuota: Bool
    public let isAlpha: Bool
    public let statusNote: String?

    public init(
        displayName: String,
        shortLabel: String,
        supportsQuota: Bool,
        isAlpha: Bool,
        statusNote: String? = nil
    ) {
        self.displayName = displayName
        self.shortLabel = shortLabel
        self.supportsQuota = supportsQuota
        self.isAlpha = isAlpha
        self.statusNote = statusNote
    }
}

public struct ProviderSnapshot: Equatable, Sendable, Identifiable {
    public var id: String { providerId.rawValue }
    public let providerId: ProviderID
    public let capabilities: ProviderCapabilities
    public let quota: QuotaSnapshot?
    public let quotaError: String?
    public let tokens: TokenSummary
    public let scanError: String?

    public init(
        providerId: ProviderID,
        capabilities: ProviderCapabilities,
        quota: QuotaSnapshot?,
        quotaError: String?,
        tokens: TokenSummary,
        scanError: String?
    ) {
        self.providerId = providerId
        self.capabilities = capabilities
        self.quota = quota
        self.quotaError = quotaError
        self.tokens = tokens
        self.scanError = scanError
    }
}

public protocol UsageProvider: Sendable {
    var providerId: ProviderID { get }
    var capabilities: ProviderCapabilities { get }
    func fetchQuota() async -> Result<QuotaSnapshot, Error>?
    func scanTokens(now: Date) -> Result<TokenSummary, Error>
}

public actor ProviderRegistry {
    private let providers: [any UsageProvider]
    private let historyStore: HistoryStore?
    private lazy var syncCoordinator = SyncCoordinator(historyStore: historyStore)
    public let historyError: String?

    public init(providers: [any UsageProvider], historyStore: HistoryStore? = nil, historyError: String? = nil) {
        self.providers = providers
        self.historyStore = historyStore
        self.historyError = historyError
    }

    public static func makeDefault(historyStore: HistoryStore? = nil) -> ProviderRegistry {
        var resolvedStore = historyStore
        var initError: String? = nil
        if resolvedStore == nil {
            do {
                resolvedStore = try HistoryStore()
            } catch {
                initError = error.localizedDescription
            }
        }
        return ProviderRegistry(
            providers: [
                AntigravityProvider(),
                OpenCodeProvider(),
                ClaudeCodeProvider()
            ],
            historyStore: resolvedStore,
            historyError: initError
        )
    }

    public func refreshAll(now: Date = Date(), includeRemote: Bool = false) async -> [ProviderSnapshot] {
        var results: [ProviderSnapshot] = []
        for provider in providers {
            let pid = provider.providerId.rawValue
            var quota: QuotaSnapshot? = nil
            var quotaError: String? = nil

            if let quotaResult = await provider.fetchQuota() {
                switch quotaResult {
                case .success(let snap):
                    quota = snap
                    try? historyStore?.recordQuotaSnapshot(snap, providerId: pid)
                case .failure(let err):
                    quotaError = err.localizedDescription
                    quota = try? historyStore?.loadLatestQuotaSnapshot(providerId: pid)
                }
            }

            var tokens: TokenSummary = .empty
            var scanError: String? = nil
            switch provider.scanTokens(now: now) {
            case .success(let fresh):
                if let historyStore {
                    try? historyStore.syncTokenSummary(fresh, providerId: pid, now: now)
                    if let persisted = try? historyStore.loadCombinedTokenSummary(providerId: pid, includeRemote: includeRemote, now: now) {
                        tokens = TokenSummary(
                            today: persisted.today,
                            last7Days: persisted.last7Days,
                            allTime: persisted.allTime,
                            byModelToday: persisted.byModelToday.isEmpty ? fresh.byModelToday : persisted.byModelToday,
                            byModel7Days: persisted.byModel7Days.isEmpty ? fresh.byModel7Days : persisted.byModel7Days,
                            byModelAllTime: persisted.byModelAllTime.isEmpty ? fresh.byModelAllTime : persisted.byModelAllTime,
                            daily7Days: persisted.daily7Days,
                            recentSessions: persisted.recentSessions.isEmpty ? fresh.recentSessions : persisted.recentSessions,
                            scannedFiles: max(fresh.scannedFiles, persisted.scannedFiles),
                            skippedMalformedLines: fresh.skippedMalformedLines,
                            scanDurationMs: fresh.scanDurationMs,
                            scannedAt: now
                        )
                    } else {
                        tokens = fresh
                    }
                } else {
                    tokens = fresh
                }
            case .failure(let err):
                scanError = err.localizedDescription
                if let cached = try? historyStore?.loadCombinedTokenSummary(providerId: pid, includeRemote: includeRemote, now: now) {
                    tokens = cached
                }
            }

            results.append(ProviderSnapshot(
                providerId: provider.providerId,
                capabilities: provider.capabilities,
                quota: quota,
                quotaError: quotaError,
                tokens: tokens,
                scanError: scanError
            ))
        }
        return results
    }

    public func loadCombinedTokens(includeRemote: Bool = false, now: Date = Date()) -> TokenSummary {
        (try? historyStore?.loadCombinedTokenSummary(providerId: nil, includeRemote: includeRemote, now: now)) ?? .empty
    }

    public func loadSyncedPeers() -> [SyncedPeerStatus] {
        (try? historyStore?.loadSyncedPeers()) ?? []
    }

    public func loadRemoteLatestQuotas(providerId: ProviderID) -> [(deviceName: String, snapshot: QuotaSnapshot)] {
        (try? historyStore?.loadRemoteLatestQuotas(providerId: providerId.rawValue)) ?? []
    }

    public func removeSyncedPeer(deviceId: String) {
        try? historyStore?.removeSyncedPeer(deviceId: deviceId)
    }

    public func configureSyncServer(
        enabled: Bool,
        port: Int,
        authToken: String,
        deviceId: String,
        deviceName: String
    ) async throws -> UInt16? {
        try await syncCoordinator.configureServer(
            enabled: enabled,
            port: port,
            authToken: authToken,
            deviceId: deviceId,
            deviceName: deviceName
        )
    }

    public func syncPeers(_ peers: [SyncPeerConfig], now: Date = Date()) async -> [SyncedPeerStatus] {
        await syncCoordinator.syncPeers(peers, now: now)
    }

    public func exportHistoryJSON() throws -> Data {
        guard let historyStore else {
            throw HistoryStoreError.openFailed(historyError ?? "SQLite history store unavailable")
        }
        return try HistoryExporter.exportJSON(store: historyStore)
    }

    public static func combineInMemory(_ summaries: [TokenSummary], now: Date = Date()) -> TokenSummary {
        guard !summaries.isEmpty else { return .empty }
        var today = TokenCounts()
        var last7 = TokenCounts()
        var allTime = TokenCounts()
        var modelToday: [String: TokenCounts] = [:]
        var model7d: [String: TokenCounts] = [:]
        var modelAll: [String: TokenCounts] = [:]
        var dailyByOffset: [Int: TokenCounts] = [:]
        var allSessions: [SessionTokenUsage] = []
        var totalFiles = 0
        var totalMalformed = 0
        var totalMs = 0.0

        for s in summaries {
            today.add(s.today)
            last7.add(s.last7Days)
            allTime.add(s.allTime)
            for m in s.byModelToday { modelToday[m.model, default: TokenCounts()].add(m.counts) }
            for m in s.byModel7Days { model7d[m.model, default: TokenCounts()].add(m.counts) }
            for m in s.byModelAllTime { modelAll[m.model, default: TokenCounts()].add(m.counts) }
            for (idx, pt) in s.daily7Days.enumerated() { dailyByOffset[idx, default: TokenCounts()].add(pt.counts) }
            allSessions.append(contentsOf: s.recentSessions)
            totalFiles += s.scannedFiles
            totalMalformed += s.skippedMalformedLines
            totalMs += s.scanDurationMs
        }

        let templateDaily = summaries.first(where: { !$0.daily7Days.isEmpty })?.daily7Days ?? []
        let combinedDaily = templateDaily.enumerated().map { idx, pt in
            DailyTokenPoint(dayStart: pt.dayStart, label: pt.label, counts: dailyByOffset[idx] ?? TokenCounts())
        }
        let sortModels: ([String: TokenCounts]) -> [ModelTokenUsage] = { dict in
            dict.map { ModelTokenUsage(model: $0.key, counts: $0.value) }.sorted { $0.counts.total > $1.counts.total }
        }
        let sortedSessions = allSessions.sorted { $0.lastModified > $1.lastModified }.prefix(15).map { $0 }

        return TokenSummary(
            today: today,
            last7Days: last7,
            allTime: allTime,
            byModelToday: sortModels(modelToday),
            byModel7Days: sortModels(model7d),
            byModelAllTime: sortModels(modelAll),
            daily7Days: combinedDaily,
            recentSessions: sortedSessions,
            scannedFiles: totalFiles,
            skippedMalformedLines: totalMalformed,
            scanDurationMs: totalMs,
            scannedAt: now
        )
    }

    public func loadQuotaHistory(providerId: ProviderID, bucketId: String? = nil, limit: Int = 40) -> [QuotaHistoryPoint] {
        (try? historyStore?.loadQuotaHistory(providerId: providerId.rawValue, bucketId: bucketId, limit: limit)) ?? []
    }
}
