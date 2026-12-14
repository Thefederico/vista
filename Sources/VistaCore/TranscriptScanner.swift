import Foundation
import SQLite3

public struct TokenCounts: Codable, Equatable, Sendable {
    public var input: Int64
    public var cacheRead: Int64
    public var output: Int64
    public var thinking: Int64
    public var turns: Int

    public var total: Int64 {
        input + cacheRead + output + thinking
    }

    public var nonCachedTotal: Int64 {
        input + output + thinking
    }

    public init(input: Int64 = 0, cacheRead: Int64 = 0, output: Int64 = 0, thinking: Int64 = 0, turns: Int = 0) {
        self.input = max(0, input)
        self.cacheRead = max(0, cacheRead)
        self.output = max(0, output)
        self.thinking = max(0, thinking)
        self.turns = max(0, turns)
    }

    public mutating func add(_ other: TokenCounts) {
        input += other.input
        cacheRead += other.cacheRead
        output += other.output
        thinking += other.thinking
        turns += other.turns
    }
}

public struct ModelTokenUsage: Codable, Equatable, Sendable, Identifiable {
    public var id: String { model }
    public let model: String
    public var counts: TokenCounts

    public init(model: String, counts: TokenCounts) {
        self.model = model
        self.counts = counts
    }
}

public struct SessionTokenUsage: Codable, Equatable, Sendable, Identifiable {
    public var id: String { conversationId }
    public let conversationId: String
    public let title: String
    public let lastModified: Date
    public let counts: TokenCounts
    public let primaryModel: String?
    public let providerId: ProviderID?
    public let workingDirectory: String?

    public init(
        conversationId: String,
        title: String,
        lastModified: Date,
        counts: TokenCounts,
        primaryModel: String?,
        providerId: ProviderID? = nil,
        workingDirectory: String? = nil
    ) {
        self.conversationId = conversationId
        self.title = title
        self.lastModified = lastModified
        self.counts = counts
        self.primaryModel = primaryModel
        self.providerId = providerId
        self.workingDirectory = workingDirectory
    }
}

public struct DailyTokenPoint: Codable, Equatable, Sendable, Identifiable {
    public var id: Date { dayStart }
    public let dayStart: Date
    public let label: String
    public let counts: TokenCounts

    public init(dayStart: Date, label: String, counts: TokenCounts) {
        self.dayStart = dayStart
        self.label = label
        self.counts = counts
    }
}

public struct TokenSummary: Codable, Equatable, Sendable {
    public let today: TokenCounts
    public let last7Days: TokenCounts
    public let allTime: TokenCounts
    public let byModelToday: [ModelTokenUsage]
    public let byModel7Days: [ModelTokenUsage]
    public let byModelAllTime: [ModelTokenUsage]
    public let daily7Days: [DailyTokenPoint]
    public let recentSessions: [SessionTokenUsage]
    public let scannedFiles: Int
    public let skippedMalformedLines: Int
    public let scanDurationMs: Double
    public let scannedAt: Date

    public init(
        today: TokenCounts,
        last7Days: TokenCounts,
        allTime: TokenCounts,
        byModelToday: [ModelTokenUsage],
        byModel7Days: [ModelTokenUsage],
        byModelAllTime: [ModelTokenUsage],
        daily7Days: [DailyTokenPoint],
        recentSessions: [SessionTokenUsage],
        scannedFiles: Int,
        skippedMalformedLines: Int,
        scanDurationMs: Double,
        scannedAt: Date
    ) {
        self.today = today
        self.last7Days = last7Days
        self.allTime = allTime
        self.byModelToday = byModelToday
        self.byModel7Days = byModel7Days
        self.byModelAllTime = byModelAllTime
        self.daily7Days = daily7Days
        self.recentSessions = recentSessions
        self.scannedFiles = scannedFiles
        self.skippedMalformedLines = skippedMalformedLines
        self.scanDurationMs = scanDurationMs
        self.scannedAt = scannedAt
    }

    public static let empty = TokenSummary(
        today: TokenCounts(),
        last7Days: TokenCounts(),
        allTime: TokenCounts(),
        byModelToday: [],
        byModel7Days: [],
        byModelAllTime: [],
        daily7Days: [],
        recentSessions: [],
        scannedFiles: 0,
        skippedMalformedLines: 0,
        scanDurationMs: 0,
        scannedAt: Date()
    )
}

private struct TranscriptEntry: Decodable {
    let type: String?
    let created_at: String?
    let model: String?
    let input_tokens: Int64?
    let cache_read_tokens: Int64?
    let output_tokens: Int64?
    let thinking_tokens: Int64?
}

public final class TranscriptScanner: @unchecked Sendable {
    private struct CachedFile {
        let modificationDate: Date
        let fileSize: Int64
        let events: [ParsedEvent]
        let malformedCount: Int
    }

    private struct ParsedEvent {
        let timestamp: Date?
        let model: String
        let counts: TokenCounts
    }

    private let lock = NSLock()
    private var cache: [String: CachedFile] = [:]

    public init() {}

    public static func defaultAntigravityCLIDir(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        homeDirectory.appendingPathComponent(".gemini/antigravity-cli", isDirectory: true)
    }

    public func scan(
        antigravityCLIDir: URL = TranscriptScanner.defaultAntigravityCLIDir(),
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> TokenSummary {
        let startTime = CFAbsoluteTimeGetCurrent()
        let brainDir = antigravityCLIDir.appendingPathComponent("brain", isDirectory: true)
        let dbURL = antigravityCLIDir.appendingPathComponent("conversation_summaries.db", isDirectory: false)

        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(
            at: brainDir,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return TokenSummary.empty
        }

        let titles = loadSessionTitles(dbURL: dbURL)

        let startOfToday = calendar.startOfDay(for: now)
        let startOf7Days = calendar.date(byAdding: .day, value: -6, to: startOfToday) ?? startOfToday

        var todayCounts = TokenCounts()
        var sevenDayCounts = TokenCounts()
        var allTimeCounts = TokenCounts()

        var modelToday: [String: TokenCounts] = [:]
        var model7Days: [String: TokenCounts] = [:]
        var modelAllTime: [String: TokenCounts] = [:]

        var dailyBuckets: [Date: TokenCounts] = [:]
        for offset in 0..<7 {
            if let day = calendar.date(byAdding: .day, value: -offset, to: startOfToday) {
                dailyBuckets[day] = TokenCounts()
            }
        }

        var sessions: [SessionTokenUsage] = []
        var scannedFiles = 0
        var totalMalformed = 0

        var activePaths = Set<String>()
        for dirURL in entries {
            let convId = dirURL.lastPathComponent
            let transcriptURL = dirURL
                .appendingPathComponent(".system_generated", isDirectory: true)
                .appendingPathComponent("logs", isDirectory: true)
                .appendingPathComponent("transcript.jsonl", isDirectory: false)

            guard let attrs = try? fm.attributesOfItem(atPath: transcriptURL.path),
                  let modDate = attrs[.modificationDate] as? Date,
                  let fileSize = (attrs[.size] as? NSNumber)?.int64Value else {
                continue
            }

            activePaths.insert(transcriptURL.path)
            scannedFiles += 1
            let parsed = parseTranscriptCached(url: transcriptURL, modDate: modDate, fileSize: fileSize)
            totalMalformed += parsed.malformedCount

            var sessionCounts = TokenCounts()
            var sessionModelCounts: [String: Int64] = [:]

            for event in parsed.events {
                allTimeCounts.add(event.counts)
                modelAllTime[event.model, default: TokenCounts()].add(event.counts)

                sessionCounts.add(event.counts)
                sessionModelCounts[event.model, default: 0] += event.counts.total

                if let ts = event.timestamp {
                    if ts >= startOfToday {
                        todayCounts.add(event.counts)
                        modelToday[event.model, default: TokenCounts()].add(event.counts)
                    }
                    if ts >= startOf7Days {
                        sevenDayCounts.add(event.counts)
                        model7Days[event.model, default: TokenCounts()].add(event.counts)

                        let dayStart = calendar.startOfDay(for: ts)
                        if dailyBuckets[dayStart] != nil {
                            dailyBuckets[dayStart]?.add(event.counts)
                        }
                    }
                }
            }

            if sessionCounts.total > 0 {
                let title = titles[convId] ?? "Session \(convId.prefix(8))"
                let topModel = sessionModelCounts.max(by: { $0.value < $1.value })?.key
                sessions.append(
                    SessionTokenUsage(
                        conversationId: convId,
                        title: title,
                        lastModified: modDate,
                        counts: sessionCounts,
                        primaryModel: topModel,
                        providerId: .antigravity
                    )
                )
            }
        }

        let sortedSessions = sessions
            .sorted { $0.lastModified > $1.lastModified }
            .prefix(8)

        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "EEE"
        let dailyPoints = dailyBuckets.keys.sorted().map { day in
            DailyTokenPoint(
                dayStart: day,
                label: dayFormatter.string(from: day),
                counts: dailyBuckets[day] ?? TokenCounts()
            )
        }

        lock.lock()
        cache = cache.filter { activePaths.contains($0.key) }
        lock.unlock()

        let durationMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0

        return TokenSummary(
            today: todayCounts,
            last7Days: sevenDayCounts,
            allTime: allTimeCounts,
            byModelToday: sortModels(modelToday),
            byModel7Days: sortModels(model7Days),
            byModelAllTime: sortModels(modelAllTime),
            daily7Days: dailyPoints,
            recentSessions: Array(sortedSessions),
            scannedFiles: scannedFiles,
            skippedMalformedLines: totalMalformed,
            scanDurationMs: durationMs,
            scannedAt: now
        )
    }

    private func sortModels(_ map: [String: TokenCounts]) -> [ModelTokenUsage] {
        map.map { ModelTokenUsage(model: $0.key, counts: $0.value) }
            .sorted { $0.counts.total > $1.counts.total }
    }

    private func parseTranscriptCached(url: URL, modDate: Date, fileSize: Int64) -> CachedFile {
        lock.lock()
        if let existing = cache[url.path],
           existing.modificationDate == modDate,
           existing.fileSize == fileSize {
            lock.unlock()
            return existing
        }
        lock.unlock()

        let parsed = Self.parseTranscriptFile(url: url, modDate: modDate, fileSize: fileSize)
        lock.lock()
        cache[url.path] = parsed
        lock.unlock()
        return parsed
    }

    private static let plannerMarker = Array("\"PLANNER_RESPONSE\"".utf8)

    private static func parseISODate(_ str: String) -> Date? {
        // Fast path for UTC "YYYY-MM-DDTHH:MM:SSZ" or "YYYY-MM-DDTHH:MM:SS.sssZ"
        let bytes = Array(str.utf8)
        if bytes.count >= 20,
           bytes.last == 90, // 'Z'
           bytes[4] == 45, bytes[7] == 45, bytes[10] == 84,
           bytes[13] == 58, bytes[16] == 58 {
            func digit(_ i: Int) -> Int? {
                let b = bytes[i]
                return (b >= 48 && b <= 57) ? Int(b - 48) : nil
            }
            func two(_ i: Int) -> Int? {
                guard let a = digit(i), let b = digit(i + 1) else { return nil }
                return a * 10 + b
            }
            if let y1 = two(0), let y2 = two(2),
               let month = two(5), let day = two(8),
               let hour = two(11), let minute = two(14), let second = two(17),
               (1...12).contains(month), (1...31).contains(day),
               (0...23).contains(hour), (0...59).contains(minute), (0...60).contains(second) {
                var tmStruct = tm()
                tmStruct.tm_year = Int32(y1 * 100 + y2 - 1900)
                tmStruct.tm_mon = Int32(month - 1)
                tmStruct.tm_mday = Int32(day)
                tmStruct.tm_hour = Int32(hour)
                tmStruct.tm_min = Int32(minute)
                tmStruct.tm_sec = Int32(second)
                let epoch = timegm(&tmStruct)
                if epoch != -1 {
                    return Date(timeIntervalSince1970: TimeInterval(epoch))
                }
            }
        }
        let f1 = ISO8601DateFormatter()
        f1.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f1.date(from: str) { return d }
        let f2 = ISO8601DateFormatter()
        f2.formatOptions = [.withInternetDateTime]
        return f2.date(from: str)
    }

    private static func parseTranscriptFile(url: URL, modDate: Date, fileSize: Int64) -> CachedFile {
        guard let data = try? Data(contentsOf: url, options: [.mappedIfSafe]) else {
            return CachedFile(modificationDate: modDate, fileSize: fileSize, events: [], malformedCount: 0)
        }

        let decoder = JSONDecoder()

        var events: [ParsedEvent] = []
        var malformed = 0
        let newline = UInt8(ascii: "\n")

        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.bindMemory(to: UInt8.self).baseAddress else { return }
            var start = 0
            let count = rawBuffer.count

            while start < count {
                var end = start
                while end < count && base[end] != newline {
                    end += 1
                }
                let sliceLen = end - start
                if sliceLen > 0 {
                    let slice = UnsafeBufferPointer(start: base.advanced(by: start), count: sliceLen)
                    if containsBytes(slice, needle: plannerMarker) {
                        let lineData = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: base.advanced(by: start)), count: sliceLen, deallocator: .none)
                        if let entry = try? decoder.decode(TranscriptEntry.self, from: lineData) {
                            if entry.type == "PLANNER_RESPONSE" {
                                let inTok = entry.input_tokens ?? 0
                                let cacheTok = entry.cache_read_tokens ?? 0
                                let outTok = entry.output_tokens ?? 0
                                let thinkTok = entry.thinking_tokens ?? 0
                                if inTok > 0 || cacheTok > 0 || outTok > 0 || thinkTok > 0 {
                                    let ts = entry.created_at.flatMap { parseISODate($0) }
                                    let modelName = (entry.model?.isEmpty == false ? entry.model! : "unknown")
                                    events.append(
                                        ParsedEvent(
                                            timestamp: ts,
                                            model: modelName,
                                            counts: TokenCounts(
                                                input: inTok,
                                                cacheRead: cacheTok,
                                                output: outTok,
                                                thinking: thinkTok,
                                                turns: 1
                                            )
                                        )
                                    )
                                }
                            }
                        } else {
                            malformed += 1
                        }
                    }
                }
                start = end + 1
            }
        }

        return CachedFile(modificationDate: modDate, fileSize: fileSize, events: events, malformedCount: malformed)
    }

    private static func containsBytes(_ haystack: UnsafeBufferPointer<UInt8>, needle: [UInt8]) -> Bool {
        let nLen = needle.count
        guard haystack.count >= nLen else { return false }
        let limit = haystack.count - nLen
        let first = needle[0]
        var i = 0
        while i <= limit {
            if haystack[i] == first {
                var j = 1
                while j < nLen && haystack[i + j] == needle[j] {
                    j += 1
                }
                if j == nLen { return true }
            }
            i += 1
        }
        return false
    }

    private func loadSessionTitles(dbURL: URL) -> [String: String] {
        guard FileManager.default.fileExists(atPath: dbURL.path) else { return [:] }
        var db: OpaquePointer?
        // Open strictly read-only with immutable=1 fallback so we never lock or touch Antigravity's WAL DB.
        let encodedPath = dbURL.path
            .replacingOccurrences(of: "%", with: "%25")
            .replacingOccurrences(of: "?", with: "%3F")
            .replacingOccurrences(of: "#", with: "%23")
        let uri = "file:\(encodedPath)?mode=ro&immutable=1"
        if sqlite3_open_v2(uri, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) != SQLITE_OK {
            if db != nil { sqlite3_close(db) }
            return [:]
        }
        defer { sqlite3_close(db) }

        var stmt: OpaquePointer?
        let sql = "SELECT conversation_id, title FROM conversation_summaries WHERE title != ''"
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
            return [:]
        }
        defer { sqlite3_finalize(stmt) }

        var result: [String: String] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cId = sqlite3_column_text(stmt, 0),
               let cTitle = sqlite3_column_text(stmt, 1) {
                let id = String(cString: cId)
                let title = String(cString: cTitle)
                if !title.isEmpty {
                    result[id] = title
                }
            }
        }
        return result
    }
}
