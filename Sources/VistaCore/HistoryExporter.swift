import Foundation

public enum HistoryExporter {
    public struct ExportPayload: Codable, Sendable {
        public let exportedAt: Date
        public let databasePath: String
        public let combined: TokenSummary
        public let providers: [String: TokenSummary]
        public let antigravityQuotaHistory: [QuotaHistoryPoint]
    }

    public static func exportJSON(store: HistoryStore, now: Date = Date()) throws -> Data {
        let combined = try store.loadTokenSummary(providerId: nil, now: now)
        var byProvider: [String: TokenSummary] = [:]
        for pid in ProviderID.allCases {
            byProvider[pid.rawValue] = try store.loadTokenSummary(providerId: pid.rawValue, now: now)
        }
        let quotaHistory = try store.loadQuotaHistory(providerId: ProviderID.antigravity.rawValue, limit: 100)
        let payload = ExportPayload(
            exportedAt: now,
            databasePath: store.databaseURL.path,
            combined: combined,
            providers: byProvider,
            antigravityQuotaHistory: quotaHistory
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }
}
