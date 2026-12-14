import Foundation

public enum DeviceScope: String, CaseIterable, Codable, Sendable, Identifiable {
    case thisMac = "thisMac"
    case allMacs = "allMacs"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .thisMac: return "This Mac"
        case .allMacs: return "All Macs"
        }
    }
}

public struct SyncPeerConfig: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var host: String
    public var port: Int
    public var authToken: String
    public var isEnabled: Bool

    public static let defaultPort = 48215

    public init(
        id: UUID = UUID(),
        name: String,
        host: String,
        port: Int = SyncPeerConfig.defaultPort,
        authToken: String = "",
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        self.port = (1...65535).contains(port) ? port : SyncPeerConfig.defaultPort
        self.authToken = authToken
        self.isEnabled = isEnabled
    }

    public var endpoint: String {
        "\(host):\(port)"
    }

    public var baseURL: URL? {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "http"
        components.host = trimmed
        components.port = port
        return components.url
    }
}

public struct SyncedPeerStatus: Codable, Equatable, Sendable, Identifiable {
    public var id: String { deviceId }
    public let deviceId: String
    public let deviceName: String
    public let endpoint: String
    public let lastSyncAt: Date?
    public let lastError: String?

    public init(
        deviceId: String,
        deviceName: String,
        endpoint: String,
        lastSyncAt: Date?,
        lastError: String?
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.endpoint = endpoint
        self.lastSyncAt = lastSyncAt
        self.lastError = lastError
    }
}

public struct SyncedProviderData: Codable, Equatable, Sendable {
    public let providerId: String
    public let latestQuota: QuotaSnapshot?
    public let dailyUsage: [DailyTokenPoint]
    public let recentSessions: [SessionTokenUsage]
    public let allTime: TokenCounts
    public let byModelToday: [ModelTokenUsage]
    public let byModel7Days: [ModelTokenUsage]
    public let byModelAllTime: [ModelTokenUsage]

    public init(
        providerId: String,
        latestQuota: QuotaSnapshot?,
        dailyUsage: [DailyTokenPoint],
        recentSessions: [SessionTokenUsage],
        allTime: TokenCounts,
        byModelToday: [ModelTokenUsage],
        byModel7Days: [ModelTokenUsage],
        byModelAllTime: [ModelTokenUsage]
    ) {
        self.providerId = providerId
        self.latestQuota = latestQuota
        self.dailyUsage = dailyUsage
        self.recentSessions = recentSessions
        self.allTime = allTime
        self.byModelToday = byModelToday
        self.byModel7Days = byModel7Days
        self.byModelAllTime = byModelAllTime
    }
}

public struct SyncPayload: Codable, Equatable, Sendable {
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let deviceId: String
    public let deviceName: String
    public let exportedAt: Date
    public let providers: [SyncedProviderData]

    public init(
        schemaVersion: Int = SyncPayload.currentSchemaVersion,
        deviceId: String,
        deviceName: String,
        exportedAt: Date = Date(),
        providers: [SyncedProviderData]
    ) {
        self.schemaVersion = schemaVersion
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.exportedAt = exportedAt
        self.providers = providers
    }
}

public struct SyncHealthResponse: Codable, Equatable, Sendable {
    public let status: String
    public let schemaVersion: Int
    public let deviceId: String
    public let deviceName: String

    public init(
        status: String = "ok",
        schemaVersion: Int = SyncPayload.currentSchemaVersion,
        deviceId: String,
        deviceName: String
    ) {
        self.status = status
        self.schemaVersion = schemaVersion
        self.deviceId = deviceId
        self.deviceName = deviceName
    }
}
