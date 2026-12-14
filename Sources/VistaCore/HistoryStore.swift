import Foundation
import SQLite3

public struct QuotaHistoryPoint: Codable, Equatable, Sendable, Identifiable {
    public var id: String { "\(providerId)-\(bucketId)-\(Int(fetchedAt.timeIntervalSince1970))" }
    public let providerId: String
    public let fetchedAt: Date
    public let groupName: String
    public let bucketId: String
    public let bucketName: String
    public let window: String
    public let remainingFraction: Double
    public let resetTime: Date?

    public init(
        providerId: String,
        fetchedAt: Date,
        groupName: String,
        bucketId: String,
        bucketName: String,
        window: String,
        remainingFraction: Double,
        resetTime: Date?
    ) {
        self.providerId = providerId
        self.fetchedAt = fetchedAt
        self.groupName = groupName
        self.bucketId = bucketId
        self.bucketName = bucketName
        self.window = window
        self.remainingFraction = min(max(remainingFraction, 0.0), 1.0)
        self.resetTime = resetTime
    }
}

public enum HistoryStoreError: Error, LocalizedError, Sendable {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let msg): return "HistoryStore open failed: \(msg)"
        case .prepareFailed(let msg): return "HistoryStore prepare failed: \(msg)"
        case .stepFailed(let msg): return "HistoryStore step failed: \(msg)"
        }
    }
}

let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

public final class HistoryStore: @unchecked Sendable {
    public let databaseURL: URL
    let lock = NSLock()
    var db: OpaquePointer?

    public static var defaultDatabaseURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support", isDirectory: true)
        return appSupport
            .appendingPathComponent("Vista", isDirectory: true)
            .appendingPathComponent("vista-history.db")
    }

    public init(databaseURL: URL = HistoryStore.defaultDatabaseURL) throws {
        self.databaseURL = databaseURL
        try openAndMigrate()
    }

    deinit {
        lock.lock()
        if let db {
            sqlite3_close(db)
            self.db = nil
        }
        lock.unlock()
    }

    private func openAndMigrate() throws {
        lock.lock()
        defer { lock.unlock() }

        let parentDir = databaseURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)

        var handle: OpaquePointer?
        let rc = sqlite3_open_v2(databaseURL.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        guard rc == SQLITE_OK, let handle else {
            let err = handle.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "sqlite3_open_v2 returned \(rc)"
            if let handle { sqlite3_close(handle) }
            throw HistoryStoreError.openFailed(err)
        }
        self.db = handle
        sqlite3_busy_timeout(handle, 2000)

        let schemaSQL = """
        PRAGMA journal_mode = WAL;
        CREATE TABLE IF NOT EXISTS quota_snapshots (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            provider_id TEXT NOT NULL,
            fetched_at REAL NOT NULL,
            group_name TEXT NOT NULL,
            bucket_id TEXT NOT NULL,
            bucket_name TEXT NOT NULL,
            window_name TEXT NOT NULL,
            remaining_fraction REAL NOT NULL,
            reset_time REAL
        );
        CREATE INDEX IF NOT EXISTS idx_quota_provider_time
            ON quota_snapshots (provider_id, fetched_at DESC);

        CREATE TABLE IF NOT EXISTS daily_usage (
            provider_id TEXT NOT NULL,
            day_key TEXT NOT NULL,
            day_start REAL NOT NULL,
            input_tokens INTEGER NOT NULL,
            cache_read_tokens INTEGER NOT NULL,
            output_tokens INTEGER NOT NULL,
            thinking_tokens INTEGER NOT NULL,
            turns INTEGER NOT NULL,
            updated_at REAL NOT NULL,
            PRIMARY KEY (provider_id, day_key)
        );

        CREATE TABLE IF NOT EXISTS session_usage (
            provider_id TEXT NOT NULL,
            session_id TEXT NOT NULL,
            title TEXT NOT NULL,
            last_modified REAL NOT NULL,
            primary_model TEXT,
            working_directory TEXT,
            input_tokens INTEGER NOT NULL,
            cache_read_tokens INTEGER NOT NULL,
            output_tokens INTEGER NOT NULL,
            thinking_tokens INTEGER NOT NULL,
            turns INTEGER NOT NULL,
            updated_at REAL NOT NULL,
            PRIMARY KEY (provider_id, session_id)
        );
        CREATE INDEX IF NOT EXISTS idx_session_provider_mod
            ON session_usage (provider_id, last_modified DESC);

        CREATE TABLE IF NOT EXISTS model_window_usage (
            provider_id TEXT NOT NULL,
            window_key TEXT NOT NULL,
            period_key TEXT NOT NULL,
            model TEXT NOT NULL,
            input_tokens INTEGER NOT NULL,
            cache_read_tokens INTEGER NOT NULL,
            output_tokens INTEGER NOT NULL,
            thinking_tokens INTEGER NOT NULL,
            turns INTEGER NOT NULL,
            updated_at REAL NOT NULL,
            PRIMARY KEY (provider_id, window_key, period_key, model)
        );

        CREATE TABLE IF NOT EXISTS provider_totals (
            provider_id TEXT PRIMARY KEY,
            all_input INTEGER NOT NULL,
            all_cache_read INTEGER NOT NULL,
            all_output INTEGER NOT NULL,
            all_thinking INTEGER NOT NULL,
            all_turns INTEGER NOT NULL,
            updated_at REAL NOT NULL
        );

        CREATE TABLE IF NOT EXISTS synced_peers (
            device_id TEXT PRIMARY KEY,
            device_name TEXT NOT NULL,
            endpoint TEXT NOT NULL,
            last_sync_at REAL,
            last_error TEXT
        );

        CREATE TABLE IF NOT EXISTS remote_daily_usage (
            device_id TEXT NOT NULL,
            provider_id TEXT NOT NULL,
            day_key TEXT NOT NULL,
            day_start REAL NOT NULL,
            input_tokens INTEGER NOT NULL,
            cache_read_tokens INTEGER NOT NULL,
            output_tokens INTEGER NOT NULL,
            thinking_tokens INTEGER NOT NULL,
            turns INTEGER NOT NULL,
            updated_at REAL NOT NULL,
            PRIMARY KEY (device_id, provider_id, day_key)
        );

        CREATE TABLE IF NOT EXISTS remote_session_usage (
            device_id TEXT NOT NULL,
            provider_id TEXT NOT NULL,
            session_id TEXT NOT NULL,
            title TEXT NOT NULL,
            last_modified REAL NOT NULL,
            primary_model TEXT,
            working_directory TEXT,
            input_tokens INTEGER NOT NULL,
            cache_read_tokens INTEGER NOT NULL,
            output_tokens INTEGER NOT NULL,
            thinking_tokens INTEGER NOT NULL,
            turns INTEGER NOT NULL,
            updated_at REAL NOT NULL,
            PRIMARY KEY (device_id, provider_id, session_id)
        );

        CREATE TABLE IF NOT EXISTS remote_provider_totals (
            device_id TEXT NOT NULL,
            provider_id TEXT NOT NULL,
            all_input INTEGER NOT NULL,
            all_cache_read INTEGER NOT NULL,
            all_output INTEGER NOT NULL,
            all_thinking INTEGER NOT NULL,
            all_turns INTEGER NOT NULL,
            updated_at REAL NOT NULL,
            PRIMARY KEY (device_id, provider_id)
        );

        CREATE TABLE IF NOT EXISTS remote_model_usage (
            device_id TEXT NOT NULL,
            provider_id TEXT NOT NULL,
            window_key TEXT NOT NULL,
            period_key TEXT NOT NULL,
            model TEXT NOT NULL,
            input_tokens INTEGER NOT NULL,
            cache_read_tokens INTEGER NOT NULL,
            output_tokens INTEGER NOT NULL,
            thinking_tokens INTEGER NOT NULL,
            turns INTEGER NOT NULL,
            updated_at REAL NOT NULL,
            PRIMARY KEY (device_id, provider_id, window_key, period_key, model)
        );

        CREATE TABLE IF NOT EXISTS remote_quota_snapshots (
            device_id TEXT NOT NULL,
            provider_id TEXT NOT NULL,
            fetched_at REAL NOT NULL,
            payload_json BLOB NOT NULL,
            PRIMARY KEY (device_id, provider_id)
        );
        """

        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, schemaSQL, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "schema migration failed"
            if let errMsg { sqlite3_free(errMsg) }
            throw HistoryStoreError.stepFailed(msg)
        }

        // Additive column migration for existing databases.
        _ = sqlite3_exec(handle, "ALTER TABLE session_usage ADD COLUMN working_directory TEXT;", nil, nil, nil)
    }

    public func recordQuotaSnapshot(_ snapshot: QuotaSnapshot, providerId: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw HistoryStoreError.openFailed("Database closed") }

        let incomingBuckets = snapshot.groups.flatMap { $0.buckets }
        if !incomingBuckets.isEmpty, let latest = try loadLatestQuotaSnapshotLocked(db: db, providerId: providerId) {
            let latestBuckets = latest.groups.flatMap { $0.buckets }
            if latestBuckets.count == incomingBuckets.count {
                let latestById = Dictionary(uniqueKeysWithValues: latestBuckets.map { ($0.id, $0) })
                let unchanged = incomingBuckets.allSatisfy { inc in
                    guard let prev = latestById[inc.id] else { return false }
                    let fracMatch = abs(prev.clampedFraction - inc.clampedFraction) < 1e-9
                    let resetMatch: Bool
                    switch (prev.resetTime, inc.resetTime) {
                    case (nil, nil): resetMatch = true
                    case let (a?, b?): resetMatch = abs(a.timeIntervalSince1970 - b.timeIntervalSince1970) < 1.0
                    default: resetMatch = false
                    }
                    return fracMatch && resetMatch
                }
                if unchanged { return }
            }
        }

        let sql = """
        INSERT INTO quota_snapshots
            (provider_id, fetched_at, group_name, bucket_id, bucket_name, window_name, remaining_fraction, reset_time)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?);
        """
        try execSQL(db, "BEGIN IMMEDIATE TRANSACTION;")
        do {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
                throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(stmt) }

            let fetchedAtSec = snapshot.fetchedAt.timeIntervalSince1970
            for group in snapshot.groups {
                for bucket in group.buckets {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)
                    sqlite3_bind_text(stmt, 1, providerId, -1, sqliteTransient)
                    sqlite3_bind_double(stmt, 2, fetchedAtSec)
                    sqlite3_bind_text(stmt, 3, group.name, -1, sqliteTransient)
                    sqlite3_bind_text(stmt, 4, bucket.id, -1, sqliteTransient)
                    sqlite3_bind_text(stmt, 5, bucket.name, -1, sqliteTransient)
                    sqlite3_bind_text(stmt, 6, bucket.window, -1, sqliteTransient)
                    sqlite3_bind_double(stmt, 7, bucket.clampedFraction)
                    if let resetTime = bucket.resetTime {
                        sqlite3_bind_double(stmt, 8, resetTime.timeIntervalSince1970)
                    } else {
                        sqlite3_bind_null(stmt, 8)
                    }
                    if sqlite3_step(stmt) != SQLITE_DONE {
                        throw HistoryStoreError.stepFailed(String(cString: sqlite3_errmsg(db)))
                    }
                }
            }
            try execSQL(db, "COMMIT;")
        } catch {
            try? execSQL(db, "ROLLBACK;")
            throw error
        }
    }

    public func loadLatestQuotaSnapshot(providerId: String) throws -> QuotaSnapshot? {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw HistoryStoreError.openFailed("Database closed") }
        return try loadLatestQuotaSnapshotLocked(db: db, providerId: providerId)
    }

    private func loadLatestQuotaSnapshotLocked(db: OpaquePointer, providerId: String) throws -> QuotaSnapshot? {
        let latestTimeSQL = "SELECT MAX(fetched_at) FROM quota_snapshots WHERE provider_id = ?;"
        var timeStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, latestTimeSQL, -1, &timeStmt, nil) == SQLITE_OK, let timeStmt else {
            throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(timeStmt) }
        sqlite3_bind_text(timeStmt, 1, providerId, -1, sqliteTransient)
        guard sqlite3_step(timeStmt) == SQLITE_ROW, sqlite3_column_type(timeStmt, 0) != SQLITE_NULL else {
            return nil
        }
        let latestFetchedAt = sqlite3_column_double(timeStmt, 0)

        let rowsSQL = """
        SELECT group_name, bucket_id, bucket_name, window_name, remaining_fraction, reset_time
        FROM quota_snapshots
        WHERE provider_id = ? AND fetched_at = ?
        ORDER BY id ASC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, rowsSQL, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, providerId, -1, sqliteTransient)
        sqlite3_bind_double(stmt, 2, latestFetchedAt)

        var groupOrder: [String] = []
        var groupedBuckets: [String: [QuotaBucket]] = [:]
        var bucketIndexByGroup: [String: [String: Int]] = [:]

        while sqlite3_step(stmt) == SQLITE_ROW {
            let groupName = String(cString: sqlite3_column_text(stmt, 0))
            let bucketId = String(cString: sqlite3_column_text(stmt, 1))
            let bucketName = String(cString: sqlite3_column_text(stmt, 2))
            let windowName = String(cString: sqlite3_column_text(stmt, 3))
            let fraction = sqlite3_column_double(stmt, 4)
            let resetTime: Date? = sqlite3_column_type(stmt, 5) == SQLITE_NULL
                ? nil
                : Date(timeIntervalSince1970: sqlite3_column_double(stmt, 5))

            let bucket = QuotaBucket(
                id: bucketId,
                name: bucketName,
                window: windowName,
                remainingFraction: fraction,
                resetTime: resetTime
            )
            if groupedBuckets[groupName] == nil {
                groupOrder.append(groupName)
                groupedBuckets[groupName] = []
                bucketIndexByGroup[groupName] = [:]
            }
            if let existingIdx = bucketIndexByGroup[groupName]?[bucketId] {
                groupedBuckets[groupName]?[existingIdx] = bucket
            } else {
                bucketIndexByGroup[groupName]?[bucketId] = groupedBuckets[groupName]?.count ?? 0
                groupedBuckets[groupName]?.append(bucket)
            }
        }

        let groups = groupOrder.map { name in
            QuotaGroup(name: name, buckets: groupedBuckets[name] ?? [])
        }
        guard !groups.isEmpty else { return nil }
        return QuotaSnapshot(groups: groups, fetchedAt: Date(timeIntervalSince1970: latestFetchedAt))
    }

    public func loadQuotaHistory(providerId: String, bucketId: String? = nil, limit: Int = 40) throws -> [QuotaHistoryPoint] {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw HistoryStoreError.openFailed("Database closed") }

        let sql = bucketId == nil
            ? """
              SELECT provider_id, fetched_at, group_name, bucket_id, bucket_name, window_name, remaining_fraction, reset_time
              FROM quota_snapshots
              WHERE provider_id = ?
              ORDER BY fetched_at DESC, id DESC
              LIMIT ?;
              """
            : """
              SELECT provider_id, fetched_at, group_name, bucket_id, bucket_name, window_name, remaining_fraction, reset_time
              FROM quota_snapshots
              WHERE provider_id = ? AND bucket_id = ?
              ORDER BY fetched_at DESC, id DESC
              LIMIT ?;
              """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, providerId, -1, sqliteTransient)
        if let bucketId {
            sqlite3_bind_text(stmt, 2, bucketId, -1, sqliteTransient)
            sqlite3_bind_int(stmt, 3, Int32(max(1, limit)))
        } else {
            sqlite3_bind_int(stmt, 2, Int32(max(1, limit)))
        }

        var points: [QuotaHistoryPoint] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let pId = String(cString: sqlite3_column_text(stmt, 0))
            let fetchedAt = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 1))
            let groupName = String(cString: sqlite3_column_text(stmt, 2))
            let bucketId = String(cString: sqlite3_column_text(stmt, 3))
            let bucketName = String(cString: sqlite3_column_text(stmt, 4))
            let windowName = String(cString: sqlite3_column_text(stmt, 5))
            let fraction = sqlite3_column_double(stmt, 6)
            let resetTime: Date? = sqlite3_column_type(stmt, 7) == SQLITE_NULL
                ? nil
                : Date(timeIntervalSince1970: sqlite3_column_double(stmt, 7))
            points.append(QuotaHistoryPoint(
                providerId: pId,
                fetchedAt: fetchedAt,
                groupName: groupName,
                bucketId: bucketId,
                bucketName: bucketName,
                window: windowName,
                remainingFraction: fraction,
                resetTime: resetTime
            ))
        }
        return points
    }

    /// Upserts daily, session, model, and all-time token records for a provider.
    /// Uses MAX on each metric so repeated refreshes never double-count and deleted source files
    /// never erase previously persisted historical rows.
    public func syncTokenSummary(_ summary: TokenSummary, providerId: String, now: Date = Date()) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw HistoryStoreError.openFailed("Database closed") }

        let nowSec = now.timeIntervalSince1970
        let dayKeyFmt = Self.dayKeyFormatter()

        try execSQL(db, "BEGIN IMMEDIATE TRANSACTION;")
        do {
            // 1. Upsert daily_usage (keep max observed counts per day so source pruning never erases history)
            let dailySQL = """
            INSERT INTO daily_usage
                (provider_id, day_key, day_start, input_tokens, cache_read_tokens, output_tokens, thinking_tokens, turns, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(provider_id, day_key) DO UPDATE SET
                day_start = excluded.day_start,
                input_tokens = MAX(daily_usage.input_tokens, excluded.input_tokens),
                cache_read_tokens = MAX(daily_usage.cache_read_tokens, excluded.cache_read_tokens),
                output_tokens = MAX(daily_usage.output_tokens, excluded.output_tokens),
                thinking_tokens = MAX(daily_usage.thinking_tokens, excluded.thinking_tokens),
                turns = MAX(daily_usage.turns, excluded.turns),
                updated_at = excluded.updated_at;
            """
            var dailyStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, dailySQL, -1, &dailyStmt, nil) == SQLITE_OK, let dailyStmt else {
                throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(dailyStmt) }

            for point in summary.daily7Days {
                let key = dayKeyFmt.string(from: point.dayStart)
                sqlite3_reset(dailyStmt)
                sqlite3_clear_bindings(dailyStmt)
                sqlite3_bind_text(dailyStmt, 1, providerId, -1, sqliteTransient)
                sqlite3_bind_text(dailyStmt, 2, key, -1, sqliteTransient)
                sqlite3_bind_double(dailyStmt, 3, point.dayStart.timeIntervalSince1970)
                sqlite3_bind_int64(dailyStmt, 4, max(0, point.counts.input))
                sqlite3_bind_int64(dailyStmt, 5, max(0, point.counts.cacheRead))
                sqlite3_bind_int64(dailyStmt, 6, max(0, point.counts.output))
                sqlite3_bind_int64(dailyStmt, 7, max(0, point.counts.thinking))
                sqlite3_bind_int64(dailyStmt, 8, Int64(max(0, point.counts.turns)))
                sqlite3_bind_double(dailyStmt, 9, nowSec)
                if sqlite3_step(dailyStmt) != SQLITE_DONE {
                    throw HistoryStoreError.stepFailed(String(cString: sqlite3_errmsg(db)))
                }
            }

            // 2. Upsert session_usage
            let sessionSQL = """
            INSERT INTO session_usage
                (provider_id, session_id, title, last_modified, primary_model, working_directory, input_tokens, cache_read_tokens, output_tokens, thinking_tokens, turns, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(provider_id, session_id) DO UPDATE SET
                title = excluded.title,
                last_modified = MAX(session_usage.last_modified, excluded.last_modified),
                primary_model = COALESCE(excluded.primary_model, session_usage.primary_model),
                working_directory = COALESCE(excluded.working_directory, session_usage.working_directory),
                input_tokens = MAX(session_usage.input_tokens, excluded.input_tokens),
                cache_read_tokens = MAX(session_usage.cache_read_tokens, excluded.cache_read_tokens),
                output_tokens = MAX(session_usage.output_tokens, excluded.output_tokens),
                thinking_tokens = MAX(session_usage.thinking_tokens, excluded.thinking_tokens),
                turns = MAX(session_usage.turns, excluded.turns),
                updated_at = excluded.updated_at;
            """
            var sessionStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sessionSQL, -1, &sessionStmt, nil) == SQLITE_OK, let sessionStmt else {
                throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(sessionStmt) }

            for session in summary.recentSessions {
                sqlite3_reset(sessionStmt)
                sqlite3_clear_bindings(sessionStmt)
                sqlite3_bind_text(sessionStmt, 1, providerId, -1, sqliteTransient)
                sqlite3_bind_text(sessionStmt, 2, session.conversationId, -1, sqliteTransient)
                sqlite3_bind_text(sessionStmt, 3, session.title, -1, sqliteTransient)
                sqlite3_bind_double(sessionStmt, 4, session.lastModified.timeIntervalSince1970)
                if let model = session.primaryModel {
                    sqlite3_bind_text(sessionStmt, 5, model, -1, sqliteTransient)
                } else {
                    sqlite3_bind_null(sessionStmt, 5)
                }
                if let workingDir = session.workingDirectory, !workingDir.isEmpty {
                    sqlite3_bind_text(sessionStmt, 6, workingDir, -1, sqliteTransient)
                } else {
                    sqlite3_bind_null(sessionStmt, 6)
                }
                sqlite3_bind_int64(sessionStmt, 7, max(0, session.counts.input))
                sqlite3_bind_int64(sessionStmt, 8, max(0, session.counts.cacheRead))
                sqlite3_bind_int64(sessionStmt, 9, max(0, session.counts.output))
                sqlite3_bind_int64(sessionStmt, 10, max(0, session.counts.thinking))
                sqlite3_bind_int64(sessionStmt, 11, Int64(max(0, session.counts.turns)))
                sqlite3_bind_double(sessionStmt, 12, nowSec)
                if sqlite3_step(sessionStmt) != SQLITE_DONE {
                    throw HistoryStoreError.stepFailed(String(cString: sqlite3_errmsg(db)))
                }
            }

            // 3. Upsert model_window_usage keyed by period_key (todayKey for today/7d, "all" for all-time)
            let todayKey = dayKeyFmt.string(from: Calendar.current.startOfDay(for: now))
            let modelSQL = """
            INSERT INTO model_window_usage
                (provider_id, window_key, period_key, model, input_tokens, cache_read_tokens, output_tokens, thinking_tokens, turns, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(provider_id, window_key, period_key, model) DO UPDATE SET
                input_tokens = MAX(model_window_usage.input_tokens, excluded.input_tokens),
                cache_read_tokens = MAX(model_window_usage.cache_read_tokens, excluded.cache_read_tokens),
                output_tokens = MAX(model_window_usage.output_tokens, excluded.output_tokens),
                thinking_tokens = MAX(model_window_usage.thinking_tokens, excluded.thinking_tokens),
                turns = MAX(model_window_usage.turns, excluded.turns),
                updated_at = excluded.updated_at;
            """
            var modelStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, modelSQL, -1, &modelStmt, nil) == SQLITE_OK, let modelStmt else {
                throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(modelStmt) }

            let windowPairs: [(String, String, [ModelTokenUsage])] = [
                ("today", todayKey, summary.byModelToday),
                ("day", todayKey, summary.byModelToday),
                ("7d", todayKey, summary.byModel7Days),
                ("all", "all", summary.byModelAllTime)
            ]
            for (windowKey, periodKey, models) in windowPairs {
                for m in models {
                    sqlite3_reset(modelStmt)
                    sqlite3_clear_bindings(modelStmt)
                    sqlite3_bind_text(modelStmt, 1, providerId, -1, sqliteTransient)
                    sqlite3_bind_text(modelStmt, 2, windowKey, -1, sqliteTransient)
                    sqlite3_bind_text(modelStmt, 3, periodKey, -1, sqliteTransient)
                    sqlite3_bind_text(modelStmt, 4, m.model, -1, sqliteTransient)
                    sqlite3_bind_int64(modelStmt, 5, max(0, m.counts.input))
                    sqlite3_bind_int64(modelStmt, 6, max(0, m.counts.cacheRead))
                    sqlite3_bind_int64(modelStmt, 7, max(0, m.counts.output))
                    sqlite3_bind_int64(modelStmt, 8, max(0, m.counts.thinking))
                    sqlite3_bind_int64(modelStmt, 9, Int64(max(0, m.counts.turns)))
                    sqlite3_bind_double(modelStmt, 10, nowSec)
                    if sqlite3_step(modelStmt) != SQLITE_DONE {
                        throw HistoryStoreError.stepFailed(String(cString: sqlite3_errmsg(db)))
                    }
                }
            }

            // 4. Upsert provider_totals (preserves all-time monotonic high-water mark)
            let totalsSQL = """
            INSERT INTO provider_totals
                (provider_id, all_input, all_cache_read, all_output, all_thinking, all_turns, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(provider_id) DO UPDATE SET
                all_input = MAX(provider_totals.all_input, excluded.all_input),
                all_cache_read = MAX(provider_totals.all_cache_read, excluded.all_cache_read),
                all_output = MAX(provider_totals.all_output, excluded.all_output),
                all_thinking = MAX(provider_totals.all_thinking, excluded.all_thinking),
                all_turns = MAX(provider_totals.all_turns, excluded.all_turns),
                updated_at = excluded.updated_at;
            """
            var totalsStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, totalsSQL, -1, &totalsStmt, nil) == SQLITE_OK, let totalsStmt else {
                throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
            }
            defer { sqlite3_finalize(totalsStmt) }

            sqlite3_bind_text(totalsStmt, 1, providerId, -1, sqliteTransient)
            sqlite3_bind_int64(totalsStmt, 2, max(0, summary.allTime.input))
            sqlite3_bind_int64(totalsStmt, 3, max(0, summary.allTime.cacheRead))
            sqlite3_bind_int64(totalsStmt, 4, max(0, summary.allTime.output))
            sqlite3_bind_int64(totalsStmt, 5, max(0, summary.allTime.thinking))
            sqlite3_bind_int64(totalsStmt, 6, Int64(max(0, summary.allTime.turns)))
            sqlite3_bind_double(totalsStmt, 7, nowSec)
            if sqlite3_step(totalsStmt) != SQLITE_DONE {
                throw HistoryStoreError.stepFailed(String(cString: sqlite3_errmsg(db)))
            }

            try execSQL(db, "COMMIT;")
        } catch {
            try? execSQL(db, "ROLLBACK;")
            throw error
        }
    }

    public func loadTokenSummary(providerId: String?, now: Date = Date()) throws -> TokenSummary {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw HistoryStoreError.openFailed("Database closed") }

        let cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        let dayKeyFmt = Self.dayKeyFormatter()
        let dayLabelFmt = DateFormatter()
        dayLabelFmt.dateFormat = "EEE"

        var dayCountsByKey: [String: TokenCounts] = [:]
        let dailySQL = providerId == nil
            ? """
              SELECT day_key, SUM(input_tokens), SUM(cache_read_tokens), SUM(output_tokens), SUM(thinking_tokens), SUM(turns)
              FROM daily_usage GROUP BY day_key;
              """
            : """
              SELECT day_key, input_tokens, cache_read_tokens, output_tokens, thinking_tokens, turns
              FROM daily_usage WHERE provider_id = ?;
              """
        var dailyStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, dailySQL, -1, &dailyStmt, nil) == SQLITE_OK, let dailyStmt else {
            throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(dailyStmt) }
        if let providerId {
            sqlite3_bind_text(dailyStmt, 1, providerId, -1, sqliteTransient)
        }
        while sqlite3_step(dailyStmt) == SQLITE_ROW {
            let key = String(cString: sqlite3_column_text(dailyStmt, 0))
            dayCountsByKey[key] = TokenCounts(
                input: sqlite3_column_int64(dailyStmt, 1),
                cacheRead: sqlite3_column_int64(dailyStmt, 2),
                output: sqlite3_column_int64(dailyStmt, 3),
                thinking: sqlite3_column_int64(dailyStmt, 4),
                turns: Int(sqlite3_column_int64(dailyStmt, 5))
            )
        }

        let todayKey = dayKeyFmt.string(from: startToday)
        let todayCounts = dayCountsByKey[todayKey] ?? TokenCounts()

        var sevenDayKeys: [String] = []
        var sevenDaysCounts = TokenCounts()
        var daily7Days: [DailyTokenPoint] = []
        for offset in (0..<7).reversed() {
            let day = cal.date(byAdding: .day, value: -offset, to: startToday) ?? startToday
            let key = dayKeyFmt.string(from: day)
            sevenDayKeys.append(key)
            let counts = dayCountsByKey[key] ?? TokenCounts()
            sevenDaysCounts.add(counts)
            daily7Days.append(DailyTokenPoint(
                dayStart: day,
                label: dayLabelFmt.string(from: day),
                counts: counts
            ))
        }

        // Accumulate all persisted daily rows so allTime continues growing after >7d transcript rotation
        var persistedDailySum = TokenCounts()
        for counts in dayCountsByKey.values {
            persistedDailySum.add(counts)
        }
        let persistedSessionSum = try querySessionSum(db: db, providerId: providerId)

        // All-time totals from provider_totals, guaranteed >= persistedDailySum, persistedSessionSum, sevenDaysCounts, todayCounts
        let totalsSQL = providerId == nil
            ? """
              SELECT COALESCE(SUM(all_input), 0), COALESCE(SUM(all_cache_read), 0), COALESCE(SUM(all_output), 0), COALESCE(SUM(all_thinking), 0), COALESCE(SUM(all_turns), 0)
              FROM provider_totals;
              """
            : """
              SELECT all_input, all_cache_read, all_output, all_thinking, all_turns
              FROM provider_totals WHERE provider_id = ?;
              """
        var totalsStmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, totalsSQL, -1, &totalsStmt, nil) == SQLITE_OK, let totalsStmt else {
            throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(totalsStmt) }
        if let providerId {
            sqlite3_bind_text(totalsStmt, 1, providerId, -1, sqliteTransient)
        }
        var allTimeCounts = TokenCounts()
        if sqlite3_step(totalsStmt) == SQLITE_ROW {
            allTimeCounts = TokenCounts(
                input: sqlite3_column_int64(totalsStmt, 0),
                cacheRead: sqlite3_column_int64(totalsStmt, 1),
                output: sqlite3_column_int64(totalsStmt, 2),
                thinking: sqlite3_column_int64(totalsStmt, 3),
                turns: Int(sqlite3_column_int64(totalsStmt, 4))
            )
        }
        // Enforce invariant: today <= last7Days <= allTime and include rotated historical days/sessions
        sevenDaysCounts = Self.elementwiseMax(sevenDaysCounts, todayCounts)
        allTimeCounts = Self.elementwiseMax(allTimeCounts, persistedDailySum)
        allTimeCounts = Self.elementwiseMax(allTimeCounts, persistedSessionSum)
        allTimeCounts = Self.elementwiseMax(allTimeCounts, sevenDaysCounts)

        let recentSessions = try queryRecentSessions(db: db, providerId: providerId, limit: 15)
        let totalSessionCount = try querySessionCount(db: db, providerId: providerId)
        let byModelToday = try queryModels(db: db, providerId: providerId, windowKey: "today", periodKey: todayKey)
        let byModel7dSnapshot = try queryModels(db: db, providerId: providerId, windowKey: "7d", periodKey: todayKey)
        let byModel7dRollup = try queryModelsForPeriods(db: db, providerId: providerId, windowKey: "day", periodKeys: sevenDayKeys)
        let byModel7Days = Self.mergeModelUsage(byModel7dSnapshot, byModel7dRollup)
        let byModelAllSnapshot = try queryModels(db: db, providerId: providerId, windowKey: "all", periodKey: "all")
        let byModelAllRollup = try queryModelsForPeriods(db: db, providerId: providerId, windowKey: "day", periodKeys: nil)
        let byModelAllTime = Self.mergeModelUsage(byModelAllSnapshot, byModelAllRollup)

        return TokenSummary(
            today: todayCounts,
            last7Days: sevenDaysCounts,
            allTime: allTimeCounts,
            byModelToday: byModelToday,
            byModel7Days: byModel7Days,
            byModelAllTime: byModelAllTime,
            daily7Days: daily7Days,
            recentSessions: recentSessions,
            scannedFiles: totalSessionCount,
            skippedMalformedLines: 0,
            scanDurationMs: 0,
            scannedAt: now
        )
    }

    private func queryRecentSessions(db: OpaquePointer, providerId: String?, limit: Int) throws -> [SessionTokenUsage] {
        let sql = providerId == nil
            ? """
              SELECT provider_id, session_id, title, last_modified, primary_model, working_directory, input_tokens, cache_read_tokens, output_tokens, thinking_tokens, turns
              FROM session_usage
              ORDER BY last_modified DESC
              LIMIT ?;
              """
            : """
              SELECT provider_id, session_id, title, last_modified, primary_model, working_directory, input_tokens, cache_read_tokens, output_tokens, thinking_tokens, turns
              FROM session_usage
              WHERE provider_id = ?
              ORDER BY last_modified DESC
              LIMIT ?;
              """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        if let providerId {
            sqlite3_bind_text(stmt, 1, providerId, -1, sqliteTransient)
            sqlite3_bind_int(stmt, 2, Int32(limit))
        } else {
            sqlite3_bind_int(stmt, 1, Int32(limit))
        }

        var result: [SessionTokenUsage] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let pId = String(cString: sqlite3_column_text(stmt, 0))
            let sid = String(cString: sqlite3_column_text(stmt, 1))
            let title = String(cString: sqlite3_column_text(stmt, 2))
            let lastMod = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 3))
            let primaryModel: String? = sqlite3_column_type(stmt, 4) == SQLITE_NULL
                ? nil
                : String(cString: sqlite3_column_text(stmt, 4))
            let workingDir: String? = sqlite3_column_type(stmt, 5) == SQLITE_NULL
                ? nil
                : String(cString: sqlite3_column_text(stmt, 5))
            let counts = TokenCounts(
                input: sqlite3_column_int64(stmt, 6),
                cacheRead: sqlite3_column_int64(stmt, 7),
                output: sqlite3_column_int64(stmt, 8),
                thinking: sqlite3_column_int64(stmt, 9),
                turns: Int(sqlite3_column_int64(stmt, 10))
            )
            result.append(SessionTokenUsage(
                conversationId: sid,
                title: title,
                lastModified: lastMod,
                counts: counts,
                primaryModel: primaryModel,
                providerId: ProviderID(rawValue: pId),
                workingDirectory: workingDir
            ))
        }
        return result
    }

    private func querySessionSum(db: OpaquePointer, providerId: String?) throws -> TokenCounts {
        let sql = providerId == nil
            ? "SELECT COALESCE(SUM(input_tokens), 0), COALESCE(SUM(cache_read_tokens), 0), COALESCE(SUM(output_tokens), 0), COALESCE(SUM(thinking_tokens), 0), COALESCE(SUM(turns), 0) FROM session_usage;"
            : "SELECT COALESCE(SUM(input_tokens), 0), COALESCE(SUM(cache_read_tokens), 0), COALESCE(SUM(output_tokens), 0), COALESCE(SUM(thinking_tokens), 0), COALESCE(SUM(turns), 0) FROM session_usage WHERE provider_id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        if let providerId {
            sqlite3_bind_text(stmt, 1, providerId, -1, sqliteTransient)
        }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return TokenCounts() }
        return TokenCounts(
            input: sqlite3_column_int64(stmt, 0),
            cacheRead: sqlite3_column_int64(stmt, 1),
            output: sqlite3_column_int64(stmt, 2),
            thinking: sqlite3_column_int64(stmt, 3),
            turns: Int(sqlite3_column_int64(stmt, 4))
        )
    }

    private func queryModelsForPeriods(db: OpaquePointer, providerId: String?, windowKey: String, periodKeys: [String]?) throws -> [ModelTokenUsage] {
        var clauses = ["window_key = ?"]
        if providerId != nil {
            clauses.append("provider_id = ?")
        }
        if let periodKeys {
            guard !periodKeys.isEmpty else { return [] }
            let placeholders = Array(repeating: "?", count: periodKeys.count).joined(separator: ", ")
            clauses.append("period_key IN (\(placeholders))")
        }
        let sql = """
        SELECT model, SUM(input_tokens), SUM(cache_read_tokens), SUM(output_tokens), SUM(thinking_tokens), SUM(turns)
        FROM model_window_usage
        WHERE \(clauses.joined(separator: " AND "))
        GROUP BY model
        ORDER BY SUM(input_tokens + cache_read_tokens + output_tokens + thinking_tokens) DESC;
        """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        var bindIdx: Int32 = 1
        sqlite3_bind_text(stmt, bindIdx, windowKey, -1, sqliteTransient)
        bindIdx += 1
        if let providerId {
            sqlite3_bind_text(stmt, bindIdx, providerId, -1, sqliteTransient)
            bindIdx += 1
        }
        if let periodKeys {
            for key in periodKeys {
                sqlite3_bind_text(stmt, bindIdx, key, -1, sqliteTransient)
                bindIdx += 1
            }
        }
        var result: [ModelTokenUsage] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let model = String(cString: sqlite3_column_text(stmt, 0))
            let counts = TokenCounts(
                input: sqlite3_column_int64(stmt, 1),
                cacheRead: sqlite3_column_int64(stmt, 2),
                output: sqlite3_column_int64(stmt, 3),
                thinking: sqlite3_column_int64(stmt, 4),
                turns: Int(sqlite3_column_int64(stmt, 5))
            )
            result.append(ModelTokenUsage(model: model, counts: counts))
        }
        return result
    }

    static func elementwiseMax(_ a: TokenCounts, _ b: TokenCounts) -> TokenCounts {
        TokenCounts(
            input: max(a.input, b.input),
            cacheRead: max(a.cacheRead, b.cacheRead),
            output: max(a.output, b.output),
            thinking: max(a.thinking, b.thinking),
            turns: max(a.turns, b.turns)
        )
    }

    private static func mergeModelUsage(_ lhs: [ModelTokenUsage], _ rhs: [ModelTokenUsage]) -> [ModelTokenUsage] {
        var byModel: [String: TokenCounts] = [:]
        for item in lhs {
            byModel[item.model] = elementwiseMax(byModel[item.model] ?? TokenCounts(), item.counts)
        }
        for item in rhs {
            byModel[item.model] = elementwiseMax(byModel[item.model] ?? TokenCounts(), item.counts)
        }
        return byModel
            .map { ModelTokenUsage(model: $0.key, counts: $0.value) }
            .sorted { $0.counts.total > $1.counts.total }
    }

    private func querySessionCount(db: OpaquePointer, providerId: String?) throws -> Int {
        let sql = providerId == nil
            ? "SELECT COUNT(*) FROM session_usage;"
            : "SELECT COUNT(*) FROM session_usage WHERE provider_id = ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        if let providerId {
            sqlite3_bind_text(stmt, 1, providerId, -1, sqliteTransient)
        }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private func queryModels(db: OpaquePointer, providerId: String?, windowKey: String, periodKey: String) throws -> [ModelTokenUsage] {
        let sql = providerId == nil
            ? """
              SELECT model, SUM(input_tokens), SUM(cache_read_tokens), SUM(output_tokens), SUM(thinking_tokens), SUM(turns)
              FROM model_window_usage
              WHERE window_key = ? AND period_key = ?
              GROUP BY model
              ORDER BY SUM(input_tokens + cache_read_tokens + output_tokens + thinking_tokens) DESC;
              """
            : """
              SELECT model, input_tokens, cache_read_tokens, output_tokens, thinking_tokens, turns
              FROM model_window_usage
              WHERE provider_id = ? AND window_key = ? AND period_key = ?
              ORDER BY (input_tokens + cache_read_tokens + output_tokens + thinking_tokens) DESC;
              """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        defer { sqlite3_finalize(stmt) }
        if let providerId {
            sqlite3_bind_text(stmt, 1, providerId, -1, sqliteTransient)
            sqlite3_bind_text(stmt, 2, windowKey, -1, sqliteTransient)
            sqlite3_bind_text(stmt, 3, periodKey, -1, sqliteTransient)
        } else {
            sqlite3_bind_text(stmt, 1, windowKey, -1, sqliteTransient)
            sqlite3_bind_text(stmt, 2, periodKey, -1, sqliteTransient)
        }

        var result: [ModelTokenUsage] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let model = String(cString: sqlite3_column_text(stmt, 0))
            let counts = TokenCounts(
                input: sqlite3_column_int64(stmt, 1),
                cacheRead: sqlite3_column_int64(stmt, 2),
                output: sqlite3_column_int64(stmt, 3),
                thinking: sqlite3_column_int64(stmt, 4),
                turns: Int(sqlite3_column_int64(stmt, 5))
            )
            result.append(ModelTokenUsage(model: model, counts: counts))
        }
        return result
    }

    func execSQL(_ db: OpaquePointer, _ sql: String) throws {
        var errMsg: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &errMsg) != SQLITE_OK {
            let msg = errMsg.map { String(cString: $0) } ?? "SQLite exec failed"
            if let errMsg { sqlite3_free(errMsg) }
            throw HistoryStoreError.stepFailed(msg)
        }
    }

    static func dayKeyFormatter() -> DateFormatter {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt
    }
}
