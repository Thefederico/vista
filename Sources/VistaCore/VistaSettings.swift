import Foundation

public enum MenuBarDisplayMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case quotaAndTokens = "quotaAndTokens"
    case quotaOnly = "quotaOnly"
    case tokensOnly = "tokensOnly"
    case iconOnly = "iconOnly"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .quotaAndTokens: return "Both"
        case .quotaOnly: return "Quota"
        case .tokensOnly: return "Tokens"
        case .iconOnly: return "Icon"
        }
    }
}

public enum PrimaryQuotaTarget: String, CaseIterable, Codable, Sendable, Identifiable {
    case gemini5h = "gemini5h"
    case lowest = "lowest"
    case claude5h = "claude5h"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .gemini5h: return "Gemini 5h"
        case .lowest: return "Lowest bucket"
        case .claude5h: return "Claude/GPT 5h"
        }
    }
}

public enum VisualTheme: String, CaseIterable, Codable, Sendable, Identifiable {
    case instrument = "instrument"
    case glass = "glass"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .instrument: return "Instrument"
        case .glass: return "Translucent"
        }
    }
}

public enum RefreshIntervalOption: Int, CaseIterable, Codable, Sendable, Identifiable {
    case oneMinute = 60
    case fiveMinutes = 300
    case fifteenMinutes = 900
    case manual = 0

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .oneMinute: return "1m"
        case .fiveMinutes: return "5m"
        case .fifteenMinutes: return "15m"
        case .manual: return "Manual"
        }
    }
}

public enum TokenWindow: String, CaseIterable, Codable, Sendable, Identifiable {
    case today = "today"
    case sevenDays = "7d"
    case allTime = "all"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .today: return "Today"
        case .sevenDays: return "7 Days"
        case .allTime: return "All Time"
        }
    }
}

public enum ProviderScope: String, CaseIterable, Codable, Sendable, Identifiable {
    case all = "all"
    case antigravity = "antigravity"
    case opencode = "opencode"
    case claudeCode = "claude_code"

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .all: return "All"
        case .antigravity: return "Antigravity"
        case .opencode: return "OpenCode"
        case .claudeCode: return "Claude"
        }
    }

    public var fullName: String {
        switch self {
        case .all: return "All Providers"
        case .antigravity: return "Antigravity"
        case .opencode: return "OpenCode"
        case .claudeCode: return "Claude Code"
        }
    }

    public var isAlpha: Bool {
        self == .claudeCode
    }

    public var providerId: ProviderID? {
        switch self {
        case .all: return nil
        case .antigravity: return .antigravity
        case .opencode: return .opencode
        case .claudeCode: return .claudeCode
        }
    }
}

public final class VistaPreferences: ObservableObject, @unchecked Sendable {
    @Published public var displayMode: MenuBarDisplayMode { didSet { save() } }
    @Published public var quotaTarget: PrimaryQuotaTarget { didSet { save() } }
    @Published public var theme: VisualTheme { didSet { save() } }
    @Published public var refreshInterval: RefreshIntervalOption { didSet { save() } }
    @Published public var selectedWindow: TokenWindow { didSet { save() } }
    @Published public var selectedProvider: ProviderScope { didSet { save() } }
    @Published public var showCacheSeparately: Bool { didSet { save() } }
    @Published public var showDailyChart: Bool { didSet { save() } }
    @Published public var showRecentSessions: Bool { didSet { save() } }
    @Published public var showLowQuotaBadge: Bool { didSet { save() } }
    @Published public var showQuotaHistory: Bool { didSet { save() } }
    @Published public var showProviderBreakdown: Bool { didSet { save() } }
    @Published public var autoCheckUpdates: Bool { didSet { save() } }
    @Published public var opencodeApiKey: String { didSet { save() } }
    @Published public var deviceId: String { didSet { save() } }
    @Published public var deviceName: String { didSet { save() } }
    @Published public var syncSharingEnabled: Bool { didSet { save() } }
    @Published public var syncPort: Int { didSet { save() } }
    @Published public var syncAuthToken: String { didSet { save() } }
    @Published public var syncPeers: [SyncPeerConfig] { didSet { save() } }
    @Published public var deviceScope: DeviceScope { didSet { save() } }

    public static let opencodeApiKeyStorageKey = "vista.pref.opencodeApiKey"

    private let defaults: UserDefaults
    private let prefix = "vista.pref."

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.displayMode = defaults.string(forKey: prefix + "displayMode").flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .quotaAndTokens
        self.quotaTarget = defaults.string(forKey: prefix + "quotaTarget").flatMap(PrimaryQuotaTarget.init(rawValue:)) ?? .gemini5h
        self.theme = defaults.string(forKey: prefix + "theme").flatMap(VisualTheme.init(rawValue:)) ?? .instrument
        let rawRefresh = defaults.object(forKey: prefix + "refreshInterval") as? Int
        self.refreshInterval = rawRefresh.flatMap(RefreshIntervalOption.init(rawValue:)) ?? .fiveMinutes
        self.selectedWindow = defaults.string(forKey: prefix + "selectedWindow").flatMap(TokenWindow.init(rawValue:)) ?? .today
        self.selectedProvider = defaults.string(forKey: prefix + "selectedProvider").flatMap(ProviderScope.init(rawValue:)) ?? .antigravity
        self.showCacheSeparately = defaults.object(forKey: prefix + "showCacheSeparately") as? Bool ?? true
        self.showDailyChart = defaults.object(forKey: prefix + "showDailyChart") as? Bool ?? true
        self.showRecentSessions = defaults.object(forKey: prefix + "showRecentSessions") as? Bool ?? true
        self.showLowQuotaBadge = defaults.object(forKey: prefix + "showLowQuotaBadge") as? Bool ?? true
        self.showQuotaHistory = defaults.object(forKey: prefix + "showQuotaHistory") as? Bool ?? true
        self.showProviderBreakdown = defaults.object(forKey: prefix + "showProviderBreakdown") as? Bool ?? true
        self.autoCheckUpdates = defaults.object(forKey: prefix + "autoCheckUpdates") as? Bool ?? true
        self.opencodeApiKey = defaults.string(forKey: Self.opencodeApiKeyStorageKey) ?? ""

        if let storedDeviceId = defaults.string(forKey: prefix + "deviceId"), !storedDeviceId.isEmpty {
            self.deviceId = storedDeviceId
        } else {
            let generated = UUID().uuidString
            defaults.set(generated, forKey: prefix + "deviceId")
            self.deviceId = generated
        }
        let defaultHostName = Host.current().localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.deviceName = defaults.string(forKey: prefix + "deviceName").flatMap { $0.isEmpty ? nil : $0 }
            ?? (defaultHostName?.isEmpty == false ? defaultHostName! : "This Mac")
        self.syncSharingEnabled = defaults.object(forKey: prefix + "syncSharingEnabled") as? Bool ?? false
        let storedPort = defaults.object(forKey: prefix + "syncPort") as? Int
        self.syncPort = storedPort.flatMap { (1...65535).contains($0) ? $0 : nil } ?? SyncPeerConfig.defaultPort
        self.syncAuthToken = defaults.string(forKey: prefix + "syncAuthToken") ?? ""
        if let peersData = defaults.data(forKey: prefix + "syncPeers"),
           let decodedPeers = try? JSONDecoder().decode([SyncPeerConfig].self, from: peersData) {
            self.syncPeers = decodedPeers
        } else {
            self.syncPeers = []
        }
        self.deviceScope = defaults.string(forKey: prefix + "deviceScope").flatMap(DeviceScope.init(rawValue:)) ?? .allMacs
    }

    private func save() {
        defaults.set(displayMode.rawValue, forKey: prefix + "displayMode")
        defaults.set(quotaTarget.rawValue, forKey: prefix + "quotaTarget")
        defaults.set(theme.rawValue, forKey: prefix + "theme")
        defaults.set(refreshInterval.rawValue, forKey: prefix + "refreshInterval")
        defaults.set(selectedWindow.rawValue, forKey: prefix + "selectedWindow")
        defaults.set(selectedProvider.rawValue, forKey: prefix + "selectedProvider")
        defaults.set(showCacheSeparately, forKey: prefix + "showCacheSeparately")
        defaults.set(showDailyChart, forKey: prefix + "showDailyChart")
        defaults.set(showRecentSessions, forKey: prefix + "showRecentSessions")
        defaults.set(showLowQuotaBadge, forKey: prefix + "showLowQuotaBadge")
        defaults.set(showQuotaHistory, forKey: prefix + "showQuotaHistory")
        defaults.set(showProviderBreakdown, forKey: prefix + "showProviderBreakdown")
        defaults.set(autoCheckUpdates, forKey: prefix + "autoCheckUpdates")
        defaults.set(opencodeApiKey, forKey: Self.opencodeApiKeyStorageKey)
        defaults.set(deviceId, forKey: prefix + "deviceId")
        defaults.set(deviceName, forKey: prefix + "deviceName")
        defaults.set(syncSharingEnabled, forKey: prefix + "syncSharingEnabled")
        defaults.set(syncPort, forKey: prefix + "syncPort")
        defaults.set(syncAuthToken, forKey: prefix + "syncAuthToken")
        if let peersData = try? JSONEncoder().encode(syncPeers) {
            defaults.set(peersData, forKey: prefix + "syncPeers")
        }
        defaults.set(deviceScope.rawValue, forKey: prefix + "deviceScope")
    }
}

public enum StatusBarFormatter {
    public static func selectPrimaryBucket(from snapshot: QuotaSnapshot?, target: PrimaryQuotaTarget) -> QuotaBucket? {
        guard let snapshot else { return nil }
        let all = snapshot.groups.flatMap(\.buckets)
        switch target {
        case .gemini5h:
            return all.first(where: { $0.id == "gemini-5h" }) ?? snapshot.primaryBucket
        case .claude5h:
            return all.first(where: { $0.id == "3p-5h" }) ?? snapshot.primaryBucket
        case .lowest:
            return all.min(by: { $0.clampedFraction < $1.clampedFraction })
        }
    }

    public static func statusTitle(
        mode: MenuBarDisplayMode,
        bucket: QuotaBucket?,
        todayTokens: Int64
    ) -> String {
        let pctStr = bucket.map { "\($0.remainingPercent)%" } ?? "—%"
        let tokStr = VistaFormat.compactTokens(todayTokens)
        switch mode {
        case .quotaAndTokens:
            return " \(pctStr) · \(tokStr)"
        case .quotaOnly:
            return " \(pctStr)"
        case .tokensOnly:
            return " \(tokStr)"
        case .iconOnly:
            return ""
        }
    }

    /// Selects the widest display mode from `requested` downward that fits within `availableWidth`.
    /// When `availableWidth` is `nil` (no notch / unconstrained), returns `requested`.
    public static func effectiveDisplayMode(
        requested: MenuBarDisplayMode,
        supportsQuota: Bool,
        availableWidth: CGFloat?,
        widthForMode: (MenuBarDisplayMode) -> CGFloat
    ) -> MenuBarDisplayMode {
        guard let availableWidth else { return requested }
        let candidates: [MenuBarDisplayMode]
        switch requested {
        case .quotaAndTokens:
            candidates = [.quotaAndTokens, supportsQuota ? .quotaOnly : .tokensOnly, .iconOnly]
        case .quotaOnly:
            candidates = [.quotaOnly, .iconOnly]
        case .tokensOnly:
            candidates = [.tokensOnly, .iconOnly]
        case .iconOnly:
            candidates = [.iconOnly]
        }
        for mode in candidates where widthForMode(mode) <= availableWidth {
            return mode
        }
        return .iconOnly
    }

    /// Computes a bounded scroll area height so the popover (including header, switcher, footer,
    /// and NSPopover arrow) stays completely inside the target screen's visible frame.
    public static func popoverScrollHeight(forScreenVisibleHeight visibleHeight: CGFloat) -> CGFloat {
        min(560, max(280, visibleHeight - 190))
    }
}
