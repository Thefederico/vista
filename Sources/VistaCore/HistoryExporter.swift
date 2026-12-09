import Foundation

public enum HistoryExporter {
    public struct ExportPayload: Codable, Sendable {
        public let exportedAt: Date
        public let databasePath: String
        public let combined: TokenSummary
        public let providers: [String: TokenSummary]
        public let quotaHistoryByProvider: [String: [QuotaHistoryPoint]]
    }

    public static func exportJSON(store: HistoryStore, now: Date = Date()) throws -> Data {
        let combined = try store.loadTokenSummary(providerId: nil, now: now)
        var byProvider: [String: TokenSummary] = [:]
        var quotaHistoryByProvider: [String: [QuotaHistoryPoint]] = [:]
        for pid in ProviderID.allCases {
            byProvider[pid.rawValue] = try store.loadTokenSummary(providerId: pid.rawValue, now: now)
            let qh = try store.loadQuotaHistory(providerId: pid.rawValue, bucketId: nil, limit: 100)
            if !qh.isEmpty {
                quotaHistoryByProvider[pid.rawValue] = qh
            }
        }
        let payload = ExportPayload(
            exportedAt: now,
            databasePath: store.databaseURL.path,
            combined: combined,
            providers: byProvider,
            quotaHistoryByProvider: quotaHistoryByProvider
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }
}
