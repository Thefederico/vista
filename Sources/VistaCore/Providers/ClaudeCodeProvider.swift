import Foundation

private struct ClaudeTranscriptLine: Decodable {
    struct MessagePayload: Decodable {
        struct Usage: Decodable {
            let input_tokens: Int64?
            let cache_read_input_tokens: Int64?
            let cache_creation_input_tokens: Int64?
            let output_tokens: Int64?
        }
        let model: String?
        let usage: Usage?
    }

    let type: String?
    let timestamp: String?
    let sessionId: String?
    let cwd: String?
    let message: MessagePayload?
}

private struct ClaudeHistoryLine: Decodable {
    let display: String?
    let timestamp: Int64?
    let project: String?
    let sessionId: String?
}

public final class ClaudeCodeProvider: UsageProvider, @unchecked Sendable {
    public let providerId: ProviderID = .claudeCode
    public let capabilities = ProviderCapabilities(
        displayName: "Claude Code",
        shortLabel: "CC",
        supportsQuota: false,
        isAlpha: true,
        statusNote: "Alpha · Local transcripts only (no quota plan)"
    )

    public let rootDirectory: URL

    public static var defaultRootDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude", isDirectory: true)
    }

    public init(rootDirectory: URL = ClaudeCodeProvider.defaultRootDirectory) {
        self.rootDirectory = rootDirectory
    }

    public func fetchQuota() async -> Result<QuotaSnapshot, Error>? {
        nil
    }

    public func scanTokens(now: Date = Date()) -> Result<TokenSummary, Error> {
        let start = DispatchTime.now()
        let fm = FileManager.default
        let projectsDir = rootDirectory.appendingPathComponent("projects", isDirectory: true)

        guard fm.fileExists(atPath: projectsDir.path) else {
            return .success(Self.emptySummary(now: now))
        }

        let historyMetadata = loadHistoryMetadata()
        let sessionTitles = historyMetadata.titles
        var sessionWorkingDirs = historyMetadata.workingDirs
        let cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        let sevenDaysAgo = cal.date(byAdding: .day, value: -6, to: startToday) ?? startToday

        let isoWithFrac = ISO8601DateFormatter()
        isoWithFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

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
        var sessionFallbackTitles: [String: String] = [:]

        var scannedFiles = 0
        var skippedMalformed = 0

        if let enumerator = fm.enumerator(
            at: projectsDir,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) {
            var candidateFiles: [(url: URL, modDate: Date)] = []
            for case let fileURL as URL in enumerator {
                guard fileURL.pathExtension == "jsonl" else { continue }
                let attrs = try? fileURL.resourceValues(forKeys: [.contentModificationDateKey])
                candidateFiles.append((fileURL, attrs?.contentModificationDate ?? now))
            }
            candidateFiles.sort { $0.modDate > $1.modDate }

            let decoder = JSONDecoder()
            for (fileURL, fileMod) in candidateFiles.prefix(5000) {
                guard let content = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
                var fileCounts = TokenCounts()
                var fileModelTotals: [String: Int64] = [:]
                var fileLatestTs = fileMod
                var resolvedSessionId = fileURL.deletingPathExtension().lastPathComponent

                for rawLine in content.split(separator: "\n", omittingEmptySubsequences: true) {
                    guard let lineData = rawLine.data(using: .utf8) else {
                        skippedMalformed += 1
                        continue
                    }
                    let entry: ClaudeTranscriptLine
                    if let decoded = try? decoder.decode(ClaudeTranscriptLine.self, from: lineData) {
                        entry = decoded
                    } else if (try? JSONSerialization.jsonObject(with: lineData)) != nil {
                        continue
                    } else {
                        skippedMalformed += 1
                        continue
                    }
                    if let sid = entry.sessionId, !sid.isEmpty {
                        resolvedSessionId = sid
                    }
                    if let cwd = entry.cwd?.trimmingCharacters(in: .whitespacesAndNewlines), !cwd.isEmpty {
                        sessionWorkingDirs[resolvedSessionId] = cwd
                    }
                    guard let usage = entry.message?.usage else { continue }
                    let counts = TokenCounts(
                        input: (usage.input_tokens ?? 0) + (usage.cache_creation_input_tokens ?? 0),
                        cacheRead: usage.cache_read_input_tokens ?? 0,
                        output: usage.output_tokens ?? 0,
                        thinking: 0,
                        turns: 1
                    )
                    guard counts.total > 0 else { continue }

                    let ts: Date
                    if let rawTs = entry.timestamp,
                       let parsed = isoWithFrac.date(from: rawTs) ?? isoPlain.date(from: rawTs) {
                        ts = parsed
                    } else {
                        ts = fileMod
                    }
                    if ts > fileLatestTs { fileLatestTs = ts }

                    let model = (entry.message?.model?.isEmpty == false ? entry.message!.model! : "claude-code")
                    allTimeCounts.add(counts)
                    modelAllTime[model, default: TokenCounts()].add(counts)
                    fileCounts.add(counts)
                    fileModelTotals[model, default: 0] += counts.total

                    if ts >= startToday {
                        todayCounts.add(counts)
                        modelToday[model, default: TokenCounts()].add(counts)
                    }
                    if ts >= sevenDaysAgo {
                        sevenDaysCounts.add(counts)
                        model7Days[model, default: TokenCounts()].add(counts)
                        let dayStart = cal.startOfDay(for: ts)
                        dailyBuckets[dayStart, default: TokenCounts()].add(counts)
                    }
                }

                if fileCounts.total > 0 {
                    scannedFiles += 1
                    sessionBuckets[resolvedSessionId, default: TokenCounts()].add(fileCounts)
                    for (model, total) in fileModelTotals {
                        sessionModels[resolvedSessionId, default: [:]][model, default: 0] += total
                    }
                    if let prev = sessionLastMod[resolvedSessionId] {
                        if fileLatestTs > prev { sessionLastMod[resolvedSessionId] = fileLatestTs }
                    } else {
                        sessionLastMod[resolvedSessionId] = fileLatestTs
                    }
                    if sessionFallbackTitles[resolvedSessionId] == nil {
                        let parentName = fileURL.deletingLastPathComponent().lastPathComponent
                        if parentName != "subagents" && !parentName.isEmpty {
                            sessionFallbackTitles[resolvedSessionId] = parentName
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

        let recentSessions = sessionBuckets.map { sid, counts in
            let topModel = sessionModels[sid]?.max(by: { $0.value < $1.value })?.key
            let title = sessionTitles[sid]
                ?? sessionFallbackTitles[sid]
                ?? String(sid.prefix(12))
            return SessionTokenUsage(
                conversationId: sid,
                title: title,
                lastModified: sessionLastMod[sid] ?? now,
                counts: counts,
                primaryModel: topModel,
                providerId: .claudeCode,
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
            scannedFiles: scannedFiles,
            skippedMalformedLines: skippedMalformed,
            scanDurationMs: elapsedMs,
            scannedAt: now
        ))
    }

    private func loadHistoryMetadata() -> (titles: [String: String], workingDirs: [String: String]) {
        let historyURL = rootDirectory.appendingPathComponent("history.jsonl")
        guard let content = try? String(contentsOf: historyURL, encoding: .utf8) else { return ([:], [:]) }
        let decoder = JSONDecoder()
        var titles: [String: String] = [:]
        var workingDirs: [String: String] = [:]
        for line in content.split(separator: "\n", omittingEmptySubsequences: true).suffix(500) {
            guard let data = line.data(using: .utf8),
                  let item = try? decoder.decode(ClaudeHistoryLine.self, from: data),
                  let sid = item.sessionId, !sid.isEmpty else { continue }
            if let display = item.display?.trimmingCharacters(in: .whitespacesAndNewlines),
               !display.isEmpty {
                titles[sid] = String(display.prefix(64))
            }
            if let project = item.project?.trimmingCharacters(in: .whitespacesAndNewlines),
               !project.isEmpty {
                workingDirs[sid] = project
            }
        }
        return (titles, workingDirs)
    }

    private static func sortedModels(_ dict: [String: TokenCounts]) -> [ModelTokenUsage] {
        dict.map { ModelTokenUsage(model: $0.key, counts: $0.value) }
            .sorted { $0.counts.total > $1.counts.total }
    }

    private static func emptySummary(now: Date) -> TokenSummary {
        let cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        let dayFmt = DateFormatter()
        dayFmt.dateFormat = "EEE"
        let daily = (0..<7).reversed().map { offset in
            let day = cal.date(byAdding: .day, value: -offset, to: startToday) ?? startToday
            return DailyTokenPoint(dayStart: day, label: dayFmt.string(from: day), counts: TokenCounts())
        }
        return TokenSummary(
            today: TokenCounts(),
            last7Days: TokenCounts(),
            allTime: TokenCounts(),
            byModelToday: [],
            byModel7Days: [],
            byModelAllTime: [],
            daily7Days: daily,
            recentSessions: [],
            scannedFiles: 0,
            skippedMalformedLines: 0,
            scanDurationMs: 0,
            scannedAt: now
        )
    }
}
