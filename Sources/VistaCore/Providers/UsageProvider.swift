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

    public init(providers: [any UsageProvider], historyStore: HistoryStore? = nil) {
        self.providers = providers
        self.historyStore = historyStore
    }

    public static func makeDefault(historyStore: HistoryStore? = nil) -> ProviderRegistry {
        let store = historyStore ?? (try? HistoryStore())
        return ProviderRegistry(
            providers: [
                AntigravityProvider(),
                OpenCodeProvider(),
                ClaudeCodeProvider()
            ],
            historyStore: store
        )
    }

    public func refreshAll(now: Date = Date()) async -> [ProviderSnapshot] {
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
                    if let persisted = try? historyStore.loadTokenSummary(providerId: pid, now: now) {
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
                if let cached = try? historyStore?.loadTokenSummary(providerId: pid, now: now) {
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

    public func loadCombinedTokens(now: Date = Date()) -> TokenSummary {
        (try? historyStore?.loadTokenSummary(providerId: nil, now: now)) ?? .empty
    }

    public func loadQuotaHistory(providerId: ProviderID, bucketId: String? = nil, limit: Int = 40) -> [QuotaHistoryPoint] {
        (try? historyStore?.loadQuotaHistory(providerId: providerId.rawValue, bucketId: bucketId, limit: limit)) ?? []
    }
}
