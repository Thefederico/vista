import Foundation
import SQLite3

public enum OpenCodeAuthSource: String, Sendable, Equatable {
    case manual = "Manual token"
    case authFile = "auth.json"
    case configFile = "opencode.json"
    case environment = "Environment"
    case none = "Not found"
}

public enum OpenCodeProviderError: Error, LocalizedError, Sendable {
    case databaseNotFound(String)
    case openFailed(String)
    case quotaRequestFailed(String)
    case invalidQuotaResponse(String)

    public var errorDescription: String? {
        switch self {
        case .databaseNotFound(let path):
            return "OpenCode database not found at \(path)."
        case .openFailed(let detail):
            return "Could not open opencode.db read-only: \(detail)"
        case .quotaRequestFailed(let detail):
            return "OpenCode quota request failed: \(detail)"
        case .invalidQuotaResponse(let detail):
            return "Could not parse OpenCode quota response: \(detail)"
        }
    }
}

private struct OpenCodeAuthEntry: Decodable {
    let type: String?
    let key: String?
    let access: String?
    let token: String?
}

private struct OpenCodeConfigFile: Decodable {
    struct ProviderConfig: Decodable {
        struct Options: Decodable {
            let apiKey: String?
        }
        let options: Options?
    }
    let provider: [String: ProviderConfig]?
}

private struct OpenCodeGoUsageResponse: Decodable {
    struct WindowInfo: Decodable {
        let status: String?
        let percent: Double?
        let resetsAt: String?
    }
    struct Usage: Decodable {
        let rolling: WindowInfo?
        let weekly: WindowInfo?
        let monthly: WindowInfo?
    }
    let usage: Usage?
}

private struct OpenCodeMessageData: Decodable {
    struct Tokens: Decodable {
        struct Cache: Decodable {
            let read: Int64?
            let write: Int64?
        }
        let input: Int64?
        let output: Int64?
        let reasoning: Int64?
        let cache: Cache?
    }
    struct TimeInfo: Decodable {
        let created: Int64?
    }

    let role: String?
    let modelID: String?
    let providerID: String?
    let tokens: Tokens?
    let time: TimeInfo?
}

private struct OpenCodeModelJSON: Decodable {
    let id: String?
}

public final class OpenCodeProvider: UsageProvider, @unchecked Sendable {
    public let providerId: ProviderID = .opencode
    public var capabilities: ProviderCapabilities {
        let resolved = resolveAPIKeyWithSource()
        let hasKey = resolved != nil
        let statusNote: String
        if let resolved {
            statusNote = "Reading ~/.local/share/opencode/opencode.db & OpenCode Go usage (\(resolved.source.rawValue))."
        } else {
            statusNote = "Reading ~/.local/share/opencode/opencode.db read-only. No OpenCode Go key found in auth.json."
        }
        return ProviderCapabilities(
            displayName: "OpenCode",
            shortLabel: "OC",
            supportsQuota: hasKey,
            isAlpha: false,
            statusNote: statusNote
        )
    }

    public let databaseURL: URL
    public let authURL: URL
    public let configURL: URL
    private let manualKeyProvider: (@Sendable () -> String?)?
    private let quotaFetcher: (@Sendable (String) async throws -> Data)?

    public static var defaultDatabaseURL: URL {
        xdgDataHome().appendingPathComponent("opencode/opencode.db")
    }

    public static var defaultAuthURL: URL {
        xdgDataHome().appendingPathComponent("opencode/auth.json")
    }

    public static var defaultConfigURL: URL {
        xdgConfigHome().appendingPathComponent("opencode/opencode.json")
    }

    private static func xdgDataHome() -> URL {
        if let raw = ProcessInfo.processInfo.environment["XDG_DATA_HOME"], !raw.isEmpty {
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/share", isDirectory: true)
    }

    private static func xdgConfigHome() -> URL {
        if let raw = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"], !raw.isEmpty {
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config", isDirectory: true)
    }

    public init(
        databaseURL: URL = OpenCodeProvider.defaultDatabaseURL,
        authURL: URL = OpenCodeProvider.defaultAuthURL,
        configURL: URL = OpenCodeProvider.defaultConfigURL,
        manualKeyProvider: (@Sendable () -> String?)? = {
            UserDefaults.standard.string(forKey: VistaPreferences.opencodeApiKeyStorageKey)
        },
        quotaFetcher: (@Sendable (String) async throws -> Data)? = nil
    ) {
        self.databaseURL = databaseURL
        self.authURL = authURL
        self.configURL = configURL
        self.manualKeyProvider = manualKeyProvider
        self.quotaFetcher = quotaFetcher
    }

    public func resolveAPIKey(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        resolveAPIKeyWithSource(environment: environment)?.key
    }

    public func resolveAPIKeyWithSource(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> (key: String, source: OpenCodeAuthSource)? {
        if let rawManual = manualKeyProvider?()?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawManual.isEmpty {
            return (rawManual, .manual)
        }

        let decoder = JSONDecoder()
        let preferredIDs = ["opencode-go", "opencode", "opencode-zen"]

        if let data = try? Data(contentsOf: authURL),
           let authMap = try? decoder.decode([String: OpenCodeAuthEntry].self, from: data) {
            for pid in preferredIDs {
                if let entry = authMap[pid] {
                    for candidate in [entry.key, entry.access, entry.token] {
                        if let trimmed = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                            return (trimmed, .authFile)
                        }
                    }
                }
            }
        }

        if let data = try? Data(contentsOf: configURL),
           let cfg = try? decoder.decode(OpenCodeConfigFile.self, from: data),
           let providers = cfg.provider {
            for pid in preferredIDs {
                if let rawKey = providers[pid]?.options?.apiKey?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !rawKey.isEmpty {
                    return (rawKey, .configFile)
                }
            }
        }

        for envKey in ["OPENCODE_ZEN_API_KEY", "OPENCODE_API_KEY"] {
            if let raw = environment[envKey]?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
                return (raw, .environment)
            }
        }
        return nil
    }

    public func fetchQuota() async -> Result<QuotaSnapshot, Error>? {
        guard let apiKey = resolveAPIKey() else {
            return nil
        }

        do {
            let data: Data
            if let quotaFetcher {
                data = try await quotaFetcher(apiKey)
            } else {
                data = try await Self.fetchUsageData(apiKey: apiKey)
            }
            let snapshot = try Self.parseQuotaResponse(data)
            return .success(snapshot)
        } catch {
            return .failure(error)
        }
    }

    private static func fetchUsageData(apiKey: String) async throws -> Data {
        guard let url = URL(string: "https://opencode.ai/zen/go/v1/usage") else {
            throw OpenCodeProviderError.quotaRequestFailed("Invalid usage endpoint URL.")
        }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.httpMethod = "GET"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let bodySnippet = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .prefix(160)
            let detail = bodySnippet.map { $0.isEmpty ? "HTTP \(http.statusCode)" : "HTTP \(http.statusCode): \($0)" } ?? "HTTP \(http.statusCode)"
            throw OpenCodeProviderError.quotaRequestFailed(detail)
        }
        return data
    }

    public static func parseQuotaResponse(_ data: Data, now: Date = Date()) throws -> QuotaSnapshot {
        let decoded: OpenCodeGoUsageResponse
        do {
            decoded = try JSONDecoder().decode(OpenCodeGoUsageResponse.self, from: data)
        } catch {
            throw OpenCodeProviderError.invalidQuotaResponse(error.localizedDescription)
        }

        guard let usage = decoded.usage else {
            throw OpenCodeProviderError.invalidQuotaResponse("Missing usage object.")
        }

        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoStd = ISO8601DateFormatter()
        isoStd.formatOptions = [.withInternetDateTime]

        func parseDate(_ raw: String?) -> Date? {
            guard let raw, !raw.isEmpty else { return nil }
            return isoFrac.date(from: raw) ?? isoStd.date(from: raw)
        }

        var buckets: [QuotaBucket] = []
        if let rolling = usage.rolling, let usedPct = rolling.percent {
            buckets.append(QuotaBucket(
                id: "opencode-5h",
                name: "Five Hour Rolling",
                window: "5h",
                remainingFraction: 1.0 - (usedPct / 100.0),
                resetTime: parseDate(rolling.resetsAt)
            ))
        }
        if let weekly = usage.weekly, let usedPct = weekly.percent {
            buckets.append(QuotaBucket(
                id: "opencode-weekly",
                name: "Weekly Limit",
                window: "weekly",
                remainingFraction: 1.0 - (usedPct / 100.0),
                resetTime: parseDate(weekly.resetsAt)
            ))
        }
        if let monthly = usage.monthly, let usedPct = monthly.percent {
            buckets.append(QuotaBucket(
                id: "opencode-monthly",
                name: "Monthly Limit",
                window: "monthly",
                remainingFraction: 1.0 - (usedPct / 100.0),
                resetTime: parseDate(monthly.resetsAt)
            ))
        }

        guard !buckets.isEmpty else {
            throw OpenCodeProviderError.invalidQuotaResponse("No quota windows returned.")
        }

        return QuotaSnapshot(
            description: "OpenCode Go",
            groups: [QuotaGroup(name: "OpenCode Go", buckets: buckets)],
            fetchedAt: now
        )
    }

    public func scanTokens(now: Date = Date()) -> Result<TokenSummary, Error> {
        let start = DispatchTime.now()
        guard FileManager.default.fileExists(atPath: databaseURL.path) else {
            return .success(TokenSummary(
                today: TokenCounts(),
                last7Days: TokenCounts(),
                allTime: TokenCounts(),
                byModelToday: [],
                byModel7Days: [],
                byModelAllTime: [],
                daily7Days: Self.emptyDaily7Days(now: now),
                recentSessions: [],
                scannedFiles: 0,
                skippedMalformedLines: 0,
                scanDurationMs: 0,
                scannedAt: now
            ))
        }

        // Use immutable=1 URI mode so SQLite never creates or touches -shm/-wal on external DBs
        let encodedPath = databaseURL.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? databaseURL.path
        let uriString = "file://\(encodedPath)?mode=ro&immutable=1"

        var db: OpaquePointer?
        let rc = sqlite3_open_v2(uriString, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        guard rc == SQLITE_OK, let db else {
            let msg = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "sqlite3_open_v2 code \(rc)"
            if let db { sqlite3_close(db) }
            return .failure(OpenCodeProviderError.openFailed(msg))
        }
        defer { sqlite3_close(db) }
        sqlite3_busy_timeout(db, 1500)

        let cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        let sevenDaysAgo = cal.date(byAdding: .day, value: -6, to: startToday) ?? startToday

        var todayCounts = TokenCounts()
        var sevenDaysCounts = TokenCounts()
        var allTimeCounts = TokenCounts()

        var modelToday: [String: TokenCounts] = [:]
        var model7Days: [String: TokenCounts] = [:]
        var modelAllTime: [String: TokenCounts] = [:]
        var dailyBuckets: [Date: TokenCounts] = [:]
        var sessionBuckets: [String: TokenCounts] = [:]
        var sessionModels: [String: [String: Int64]] = [:]
        var sessionLastMod: [String: Date] = [:]
        var sessionTitles: [String: String] = [:]
        var sessionWorkingDirs: [String: String] = [:]

        var skippedMalformed = 0
        var scannedRows = 0
        let decoder = JSONDecoder()

        // 1. Scan message + session_message tables when present
        for tableName in ["message", "session_message"] {
            let msgSQL = """
            SELECT session_id, time_created, data
            FROM \(tableName)
            WHERE data LIKE '%"tokens"%'
            ORDER BY time_created DESC
            LIMIT 50000;
            """
            var msgStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, msgSQL, -1, &msgStmt, nil) == SQLITE_OK, let msgStmt {
                defer { sqlite3_finalize(msgStmt) }
                while sqlite3_step(msgStmt) == SQLITE_ROW {
                    scannedRows += 1
                    let sessionId = sqlite3_column_text(msgStmt, 0).map { String(cString: $0) } ?? "unknown"
                    let timeCreatedMs = sqlite3_column_int64(msgStmt, 1)
                    guard let dataPtr = sqlite3_column_text(msgStmt, 2) else { continue }
                    let jsonStr = String(cString: dataPtr)
                    guard let jsonData = jsonStr.data(using: .utf8),
                          let parsed = try? decoder.decode(OpenCodeMessageData.self, from: jsonData) else {
                        skippedMalformed += 1
                        continue
                    }
                    guard let tok = parsed.tokens else { continue }
                    let counts = TokenCounts(
                        input: (tok.input ?? 0) + (tok.cache?.write ?? 0),
                        cacheRead: tok.cache?.read ?? 0,
                        output: tok.output ?? 0,
                        thinking: tok.reasoning ?? 0,
                        turns: 1
                    )
                    guard counts.total > 0 else { continue }

                    let effectiveMs = parsed.time?.created ?? timeCreatedMs
                    let ts = Date(timeIntervalSince1970: Double(effectiveMs) / 1000.0)
                    let model = (parsed.modelID?.isEmpty == false ? parsed.modelID! : "opencode-unknown")

                    allTimeCounts.add(counts)
                    modelAllTime[model, default: TokenCounts()].add(counts)
                    sessionBuckets[sessionId, default: TokenCounts()].add(counts)
                    sessionModels[sessionId, default: [:]][model, default: 0] += counts.total
                    if let prev = sessionLastMod[sessionId] {
                        if ts > prev { sessionLastMod[sessionId] = ts }
                    } else {
                        sessionLastMod[sessionId] = ts
                    }

                    if ts >= startToday {
                        todayCounts.add(counts)
                        modelToday[model, default: TokenCounts()].add(counts)
                    }
                    if ts >= sevenDaysAgo {
                        sevenDaysCounts.add(counts)
                        model7Days[model, default: TokenCounts()].add(counts)
                        dailyBuckets[cal.startOfDay(for: ts), default: TokenCounts()].add(counts)
                    }
                }
            }
        }

        // 2. Scan session and session_v2 tables for titles (works on standard schemas without tokens_* columns)
        for sessTable in ["session", "session_v2"] {
            let titleSQL = """
            SELECT id, title
            FROM \(sessTable)
            ORDER BY time_updated DESC
            LIMIT 500;
            """
            var titleStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, titleSQL, -1, &titleStmt, nil) == SQLITE_OK, let titleStmt {
                defer { sqlite3_finalize(titleStmt) }
                while sqlite3_step(titleStmt) == SQLITE_ROW {
                    guard let idPtr = sqlite3_column_text(titleStmt, 0) else { continue }
                    let sid = String(cString: idPtr)
                    let title = sqlite3_column_text(titleStmt, 1).map { String(cString: $0) } ?? sid
                    if !title.isEmpty {
                        sessionTitles[sid] = title
                    }
                }
            }

            let dirSQL = """
            SELECT id, directory
            FROM \(sessTable)
            ORDER BY time_updated DESC
            LIMIT 500;
            """
            var dirStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, dirSQL, -1, &dirStmt, nil) == SQLITE_OK, let dirStmt {
                defer { sqlite3_finalize(dirStmt) }
                while sqlite3_step(dirStmt) == SQLITE_ROW {
                    guard let idPtr = sqlite3_column_text(dirStmt, 0),
                          let dirPtr = sqlite3_column_text(dirStmt, 1) else { continue }
                    let sid = String(cString: idPtr)
                    let dir = String(cString: dirPtr).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !dir.isEmpty {
                        sessionWorkingDirs[sid] = dir
                    }
                }
            }

            let sessSQL = """
            SELECT id, title, model, tokens_input, tokens_output, tokens_reasoning, tokens_cache_read, time_updated
            FROM \(sessTable)
            ORDER BY time_updated DESC
            LIMIT 500;
            """
            var sessStmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sessSQL, -1, &sessStmt, nil) == SQLITE_OK, let sessStmt {
                defer { sqlite3_finalize(sessStmt) }
                while sqlite3_step(sessStmt) == SQLITE_ROW {
                    guard let idPtr = sqlite3_column_text(sessStmt, 0) else { continue }
                    let sid = String(cString: idPtr)
                    let title = sqlite3_column_text(sessStmt, 1).map { String(cString: $0) } ?? sid
                    if !title.isEmpty {
                        sessionTitles[sid] = title
                    }

                    let rawModel = sqlite3_column_text(sessStmt, 2).map { String(cString: $0) }
                    let model = Self.parseModelName(rawModel, decoder: decoder) ?? "opencode"

                    if sessionBuckets[sid] == nil {
                        let sIn = sqlite3_column_int64(sessStmt, 3)
                        let sOut = sqlite3_column_int64(sessStmt, 4)
                        let sReas = sqlite3_column_int64(sessStmt, 5)
                        let sCache = sqlite3_column_int64(sessStmt, 6)
                        let updatedMs = sqlite3_column_int64(sessStmt, 7)
                        let c = TokenCounts(input: sIn, cacheRead: sCache, output: sOut, thinking: sReas, turns: 1)
                        if c.total > 0 {
                            scannedRows += 1
                            let ts = Date(timeIntervalSince1970: Double(updatedMs) / 1000.0)
                            sessionBuckets[sid] = c
                            sessionModels[sid, default: [:]][model, default: 0] += c.total
                            sessionLastMod[sid] = ts
                            allTimeCounts.add(c)
                            modelAllTime[model, default: TokenCounts()].add(c)
                            if ts >= startToday {
                                todayCounts.add(c)
                                modelToday[model, default: TokenCounts()].add(c)
                            }
                            if ts >= sevenDaysAgo {
                                sevenDaysCounts.add(c)
                                model7Days[model, default: TokenCounts()].add(c)
                                dailyBuckets[cal.startOfDay(for: ts), default: TokenCounts()].add(c)
                            }
                        }
                    }
                }
            }
        }

        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "EEE"
        let daily7Days: [DailyTokenPoint] = (0..<7).reversed().map { offset in
            let day = cal.date(byAdding: .day, value: -offset, to: startToday) ?? startToday
            return DailyTokenPoint(
                dayStart: day,
                label: dayFmt.string(from: day),
                counts: dailyBuckets[day] ?? TokenCounts()
            )
        }

        let recentSessions: [SessionTokenUsage] = sessionBuckets.map { sid, counts in
            let topModel = sessionModels[sid]?.max(by: { $0.value < $1.value })?.key
            return SessionTokenUsage(
                conversationId: sid,
                title: sessionTitles[sid] ?? String(sid.prefix(12)),
                lastModified: sessionLastMod[sid] ?? now,
                counts: counts,
                primaryModel: topModel,
                providerId: .opencode,
                workingDirectory: sessionWorkingDirs[sid]
            )
        }
        .sorted { $0.lastModified > $1.lastModified }
        .prefix(15)
        .map { $0 }

        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000.0
        return .success(TokenSummary(
            today: todayCounts,
            last7Days: sevenDaysCounts,
            allTime: allTimeCounts,
            byModelToday: Self.sortedModels(modelToday),
            byModel7Days: Self.sortedModels(model7Days),
            byModelAllTime: Self.sortedModels(modelAllTime),
            daily7Days: daily7Days,
            recentSessions: recentSessions,
            scannedFiles: sessionBuckets.count,
            skippedMalformedLines: skippedMalformed,
            scanDurationMs: elapsedMs,
            scannedAt: now
        ))
    }

    private static func parseModelName(_ raw: String?, decoder: JSONDecoder) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if raw.hasPrefix("{"), let data = raw.data(using: .utf8),
           let parsed = try? decoder.decode(OpenCodeModelJSON.self, from: data),
           let id = parsed.id, !id.isEmpty {
            return id
        }
        return raw
    }

    private static func sortedModels(_ dict: [String: TokenCounts]) -> [ModelTokenUsage] {
        dict.map { ModelTokenUsage(model: $0.key, counts: $0.value) }
            .sorted { $0.counts.total > $1.counts.total }
    }

    private static func emptyDaily7Days(now: Date) -> [DailyTokenPoint] {
        let cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "EEE"
        return (0..<7).reversed().map { offset in
            let day = cal.date(byAdding: .day, value: -offset, to: startToday) ?? startToday
            return DailyTokenPoint(dayStart: day, label: dayFmt.string(from: day), counts: TokenCounts())
        }
    }
}
