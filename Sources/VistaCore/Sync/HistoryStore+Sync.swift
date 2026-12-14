import Foundation
import SQLite3

extension HistoryStore {
    public func exportSyncPayload(
        deviceId: String,
        deviceName: String,
        now: Date = Date()
    ) throws -> SyncPayload {
        var providerData: [SyncedProviderData] = []
        for provider in ProviderID.allCases {
            let pid = provider.rawValue
            let summary = try loadTokenSummary(providerId: pid, now: now)
            let quota = try loadLatestQuotaSnapshot(providerId: pid)
            let hasTokens = summary.allTime.total > 0 || summary.scannedFiles > 0 || summary.daily7Days.contains(where: { $0.counts.total > 0 })
            guard hasTokens || quota != nil else { continue }
            providerData.append(SyncedProviderData(
                providerId: pid,
                latestQuota: quota,
                dailyUsage: summary.daily7Days.filter { $0.counts.total > 0 || $0.counts.turns > 0 },
                recentSessions: summary.recentSessions,
                allTime: summary.allTime,
                byModelToday: summary.byModelToday,
                byModel7Days: summary.byModel7Days,
                byModelAllTime: summary.byModelAllTime
            ))
        }
        return SyncPayload(
            deviceId: deviceId,
            deviceName: deviceName,
            exportedAt: now,
            providers: providerData
        )
    }

    public func upsertRemoteSyncPayload(
        _ payload: SyncPayload,
        endpoint: String,
        now: Date = Date()
    ) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw HistoryStoreError.openFailed("Database closed") }

        let nowSec = now.timeIntervalSince1970
        let dayKeyFmt = Self.dayKeyFormatter()
        let todayKey = dayKeyFmt.string(from: Calendar.current.startOfDay(for: now))
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        try execSQL(db, "BEGIN IMMEDIATE TRANSACTION;")
        do {
            try upsertPeerRowLocked(
                db: db,
                deviceId: payload.deviceId,
                deviceName: payload.deviceName,
                endpoint: endpoint,
                lastSyncAt: nowSec,
                lastError: nil
            )

            let dailySQL = """
            INSERT INTO remote_daily_usage
                (device_id, provider_id, day_key, day_start, input_tokens, cache_read_tokens, output_tokens, thinking_tokens, turns, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(device_id, provider_id, day_key) DO UPDATE SET
                day_start = excluded.day_start,
                input_tokens = MAX(remote_daily_usage.input_tokens, excluded.input_tokens),
                cache_read_tokens = MAX(remote_daily_usage.cache_read_tokens, excluded.cache_read_tokens),
                output_tokens = MAX(remote_daily_usage.output_tokens, excluded.output_tokens),
                thinking_tokens = MAX(remote_daily_usage.thinking_tokens, excluded.thinking_tokens),
                turns = MAX(remote_daily_usage.turns, excluded.turns),
                updated_at = excluded.updated_at;
            """
            let dailyStmt = try prepareLocked(db: db, sql: dailySQL)
            defer { sqlite3_finalize(dailyStmt) }

            let sessionSQL = """
            INSERT INTO remote_session_usage
                (device_id, provider_id, session_id, title, last_modified, primary_model, input_tokens, cache_read_tokens, output_tokens, thinking_tokens, turns, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(device_id, provider_id, session_id) DO UPDATE SET
                title = excluded.title,
                last_modified = MAX(remote_session_usage.last_modified, excluded.last_modified),
                primary_model = COALESCE(excluded.primary_model, remote_session_usage.primary_model),
                input_tokens = MAX(remote_session_usage.input_tokens, excluded.input_tokens),
                cache_read_tokens = MAX(remote_session_usage.cache_read_tokens, excluded.cache_read_tokens),
                output_tokens = MAX(remote_session_usage.output_tokens, excluded.output_tokens),
                thinking_tokens = MAX(remote_session_usage.thinking_tokens, excluded.thinking_tokens),
                turns = MAX(remote_session_usage.turns, excluded.turns),
                updated_at = excluded.updated_at;
            """
            let sessionStmt = try prepareLocked(db: db, sql: sessionSQL)
            defer { sqlite3_finalize(sessionStmt) }

            let totalsSQL = """
            INSERT INTO remote_provider_totals
                (device_id, provider_id, all_input, all_cache_read, all_output, all_thinking, all_turns, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(device_id, provider_id) DO UPDATE SET
                all_input = MAX(remote_provider_totals.all_input, excluded.all_input),
                all_cache_read = MAX(remote_provider_totals.all_cache_read, excluded.all_cache_read),
                all_output = MAX(remote_provider_totals.all_output, excluded.all_output),
                all_thinking = MAX(remote_provider_totals.all_thinking, excluded.all_thinking),
                all_turns = MAX(remote_provider_totals.all_turns, excluded.all_turns),
                updated_at = excluded.updated_at;
            """
            let totalsStmt = try prepareLocked(db: db, sql: totalsSQL)
            defer { sqlite3_finalize(totalsStmt) }

            let modelSQL = """
            INSERT INTO remote_model_usage
                (device_id, provider_id, window_key, period_key, model, input_tokens, cache_read_tokens, output_tokens, thinking_tokens, turns, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(device_id, provider_id, window_key, period_key, model) DO UPDATE SET
                input_tokens = MAX(remote_model_usage.input_tokens, excluded.input_tokens),
                cache_read_tokens = MAX(remote_model_usage.cache_read_tokens, excluded.cache_read_tokens),
                output_tokens = MAX(remote_model_usage.output_tokens, excluded.output_tokens),
                thinking_tokens = MAX(remote_model_usage.thinking_tokens, excluded.thinking_tokens),
                turns = MAX(remote_model_usage.turns, excluded.turns),
                updated_at = excluded.updated_at;
            """
            let modelStmt = try prepareLocked(db: db, sql: modelSQL)
            defer { sqlite3_finalize(modelStmt) }

            let quotaSQL = """
            INSERT INTO remote_quota_snapshots (device_id, provider_id, fetched_at, payload_json)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(device_id, provider_id) DO UPDATE SET
                fetched_at = CASE WHEN excluded.fetched_at >= remote_quota_snapshots.fetched_at THEN excluded.fetched_at ELSE remote_quota_snapshots.fetched_at END,
                payload_json = CASE WHEN excluded.fetched_at >= remote_quota_snapshots.fetched_at THEN excluded.payload_json ELSE remote_quota_snapshots.payload_json END;
            """
            let quotaStmt = try prepareLocked(db: db, sql: quotaSQL)
            defer { sqlite3_finalize(quotaStmt) }

            for item in payload.providers {
                for point in item.dailyUsage {
                    let key = dayKeyFmt.string(from: point.dayStart)
                    sqlite3_reset(dailyStmt)
                    sqlite3_clear_bindings(dailyStmt)
                    sqlite3_bind_text(dailyStmt, 1, payload.deviceId, -1, sqliteTransient)
                    sqlite3_bind_text(dailyStmt, 2, item.providerId, -1, sqliteTransient)
                    sqlite3_bind_text(dailyStmt, 3, key, -1, sqliteTransient)
                    sqlite3_bind_double(dailyStmt, 4, point.dayStart.timeIntervalSince1970)
                    sqlite3_bind_int64(dailyStmt, 5, max(0, point.counts.input))
                    sqlite3_bind_int64(dailyStmt, 6, max(0, point.counts.cacheRead))
                    sqlite3_bind_int64(dailyStmt, 7, max(0, point.counts.output))
                    sqlite3_bind_int64(dailyStmt, 8, max(0, point.counts.thinking))
                    sqlite3_bind_int64(dailyStmt, 9, Int64(max(0, point.counts.turns)))
                    sqlite3_bind_double(dailyStmt, 10, nowSec)
                    if sqlite3_step(dailyStmt) != SQLITE_DONE {
                        throw HistoryStoreError.stepFailed(String(cString: sqlite3_errmsg(db)))
                    }
                }

                for session in item.recentSessions {
                    sqlite3_reset(sessionStmt)
                    sqlite3_clear_bindings(sessionStmt)
                    sqlite3_bind_text(sessionStmt, 1, payload.deviceId, -1, sqliteTransient)
                    sqlite3_bind_text(sessionStmt, 2, item.providerId, -1, sqliteTransient)
                    sqlite3_bind_text(sessionStmt, 3, session.conversationId, -1, sqliteTransient)
                    sqlite3_bind_text(sessionStmt, 4, session.title, -1, sqliteTransient)
                    sqlite3_bind_double(sessionStmt, 5, session.lastModified.timeIntervalSince1970)
                    if let model = session.primaryModel {
                        sqlite3_bind_text(sessionStmt, 6, model, -1, sqliteTransient)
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

                sqlite3_reset(totalsStmt)
                sqlite3_clear_bindings(totalsStmt)
                sqlite3_bind_text(totalsStmt, 1, payload.deviceId, -1, sqliteTransient)
                sqlite3_bind_text(totalsStmt, 2, item.providerId, -1, sqliteTransient)
                sqlite3_bind_int64(totalsStmt, 3, max(0, item.allTime.input))
                sqlite3_bind_int64(totalsStmt, 4, max(0, item.allTime.cacheRead))
                sqlite3_bind_int64(totalsStmt, 5, max(0, item.allTime.output))
                sqlite3_bind_int64(totalsStmt, 6, max(0, item.allTime.thinking))
                sqlite3_bind_int64(totalsStmt, 7, Int64(max(0, item.allTime.turns)))
                sqlite3_bind_double(totalsStmt, 8, nowSec)
                if sqlite3_step(totalsStmt) != SQLITE_DONE {
                    throw HistoryStoreError.stepFailed(String(cString: sqlite3_errmsg(db)))
                }

                let windowPairs: [(String, String, [ModelTokenUsage])] = [
                    ("today", todayKey, item.byModelToday),
                    ("7d", todayKey, item.byModel7Days),
                    ("all", "all", item.byModelAllTime)
                ]
                for (windowKey, periodKey, models) in windowPairs {
                    for modelUsage in models {
                        sqlite3_reset(modelStmt)
                        sqlite3_clear_bindings(modelStmt)
                        sqlite3_bind_text(modelStmt, 1, payload.deviceId, -1, sqliteTransient)
                        sqlite3_bind_text(modelStmt, 2, item.providerId, -1, sqliteTransient)
                        sqlite3_bind_text(modelStmt, 3, windowKey, -1, sqliteTransient)
                        sqlite3_bind_text(modelStmt, 4, periodKey, -1, sqliteTransient)
                        sqlite3_bind_text(modelStmt, 5, modelUsage.model, -1, sqliteTransient)
                        sqlite3_bind_int64(modelStmt, 6, max(0, modelUsage.counts.input))
                        sqlite3_bind_int64(modelStmt, 7, max(0, modelUsage.counts.cacheRead))
                        sqlite3_bind_int64(modelStmt, 8, max(0, modelUsage.counts.output))
                        sqlite3_bind_int64(modelStmt, 9, max(0, modelUsage.counts.thinking))
                        sqlite3_bind_int64(modelStmt, 10, Int64(max(0, modelUsage.counts.turns)))
                        sqlite3_bind_double(modelStmt, 11, nowSec)
                        if sqlite3_step(modelStmt) != SQLITE_DONE {
                            throw HistoryStoreError.stepFailed(String(cString: sqlite3_errmsg(db)))
                        }
                    }
                }

                if let quota = item.latestQuota, let blob = try? encoder.encode(quota) {
                    sqlite3_reset(quotaStmt)
                    sqlite3_clear_bindings(quotaStmt)
                    sqlite3_bind_text(quotaStmt, 1, payload.deviceId, -1, sqliteTransient)
                    sqlite3_bind_text(quotaStmt, 2, item.providerId, -1, sqliteTransient)
                    sqlite3_bind_double(quotaStmt, 3, quota.fetchedAt.timeIntervalSince1970)
                    _ = blob.withUnsafeBytes { ptr in
                        sqlite3_bind_blob(quotaStmt, 4, ptr.baseAddress, Int32(blob.count), sqliteTransient)
                    }
                    if sqlite3_step(quotaStmt) != SQLITE_DONE {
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

    public func recordPeerSyncError(
        deviceId: String,
        deviceName: String,
        endpoint: String,
        error: String,
        now: Date = Date()
    ) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw HistoryStoreError.openFailed("Database closed") }

        let sql = """
        INSERT INTO synced_peers (device_id, device_name, endpoint, last_sync_at, last_error)
        VALUES (?, ?, ?, NULL, ?)
        ON CONFLICT(device_id) DO UPDATE SET
            device_name = excluded.device_name,
            endpoint = excluded.endpoint,
            last_error = excluded.last_error;
        """
        let stmt = try prepareLocked(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, deviceId, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 2, deviceName, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 3, endpoint, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 4, error, -1, sqliteTransient)
        if sqlite3_step(stmt) != SQLITE_DONE {
            throw HistoryStoreError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    public func removeSyncedPeer(deviceId: String) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw HistoryStoreError.openFailed("Database closed") }

        let tables = [
            "synced_peers",
            "remote_daily_usage",
            "remote_session_usage",
            "remote_provider_totals",
            "remote_model_usage",
            "remote_quota_snapshots"
        ]
        try execSQL(db, "BEGIN IMMEDIATE TRANSACTION;")
        do {
            for table in tables {
                let stmt = try prepareLocked(db: db, sql: "DELETE FROM \(table) WHERE device_id = ?;")
                defer { sqlite3_finalize(stmt) }
                sqlite3_bind_text(stmt, 1, deviceId, -1, sqliteTransient)
                if sqlite3_step(stmt) != SQLITE_DONE {
                    throw HistoryStoreError.stepFailed(String(cString: sqlite3_errmsg(db)))
                }
            }
            try execSQL(db, "COMMIT;")
        } catch {
            try? execSQL(db, "ROLLBACK;")
            throw error
        }
    }

    public func loadSyncedPeers() throws -> [SyncedPeerStatus] {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw HistoryStoreError.openFailed("Database closed") }

        let sql = """
        SELECT device_id, device_name, endpoint, last_sync_at, last_error
        FROM synced_peers
        ORDER BY device_name COLLATE NOCASE ASC;
        """
        let stmt = try prepareLocked(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }

        var peers: [SyncedPeerStatus] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let deviceId = String(cString: sqlite3_column_text(stmt, 0))
            let deviceName = String(cString: sqlite3_column_text(stmt, 1))
            let endpoint = String(cString: sqlite3_column_text(stmt, 2))
            let lastSyncAt: Date? = sqlite3_column_type(stmt, 3) == SQLITE_NULL
                ? nil
                : Date(timeIntervalSince1970: sqlite3_column_double(stmt, 3))
            let lastError: String? = sqlite3_column_type(stmt, 4) == SQLITE_NULL
                ? nil
                : String(cString: sqlite3_column_text(stmt, 4))
            peers.append(SyncedPeerStatus(
                deviceId: deviceId,
                deviceName: deviceName,
                endpoint: endpoint,
                lastSyncAt: lastSyncAt,
                lastError: lastError
            ))
        }
        return peers
    }

    public func loadRemoteLatestQuotas(providerId: String) throws -> [(deviceName: String, snapshot: QuotaSnapshot)] {
        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw HistoryStoreError.openFailed("Database closed") }

        let sql = """
        SELECT COALESCE(p.device_name, r.device_id), r.payload_json
        FROM remote_quota_snapshots r
        LEFT JOIN synced_peers p ON p.device_id = r.device_id
        WHERE r.provider_id = ?
        ORDER BY r.fetched_at DESC;
        """
        let stmt = try prepareLocked(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, providerId, -1, sqliteTransient)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var results: [(deviceName: String, snapshot: QuotaSnapshot)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let name = String(cString: sqlite3_column_text(stmt, 0))
            guard let bytes = sqlite3_column_blob(stmt, 1) else { continue }
            let length = Int(sqlite3_column_bytes(stmt, 1))
            let data = Data(bytes: bytes, count: length)
            if let snap = try? decoder.decode(QuotaSnapshot.self, from: data) {
                results.append((deviceName: name, snapshot: snap))
            }
        }
        return results
    }

    public func loadCombinedTokenSummary(
        providerId: String?,
        includeRemote: Bool,
        now: Date = Date()
    ) throws -> TokenSummary {
        let local = try loadTokenSummary(providerId: providerId, now: now)
        guard includeRemote else { return local }

        lock.lock()
        defer { lock.unlock() }
        guard let db else { throw HistoryStoreError.openFailed("Database closed") }

        let cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        let dayKeyFmt = Self.dayKeyFormatter()
        let todayKey = dayKeyFmt.string(from: startToday)

        let remoteDays = try queryRemoteDailyMapLocked(db: db, providerId: providerId)
        var daily7Days: [DailyTokenPoint] = []
        var sevenDaysCounts = TokenCounts()
        var todayCounts = local.today

        for point in local.daily7Days {
            let key = dayKeyFmt.string(from: point.dayStart)
            var merged = point.counts
            if let remote = remoteDays[key] {
                merged.add(remote)
            }
            if key == todayKey {
                todayCounts = merged
            }
            sevenDaysCounts.add(merged)
            daily7Days.append(DailyTokenPoint(dayStart: point.dayStart, label: point.label, counts: merged))
        }

        var remoteDailySum = TokenCounts()
        for counts in remoteDays.values {
            remoteDailySum.add(counts)
        }

        let remoteTotals = try queryRemoteProviderTotalsSumLocked(db: db, providerId: providerId)
        let remoteSessionSum = try queryRemoteSessionSumLocked(db: db, providerId: providerId)
        let remoteSessionCount = try queryRemoteSessionCountLocked(db: db, providerId: providerId)

        var allTimeCounts = local.allTime
        let remoteAllTime = Self.elementwiseMax(remoteTotals, Self.elementwiseMax(remoteDailySum, remoteSessionSum))
        allTimeCounts.add(remoteAllTime)
        sevenDaysCounts = Self.elementwiseMax(sevenDaysCounts, todayCounts)
        allTimeCounts = Self.elementwiseMax(allTimeCounts, sevenDaysCounts)

        let remoteSessions = try queryRemoteRecentSessionsLocked(db: db, providerId: providerId, limit: 15)
        let mergedSessions = (local.recentSessions + remoteSessions)
            .sorted { $0.lastModified > $1.lastModified }
            .prefix(15)

        let remoteModelsToday = try queryRemoteModelsLocked(db: db, providerId: providerId, windowKey: "today", periodKey: todayKey)
        let remoteModels7d = try queryRemoteModelsLocked(db: db, providerId: providerId, windowKey: "7d", periodKey: todayKey)
        let remoteModelsAll = try queryRemoteModelsLocked(db: db, providerId: providerId, windowKey: "all", periodKey: "all")

        return TokenSummary(
            today: todayCounts,
            last7Days: sevenDaysCounts,
            allTime: allTimeCounts,
            byModelToday: Self.sumModelUsage(local.byModelToday, remoteModelsToday),
            byModel7Days: Self.sumModelUsage(local.byModel7Days, remoteModels7d),
            byModelAllTime: Self.sumModelUsage(local.byModelAllTime, remoteModelsAll),
            daily7Days: daily7Days,
            recentSessions: Array(mergedSessions),
            scannedFiles: local.scannedFiles + remoteSessionCount,
            skippedMalformedLines: local.skippedMalformedLines,
            scanDurationMs: local.scanDurationMs,
            scannedAt: now
        )
    }

    // MARK: - Private Locked Helpers

    private func prepareLocked(db: OpaquePointer, sql: String) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            throw HistoryStoreError.prepareFailed(String(cString: sqlite3_errmsg(db)))
        }
        return stmt
    }

    private func upsertPeerRowLocked(
        db: OpaquePointer,
        deviceId: String,
        deviceName: String,
        endpoint: String,
        lastSyncAt: Double?,
        lastError: String?
    ) throws {
        let sql = """
        INSERT INTO synced_peers (device_id, device_name, endpoint, last_sync_at, last_error)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(device_id) DO UPDATE SET
            device_name = excluded.device_name,
            endpoint = excluded.endpoint,
            last_sync_at = excluded.last_sync_at,
            last_error = excluded.last_error;
        """
        let stmt = try prepareLocked(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_text(stmt, 1, deviceId, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 2, deviceName, -1, sqliteTransient)
        sqlite3_bind_text(stmt, 3, endpoint, -1, sqliteTransient)
        if let lastSyncAt {
            sqlite3_bind_double(stmt, 4, lastSyncAt)
        } else {
            sqlite3_bind_null(stmt, 4)
        }
        if let lastError {
            sqlite3_bind_text(stmt, 5, lastError, -1, sqliteTransient)
        } else {
            sqlite3_bind_null(stmt, 5)
        }
        if sqlite3_step(stmt) != SQLITE_DONE {
            throw HistoryStoreError.stepFailed(String(cString: sqlite3_errmsg(db)))
        }
    }

    private func queryRemoteDailyMapLocked(db: OpaquePointer, providerId: String?) throws -> [String: TokenCounts] {
        let sql = providerId == nil
            ? """
              SELECT day_key, SUM(input_tokens), SUM(cache_read_tokens), SUM(output_tokens), SUM(thinking_tokens), SUM(turns)
              FROM remote_daily_usage
              GROUP BY day_key;
              """
            : """
              SELECT day_key, SUM(input_tokens), SUM(cache_read_tokens), SUM(output_tokens), SUM(thinking_tokens), SUM(turns)
              FROM remote_daily_usage
              WHERE provider_id = ?
              GROUP BY day_key;
              """
        let stmt = try prepareLocked(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        if let providerId {
            sqlite3_bind_text(stmt, 1, providerId, -1, sqliteTransient)
        }
        var map: [String: TokenCounts] = [:]
        while sqlite3_step(stmt) == SQLITE_ROW {
            let key = String(cString: sqlite3_column_text(stmt, 0))
            map[key] = TokenCounts(
                input: sqlite3_column_int64(stmt, 1),
                cacheRead: sqlite3_column_int64(stmt, 2),
                output: sqlite3_column_int64(stmt, 3),
                thinking: sqlite3_column_int64(stmt, 4),
                turns: Int(sqlite3_column_int64(stmt, 5))
            )
        }
        return map
    }

    private func queryRemoteProviderTotalsSumLocked(db: OpaquePointer, providerId: String?) throws -> TokenCounts {
        let sql = providerId == nil
            ? """
              SELECT COALESCE(SUM(all_input), 0), COALESCE(SUM(all_cache_read), 0), COALESCE(SUM(all_output), 0), COALESCE(SUM(all_thinking), 0), COALESCE(SUM(all_turns), 0)
              FROM remote_provider_totals;
              """
            : """
              SELECT COALESCE(SUM(all_input), 0), COALESCE(SUM(all_cache_read), 0), COALESCE(SUM(all_output), 0), COALESCE(SUM(all_thinking), 0), COALESCE(SUM(all_turns), 0)
              FROM remote_provider_totals
              WHERE provider_id = ?;
              """
        let stmt = try prepareLocked(db: db, sql: sql)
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

    private func queryRemoteSessionSumLocked(db: OpaquePointer, providerId: String?) throws -> TokenCounts {
        let sql = providerId == nil
            ? "SELECT COALESCE(SUM(input_tokens), 0), COALESCE(SUM(cache_read_tokens), 0), COALESCE(SUM(output_tokens), 0), COALESCE(SUM(thinking_tokens), 0), COALESCE(SUM(turns), 0) FROM remote_session_usage;"
            : "SELECT COALESCE(SUM(input_tokens), 0), COALESCE(SUM(cache_read_tokens), 0), COALESCE(SUM(output_tokens), 0), COALESCE(SUM(thinking_tokens), 0), COALESCE(SUM(turns), 0) FROM remote_session_usage WHERE provider_id = ?;"
        let stmt = try prepareLocked(db: db, sql: sql)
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

    private func queryRemoteSessionCountLocked(db: OpaquePointer, providerId: String?) throws -> Int {
        let sql = providerId == nil
            ? "SELECT COUNT(*) FROM remote_session_usage;"
            : "SELECT COUNT(*) FROM remote_session_usage WHERE provider_id = ?;"
        let stmt = try prepareLocked(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        if let providerId {
            sqlite3_bind_text(stmt, 1, providerId, -1, sqliteTransient)
        }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private func queryRemoteRecentSessionsLocked(db: OpaquePointer, providerId: String?, limit: Int) throws -> [SessionTokenUsage] {
        let sql = providerId == nil
            ? """
              SELECT r.device_id, COALESCE(p.device_name, r.device_id), r.session_id, r.title, r.last_modified, r.primary_model,
                     r.input_tokens, r.cache_read_tokens, r.output_tokens, r.thinking_tokens, r.turns
              FROM remote_session_usage r
              LEFT JOIN synced_peers p ON p.device_id = r.device_id
              ORDER BY r.last_modified DESC
              LIMIT ?;
              """
            : """
              SELECT r.device_id, COALESCE(p.device_name, r.device_id), r.session_id, r.title, r.last_modified, r.primary_model,
                     r.input_tokens, r.cache_read_tokens, r.output_tokens, r.thinking_tokens, r.turns
              FROM remote_session_usage r
              LEFT JOIN synced_peers p ON p.device_id = r.device_id
              WHERE r.provider_id = ?
              ORDER BY r.last_modified DESC
              LIMIT ?;
              """
        let stmt = try prepareLocked(db: db, sql: sql)
        defer { sqlite3_finalize(stmt) }
        if let providerId {
            sqlite3_bind_text(stmt, 1, providerId, -1, sqliteTransient)
            sqlite3_bind_int(stmt, 2, Int32(limit))
        } else {
            sqlite3_bind_int(stmt, 1, Int32(limit))
        }

        var result: [SessionTokenUsage] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let devId = String(cString: sqlite3_column_text(stmt, 0))
            let devName = String(cString: sqlite3_column_text(stmt, 1))
            let sid = String(cString: sqlite3_column_text(stmt, 2))
            let rawTitle = String(cString: sqlite3_column_text(stmt, 3))
            let lastMod = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 4))
            let primaryModel: String? = sqlite3_column_type(stmt, 5) == SQLITE_NULL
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
                conversationId: "\(devId)::\(sid)",
                title: "[\(devName)] \(rawTitle)",
                lastModified: lastMod,
                counts: counts,
                primaryModel: primaryModel
            ))
        }
        return result
    }

    private func queryRemoteModelsLocked(
        db: OpaquePointer,
        providerId: String?,
        windowKey: String,
        periodKey: String
    ) throws -> [ModelTokenUsage] {
        let sql = providerId == nil
            ? """
              SELECT model, SUM(input_tokens), SUM(cache_read_tokens), SUM(output_tokens), SUM(thinking_tokens), SUM(turns)
              FROM remote_model_usage
              WHERE window_key = ? AND period_key = ?
              GROUP BY model;
              """
            : """
              SELECT model, SUM(input_tokens), SUM(cache_read_tokens), SUM(output_tokens), SUM(thinking_tokens), SUM(turns)
              FROM remote_model_usage
              WHERE provider_id = ? AND window_key = ? AND period_key = ?
              GROUP BY model;
              """
        let stmt = try prepareLocked(db: db, sql: sql)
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

    private static func sumModelUsage(_ lhs: [ModelTokenUsage], _ rhs: [ModelTokenUsage]) -> [ModelTokenUsage] {
        var byModel: [String: TokenCounts] = [:]
        for item in lhs {
            var c = byModel[item.model] ?? TokenCounts()
            c.add(item.counts)
            byModel[item.model] = c
        }
        for item in rhs {
            var c = byModel[item.model] ?? TokenCounts()
            c.add(item.counts)
            byModel[item.model] = c
        }
        return byModel
            .map { ModelTokenUsage(model: $0.key, counts: $0.value) }
            .sorted { $0.counts.total > $1.counts.total }
    }
}
