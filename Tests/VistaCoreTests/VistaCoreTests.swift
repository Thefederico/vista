import Foundation
import SQLite3
import VistaCore

@main
@MainActor
struct VistaTestRunner {
    static var failures = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            print("FAIL \(message)")
            failures += 1
        }
    }

    static func main() async {
        testFormattingBasics()
        testParsePlantedUsage()
        testParseMalformedUsageThrows()
        testStatusBarFormatterModes()
        testScannerPlantedCase()
        testScannerEmptyControl()
        testAgyLocatorMissing()
        testHistoryStoreDeduplicationAndRetention()
        testOpenCodeProviderPlantedAndMissing()
        await testOpenCodeQuotaFromAuthConfig()
        testClaudeCodeProviderAlphaPlantedAndMalformed()
        testProviderScopeMetadata()
        testHistoryStoreCombinedAndExporter()
        testReviewRound1Regressions()
        await testVistaUpdaterModule()
        testMultiDeviceHistoryStoreIdempotencyAndRemoval()
        await testSyncServerAndClientLoopbackAndAuth()
        testTailscaleDiscoveryPlantedAndMissing()
        testSyncPreferencesPersistence()
        testSessionLauncherAndProviderMetadata()

        if failures == 0 {
            print("ALL 20 TEST SUITES PASSED (0 failures)")
            exit(0)
        } else {
            print("\(failures) ASSERTION(S) FAILED")
            exit(1)
        }
    }

    static func testFormattingBasics() {
        expect(VistaFormat.compactTokens(0) == "0", "0 tokens")
        expect(VistaFormat.compactTokens(842) == "842", "842 tokens")
        expect(VistaFormat.compactTokens(12_400) == "12.4K", "12.4K tokens")
        expect(VistaFormat.compactTokens(1_450_000) == "1.4M", "1.4M tokens")
        expect(VistaFormat.compactTokens(1_500_000) == "1.5M", "1.5M tokens")
        expect(VistaFormat.compactTokens(2_340_000_000) == "2.34B", "2.34B tokens")
        expect(VistaFormat.shortModelName("gemini-4-hydrogen-medium") == "G4 Hydrogen Med", "model name")
        expect(VistaFormat.shortModelName("gemini-3.8-flash-high") == "G3.8 Flash High", "flash model name")
        expect(VistaFormat.shortModelName("gemini-4-hydrogen-tiered-xhigh") == "G4 Hydrogen Tiered xHigh", "tiered xhigh model name")

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        expect(VistaFormat.countdown(until: nil, now: now) == "—", "nil countdown")
        expect(VistaFormat.countdown(until: now.addingTimeInterval(-10), now: now) == "Resetting", "past countdown")
        expect(VistaFormat.countdown(until: now.addingTimeInterval(3 * 3600 + 25 * 60), now: now) == "3h 25m", "3h 25m countdown")
        expect(VistaFormat.countdown(until: now.addingTimeInterval(2 * 86400 + 4 * 3600), now: now) == "2d 4h", "2d 4h countdown")
        print("PASS: testFormattingBasics")
    }

    static func testParsePlantedUsage() {
        let json = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "description": "Quota limits",
              "groups": [
                {
                  "name": "Gemini Models",
                  "buckets": [
                    {
                      "id": "gemini-weekly",
                      "name": "Weekly Limit Remaining",
                      "window": "weekly",
                      "remaining_fraction": 0.914,
                      "reset_time": "2026-12-14T13:38:30Z"
                    },
                    {
                      "id": "gemini-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 0.142,
                      "reset_time": "2026-12-09T08:01:29Z"
                    }
                  ]
                },
                {
                  "name": "Claude and GPT models",
                  "buckets": [
                    {
                      "id": "3p-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 1.25
                    }
                  ]
                }
              ]
            }
          }
        }
        """.data(using: .utf8)!

        do {
            let snap = try AgyUsageParser.parse(data: json, fetchedAt: Date(timeIntervalSince1970: 1_700_000_000))
            expect(snap.groups.count == 2, "2 quota groups")
            expect(snap.primaryBucket?.id == "gemini-5h", "primary bucket is gemini-5h")
            expect(snap.primaryBucket?.remainingPercent == 14, "14% remaining")
            expect(snap.lowestFraction == 0.142, "lowest fraction 0.142")

            let claudeBucket = snap.groups[1].buckets[0]
            expect(claudeBucket.clampedFraction == 1.0, "clamped to 1.0")
            expect(claudeBucket.remainingPercent == 100, "100% clamped")
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("PASS: testParsePlantedUsage")
    }

    static func testParseMalformedUsageThrows() {
        let bad = "{not valid json".data(using: .utf8)!
        do {
            _ = try AgyUsageParser.parse(data: bad)
            expect(false, "expected malformed JSON to throw")
        } catch {
            // expected
        }
        print("PASS: testParseMalformedUsageThrows")
    }

    static func testStatusBarFormatterModes() {
        let snap = QuotaSnapshot(groups: [
            QuotaGroup(name: "Gemini", buckets: [
                QuotaBucket(id: "gemini-5h", name: "5h", window: "5h", remainingFraction: 0.92),
                QuotaBucket(id: "gemini-weekly", name: "wk", window: "weekly", remainingFraction: 0.40)
            ]),
            QuotaGroup(name: "Claude", buckets: [
                QuotaBucket(id: "3p-5h", name: "5h", window: "5h", remainingFraction: 0.85)
            ])
        ])

        expect(StatusBarFormatter.selectPrimaryBucket(from: snap, target: .gemini5h)?.id == "gemini-5h", "select gemini-5h")
        expect(StatusBarFormatter.selectPrimaryBucket(from: snap, target: .claude5h)?.id == "3p-5h", "select claude-5h")
        expect(StatusBarFormatter.selectPrimaryBucket(from: snap, target: .lowest)?.id == "gemini-weekly", "select lowest")

        let b = snap.primaryBucket
        expect(StatusBarFormatter.statusTitle(mode: .quotaAndTokens, bucket: b, todayTokens: 1_500_000) == " 92% · 1.5M", "both mode")
        expect(StatusBarFormatter.statusTitle(mode: .quotaOnly, bucket: b, todayTokens: 1_500_000) == " 92%", "quota only")
        expect(StatusBarFormatter.statusTitle(mode: .tokensOnly, bucket: b, todayTokens: 1_500_000) == " 1.5M", "tokens only")
        expect(StatusBarFormatter.statusTitle(mode: .iconOnly, bucket: b, todayTokens: 1_500_000) == "", "icon only")

        let widths: [MenuBarDisplayMode: CGFloat] = [
            .quotaAndTokens: 96,
            .quotaOnly: 54,
            .tokensOnly: 58,
            .iconOnly: 26
        ]
        expect(
            StatusBarFormatter.effectiveDisplayMode(requested: .quotaAndTokens, supportsQuota: true, availableWidth: nil) { widths[$0] ?? 999 } == .quotaAndTokens,
            "unconstrained keeps requested mode"
        )
        expect(
            StatusBarFormatter.effectiveDisplayMode(requested: .quotaAndTokens, supportsQuota: true, availableWidth: 110) { widths[$0] ?? 999 } == .quotaAndTokens,
            "plenty of room keeps quotaAndTokens"
        )
        expect(
            StatusBarFormatter.effectiveDisplayMode(requested: .quotaAndTokens, supportsQuota: true, availableWidth: 72) { widths[$0] ?? 999 } == .quotaOnly,
            "tight notch space steps down quotaAndTokens -> quotaOnly"
        )
        expect(
            StatusBarFormatter.effectiveDisplayMode(requested: .quotaAndTokens, supportsQuota: false, availableWidth: 72) { widths[$0] ?? 999 } == .tokensOnly,
            "tight notch space without quota steps down -> tokensOnly"
        )
        expect(
            StatusBarFormatter.effectiveDisplayMode(requested: .quotaAndTokens, supportsQuota: true, availableWidth: 32) { widths[$0] ?? 999 } == .iconOnly,
            "very tight notch space steps down -> iconOnly"
        )
        expect(
            StatusBarFormatter.effectiveDisplayMode(requested: .quotaAndTokens, supportsQuota: true, availableWidth: 0) { widths[$0] ?? 999 } == .iconOnly,
            "zero width falls back to iconOnly"
        )

        expect(StatusBarFormatter.popoverScrollHeight(forScreenVisibleHeight: 1050) == 560, "large display caps scrollHeight at 560")
        expect(StatusBarFormatter.popoverScrollHeight(forScreenVisibleHeight: 720) == 530, "compact display scales scrollHeight to 530")
        expect(StatusBarFormatter.popoverScrollHeight(forScreenVisibleHeight: 420) == 280, "small display floors scrollHeight at 280")
        print("PASS: testStatusBarFormatterModes")
    }

    static func testScannerPlantedCase() {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("vista-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }

        do {
            let logs1 = root.appendingPathComponent("brain/conv-1/.system_generated/logs", isDirectory: true)
            let logs2 = root.appendingPathComponent("brain/conv-2/.system_generated/logs", isDirectory: true)
            try fm.createDirectory(at: logs1, withIntermediateDirectories: true)
            try fm.createDirectory(at: logs2, withIntermediateDirectories: true)

            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(secondsFromGMT: 0)!
            let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 18, minute: 0, second: 0))!

            let transcript1 = """
            {"type":"USER_INPUT","created_at":"2026-12-08T12:00:00Z","content":"hi"}
            {"type":"PLANNER_RESPONSE","created_at":"2026-12-08T12:01:00Z","model":"gemini-4-hydrogen-medium","input_tokens":1000,"cache_read_tokens":500,"output_tokens":200,"thinking_tokens":100}
            {"type":"PLANNER_RESPONSE","created_at":"2026-12-05T10:00:00Z","model":"gemini-4-neon-high","input_tokens":2000,"cache_read_tokens":0,"output_tokens":300}
            {"type":"PLANNER_RESPONSE","broken json line
            """
            let transcript2 = """
            {"type":"PLANNER_RESPONSE","created_at":"2026-11-10T10:00:00-05:00","model":"gemini-4-carbon-low","input_tokens":5000,"cache_read_tokens":1000,"output_tokens":400}
            """

            try transcript1.write(to: logs1.appendingPathComponent("transcript.jsonl"), atomically: true, encoding: .utf8)
            try transcript2.write(to: logs2.appendingPathComponent("transcript.jsonl"), atomically: true, encoding: .utf8)

            let dbPath = root.appendingPathComponent("conversation_summaries.db").path
            var db: OpaquePointer?
            expect(sqlite3_open(dbPath, &db) == SQLITE_OK, "sqlite open")
            expect(sqlite3_exec(db, "CREATE TABLE conversation_summaries (conversation_id TEXT PRIMARY KEY, title TEXT);", nil, nil, nil) == SQLITE_OK, "sqlite create")
            expect(sqlite3_exec(db, "INSERT INTO conversation_summaries (conversation_id, title) VALUES ('conv-1', 'Planted Session Alpha');", nil, nil, nil) == SQLITE_OK, "sqlite insert")
            sqlite3_close(db)

            let scanner = TranscriptScanner()
            let summary = scanner.scan(antigravityCLIDir: root, now: now, calendar: cal)

            expect(summary.scannedFiles == 2, "2 files scanned")
            expect(summary.skippedMalformedLines == 1, "1 malformed line skipped")
            expect(summary.today.total == 1800, "today total 1800")
            expect(summary.today.turns == 1, "today turns 1")
            expect(summary.last7Days.total == 4100, "7d total 4100")
            expect(summary.last7Days.turns == 2, "7d turns 2")
            expect(summary.allTime.total == 10500, "allTime total 10500")
            expect(summary.allTime.turns == 3, "allTime turns 3")
            expect(summary.today.total <= summary.last7Days.total, "today <= 7d")
            expect(summary.last7Days.total <= summary.allTime.total, "7d <= allTime")

            let conv1 = summary.recentSessions.first(where: { $0.conversationId == "conv-1" })
            expect(conv1?.title == "Planted Session Alpha", "SQLite title joined")
            expect(conv1?.counts.total == 4100, "conv-1 total 4100")
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("PASS: testScannerPlantedCase")
    }

    static func testScannerEmptyControl() {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("vista-empty-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: root) }
        do {
            try fm.createDirectory(at: root.appendingPathComponent("brain"), withIntermediateDirectories: true)
            let scanner = TranscriptScanner()
            let summary = scanner.scan(antigravityCLIDir: root)
            expect(summary.scannedFiles == 0, "0 files")
            expect(summary.allTime.total == 0, "0 tokens")
            expect(summary.recentSessions.isEmpty, "no sessions")
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("PASS: testScannerEmptyControl")
    }

    static func testAgyLocatorMissing() {
        let emptyHome = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let resolved = AgyLocator.resolveAgyPath(environmentPATH: "/nonexistent/bin", homeDirectory: emptyHome)
        expect(resolved == nil, "missing agy returns nil")
        print("PASS: testAgyLocatorMissing")
    }

    static func testHistoryStoreDeduplicationAndRetention() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("vista-hist-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("vista-history.db")

        do {
            let store = try HistoryStore(databaseURL: dbURL)
            let cal = Calendar.current
            let now = Date()
            let startToday = cal.startOfDay(for: now)

            let counts = TokenCounts(input: 1000, cacheRead: 200, output: 300, thinking: 50, turns: 2)
            let summary = TokenSummary(
                today: counts,
                last7Days: counts,
                allTime: counts,
                byModelToday: [ModelTokenUsage(model: "gemini-4-hydrogen", counts: counts)],
                byModel7Days: [ModelTokenUsage(model: "gemini-4-hydrogen", counts: counts)],
                byModelAllTime: [ModelTokenUsage(model: "gemini-4-hydrogen", counts: counts)],
                daily7Days: [DailyTokenPoint(dayStart: startToday, label: "Today", counts: counts)],
                recentSessions: [SessionTokenUsage(conversationId: "s-1", title: "Session 1", lastModified: now, counts: counts, primaryModel: "gemini-4-hydrogen")],
                scannedFiles: 1,
                skippedMalformedLines: 0,
                scanDurationMs: 1.0,
                scannedAt: now
            )

            // Sync twice — must NOT double-count
            try store.syncTokenSummary(summary, providerId: ProviderID.antigravity.rawValue, now: now)
            try store.syncTokenSummary(summary, providerId: ProviderID.antigravity.rawValue, now: now)

            // Sync an empty summary (simulating deleted source files) — history must persist!
            try store.syncTokenSummary(.empty, providerId: ProviderID.antigravity.rawValue, now: now)

            let loaded = try store.loadTokenSummary(providerId: ProviderID.antigravity.rawValue, now: now)
            expect(loaded.today.total == 1550, "no double count and retained after empty sync (today=1550)")
            expect(loaded.last7Days.total == 1550, "retained 7d=1550")
            expect(loaded.allTime.total == 1550, "retained allTime=1550")
            expect(loaded.today.total <= loaded.last7Days.total, "today <= last7Days")
            expect(loaded.last7Days.total <= loaded.allTime.total, "last7Days <= allTime")
            expect(loaded.recentSessions.first?.conversationId == "s-1", "session persisted")

            // Quota snapshot recording & retrieval
            let snap1 = QuotaSnapshot(groups: [
                QuotaGroup(name: "Gemini Models", buckets: [
                    QuotaBucket(id: "gemini-5h", name: "Five Hour Limit", window: "5h", remainingFraction: 0.85, resetTime: now.addingTimeInterval(3600))
                ])
            ], fetchedAt: now.addingTimeInterval(-60))
            let snap2 = QuotaSnapshot(groups: [
                QuotaGroup(name: "Gemini Models", buckets: [
                    QuotaBucket(id: "gemini-5h", name: "Five Hour Limit", window: "5h", remainingFraction: 0.72, resetTime: now.addingTimeInterval(3540))
                ])
            ], fetchedAt: now)
            try store.recordQuotaSnapshot(snap1, providerId: ProviderID.antigravity.rawValue)
            try store.recordQuotaSnapshot(snap2, providerId: ProviderID.antigravity.rawValue)

            let latest = try store.loadLatestQuotaSnapshot(providerId: ProviderID.antigravity.rawValue)
            expect(latest?.primaryBucket?.remainingPercent == 72, "latest quota snapshot is 72%")
            let history = try store.loadQuotaHistory(providerId: ProviderID.antigravity.rawValue, limit: 10)
            expect(history.count == 2, "2 quota history points recorded")
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("PASS: testHistoryStoreDeduplicationAndRetention")
    }

    static func testOpenCodeProviderPlantedAndMissing() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("vista-oc-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }

        // Control: missing DB
        let missingURL = dir.appendingPathComponent("missing.db")
        let missingAuth = dir.appendingPathComponent("missing-auth.json")
        let missingConfig = dir.appendingPathComponent("missing-config.json")
        let missingProvider = OpenCodeProvider(
            databaseURL: missingURL,
            authURL: missingAuth,
            configURL: missingConfig,
            manualKeyProvider: { nil }
        )
        expect(!missingProvider.capabilities.supportsQuota, "OpenCode supportsQuota is false")
        expect(!missingProvider.capabilities.isAlpha, "OpenCode isAlpha is false")
        if case .success(let emptySum) = missingProvider.scanTokens(now: Date()) {
            expect(emptySum.allTime.total == 0, "missing DB returns 0 tokens")
        } else {
            expect(false, "missing DB should succeed with empty summary")
        }

        // Planted SQLite DB
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let dbURL = dir.appendingPathComponent("opencode.db")
            var db: OpaquePointer?
            expect(sqlite3_open(dbURL.path, &db) == SQLITE_OK, "open temp opencode.db")
            defer { if let db { sqlite3_close(db) } }

            let createSQL = """
            CREATE TABLE session (
                id TEXT PRIMARY KEY,
                title TEXT NOT NULL,
                model TEXT,
                tokens_input INTEGER DEFAULT 0,
                tokens_output INTEGER DEFAULT 0,
                tokens_reasoning INTEGER DEFAULT 0,
                tokens_cache_read INTEGER DEFAULT 0,
                time_updated INTEGER NOT NULL
            );
            CREATE TABLE session_v2 (
                id TEXT PRIMARY KEY,
                title TEXT,
                model TEXT,
                tokens_input INTEGER DEFAULT 0,
                tokens_output INTEGER DEFAULT 0,
                tokens_reasoning INTEGER DEFAULT 0,
                tokens_cache_read INTEGER DEFAULT 0,
                time_updated INTEGER NOT NULL
            );
            CREATE TABLE message (
                id TEXT PRIMARY KEY,
                session_id TEXT NOT NULL,
                time_created INTEGER NOT NULL,
                data TEXT NOT NULL
            );
            """
            expect(sqlite3_exec(db, createSQL, nil, nil, nil) == SQLITE_OK, "create opencode tables")

            let now = Date()
            let nowMs = Int64(now.timeIntervalSince1970 * 1000)
            let oldMs = Int64(now.addingTimeInterval(-10 * 86400).timeIntervalSince1970 * 1000)
            let msg1 = #"{"role":"assistant","modelID":"qwen3.5_9b","tokens":{"input":400,"output":150,"reasoning":50,"cache":{"read":100,"write":0}},"time":{"created":\#(nowMs)}}"#
            let msg2 = #"{"role":"assistant","modelID":"qwen3.5_9b","tokens":{"input":1000,"output":200,"reasoning":0,"cache":{"read":0,"write":0}},"time":{"created":\#(oldMs)}}"#

            let insertSQL = """
            INSERT INTO session (id, title, model, time_updated) VALUES ('oc-s1', 'OpenCode Audit', 'qwen3.5_9b', \(nowMs));
            INSERT INTO session_v2 (id, title, model, tokens_input, tokens_output, tokens_reasoning, tokens_cache_read, time_updated)
                VALUES ('oc-v2-1', 'OpenCode V2 Session', '{"id":"glm-4.7"}', 300, 100, 20, 80, \(nowMs));
            INSERT INTO message (id, session_id, time_created, data) VALUES ('m1', 'oc-s1', \(nowMs), '\(msg1)');
            INSERT INTO message (id, session_id, time_created, data) VALUES ('m2', 'oc-s1', \(oldMs), '\(msg2)');
            """
            expect(sqlite3_exec(db, insertSQL, nil, nil, nil) == SQLITE_OK, "insert opencode rows")
            sqlite3_close(db)

            let provider = OpenCodeProvider(databaseURL: dbURL)
            if case .success(let sum) = provider.scanTokens(now: now) {
                expect(sum.today.total == 1200, "opencode today=1200 (700 msg + 500 session_v2)")
                expect(sum.today.thinking == 70, "opencode reasoning mapped to thinking=70")
                expect(sum.allTime.total == 2400, "opencode allTime=2400")
                expect(sum.recentSessions.contains(where: { $0.title == "OpenCode Audit" }), "opencode session title joined")
                expect(sum.recentSessions.contains(where: { $0.title == "OpenCode V2 Session" && $0.primaryModel == "glm-4.7" }), "opencode session_v2 joined")
            } else {
                expect(false, "planted opencode scan failed")
            }
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("PASS: testOpenCodeProviderPlantedAndMissing")
    }

    static func testOpenCodeQuotaFromAuthConfig() async {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("vista-oc-quota-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }

        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let dbURL = dir.appendingPathComponent("opencode.db")
            let authURL = dir.appendingPathComponent("auth.json")
            let configURL = dir.appendingPathComponent("opencode.json")

            // 1. Key in auth.json ("opencode-go")
            let authJSON = #"{"opencode-go":{"type":"api","key":"sk-go-test-123"}}"#
            try authJSON.write(to: authURL, atomically: true, encoding: .utf8)

            let sampleUsage = """
            {
              "usage": {
                "rolling": { "status": "active", "percent": 25.0, "resetsAt": "2026-12-13T23:15:00Z" },
                "weekly": { "status": "active", "percent": 40.0, "resetsAt": "2026-12-14T00:00:00Z" },
                "monthly": { "status": "active", "percent": 10.0, "resetsAt": "2027-01-01T00:00:00Z" }
              }
            }
            """.data(using: .utf8)!

            let provider = OpenCodeProvider(
                databaseURL: dbURL,
                authURL: authURL,
                configURL: configURL,
                manualKeyProvider: { nil },
                quotaFetcher: { key in
                    await MainActor.run {
                        expect(key == "sk-go-test-123", "resolved key from auth.json")
                    }
                    return sampleUsage
                }
            )
            expect(provider.capabilities.supportsQuota, "OpenCode supportsQuota is true when auth.json has key")
            if let res = await provider.fetchQuota(), case .success(let snap) = res {
                expect(snap.groups.count == 1 && snap.groups[0].name == "OpenCode Go", "OpenCode Go group parsed")
                expect(snap.groups[0].buckets.count == 3, "3 OpenCode quota buckets parsed")
                expect(snap.groups[0].buckets[0].id == "opencode-5h" && snap.groups[0].buckets[0].remainingPercent == 75, "rolling remaining=75%")
                expect(snap.groups[0].buckets[1].id == "opencode-weekly" && snap.groups[0].buckets[1].remainingPercent == 60, "weekly remaining=60%")
                expect(snap.groups[0].buckets[2].id == "opencode-monthly" && snap.groups[0].buckets[2].remainingPercent == 90, "monthly remaining=90%")
            } else {
                expect(false, "fetchQuota should succeed with planted usage")
            }

            // 2. Manual token overrides auth.json and reports .manual source
            let manualProvider = OpenCodeProvider(
                databaseURL: dbURL,
                authURL: authURL,
                configURL: configURL,
                manualKeyProvider: { "  sk-manual-999  " }
            )
            let manualResolved = manualProvider.resolveAPIKeyWithSource(environment: [:])
            expect(manualResolved?.key == "sk-manual-999" && manualResolved?.source == .manual, "manual key overrides auth.json")
            expect(manualProvider.capabilities.supportsQuota, "manual key enables quota")

            // 3. Fallback to opencode.json when auth.json is absent
            try fm.removeItem(at: authURL)
            let configJSON = #"{"provider":{"opencode":{"options":{"apiKey":"sk-cfg-456"}}}}"#
            try configJSON.write(to: configURL, atomically: true, encoding: .utf8)
            let cfgProvider = OpenCodeProvider(databaseURL: dbURL, authURL: authURL, configURL: configURL, manualKeyProvider: { nil })
            let cfgResolved = cfgProvider.resolveAPIKeyWithSource(environment: [:])
            expect(cfgResolved?.key == "sk-cfg-456" && cfgResolved?.source == .configFile, "resolved key from opencode.json")

            // 4. No key configured -> returns nil
            try fm.removeItem(at: configURL)
            let noKeyProvider = OpenCodeProvider(databaseURL: dbURL, authURL: authURL, configURL: configURL, manualKeyProvider: { nil })
            expect(noKeyProvider.resolveAPIKey(environment: [:]) == nil, "nil key when no auth or config")
            let nilQuota = await noKeyProvider.fetchQuota()
            expect(nilQuota == nil, "fetchQuota returns nil when no key configured")

            // 5. VistaPreferences persists opencodeApiKey
            let suiteName = "vista-test-\(UUID().uuidString)"
            if let suiteDefaults = UserDefaults(suiteName: suiteName) {
                let prefs = VistaPreferences(defaults: suiteDefaults)
                prefs.opencodeApiKey = "sk-saved-777"
                let reloaded = VistaPreferences(defaults: suiteDefaults)
                expect(reloaded.opencodeApiKey == "sk-saved-777", "VistaPreferences persists opencodeApiKey")
                suiteDefaults.removePersistentDomain(forName: suiteName)
            }
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("PASS: testOpenCodeQuotaFromAuthConfig")
    }

    static func testClaudeCodeProviderAlphaPlantedAndMalformed() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("vista-cc-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }

        let provider = ClaudeCodeProvider(rootDirectory: dir)
        expect(provider.capabilities.isAlpha, "ClaudeCode isAlpha is true")
        expect(!provider.capabilities.supportsQuota, "ClaudeCode supportsQuota is false")

        do {
            let projDir = dir.appendingPathComponent("projects/demo-repo", isDirectory: true)
            try fm.createDirectory(at: projDir, withIntermediateDirectories: true)

            let now = Date()
            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            let nowStr = iso.string(from: now)

            let historyLine = #"{"display":"Fix auth middleware","timestamp":1700000000000,"sessionId":"cc-sess-1"}"#
            try historyLine.write(to: dir.appendingPathComponent("history.jsonl"), atomically: true, encoding: .utf8)

            let jsonl = """
            {"type":"assistant","timestamp":"\(nowStr)","sessionId":"cc-sess-1","message":{"model":"claude-sonnet-4","usage":{"input_tokens":500,"cache_read_input_tokens":200,"output_tokens":100}}}
            {broken json line
            """
            try jsonl.write(to: projDir.appendingPathComponent("cc-sess-1.jsonl"), atomically: true, encoding: .utf8)

            if case .success(let sum) = provider.scanTokens(now: now) {
                expect(sum.today.total == 800, "claude today=800")
                expect(sum.allTime.total == 800, "claude allTime=800")
                expect(sum.skippedMalformedLines == 1, "claude skipped 1 malformed line")
                expect(sum.recentSessions.first?.title == "Fix auth middleware", "claude history title joined")
            } else {
                expect(false, "claude planted scan failed")
            }
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("PASS: testClaudeCodeProviderAlphaPlantedAndMalformed")
    }

    static func testProviderScopeMetadata() {
        expect(!ProviderScope.antigravity.isAlpha, "AGY not alpha")
        expect(!ProviderScope.opencode.isAlpha, "OpenCode not alpha")
        expect(ProviderScope.claudeCode.isAlpha, "ClaudeCode is alpha")
        expect(ProviderScope.all.providerId == nil, "ALL scope has nil providerId")
        print("PASS: testProviderScopeMetadata")
    }

    static func testHistoryStoreCombinedAndExporter() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("vista-exp-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }
        let dbURL = dir.appendingPathComponent("vista-history.db")

        do {
            let store = try HistoryStore(databaseURL: dbURL)
            let now = Date()
            let startToday = Calendar.current.startOfDay(for: now)
            let c1 = TokenCounts(input: 500, cacheRead: 100, output: 100, turns: 1)
            let c2 = TokenCounts(input: 300, cacheRead: 50, output: 50, turns: 1)

            let s1 = TokenSummary(
                today: c1, last7Days: c1, allTime: c1,
                byModelToday: [ModelTokenUsage(model: "m-agy", counts: c1)],
                byModel7Days: [ModelTokenUsage(model: "m-agy", counts: c1)],
                byModelAllTime: [ModelTokenUsage(model: "m-agy", counts: c1)],
                daily7Days: [DailyTokenPoint(dayStart: startToday, label: "Today", counts: c1)],
                recentSessions: [SessionTokenUsage(conversationId: "s1", title: "AGY", lastModified: now, counts: c1, primaryModel: "m-agy")],
                scannedFiles: 1, skippedMalformedLines: 0, scanDurationMs: 1, scannedAt: now
            )
            let s2 = TokenSummary(
                today: c2, last7Days: c2, allTime: c2,
                byModelToday: [ModelTokenUsage(model: "m-oc", counts: c2)],
                byModel7Days: [ModelTokenUsage(model: "m-oc", counts: c2)],
                byModelAllTime: [ModelTokenUsage(model: "m-oc", counts: c2)],
                daily7Days: [DailyTokenPoint(dayStart: startToday, label: "Today", counts: c2)],
                recentSessions: [SessionTokenUsage(conversationId: "s2", title: "OC", lastModified: now, counts: c2, primaryModel: "m-oc")],
                scannedFiles: 1, skippedMalformedLines: 0, scanDurationMs: 1, scannedAt: now
            )
            try store.syncTokenSummary(s1, providerId: ProviderID.antigravity.rawValue, now: now)
            try store.syncTokenSummary(s2, providerId: ProviderID.opencode.rawValue, now: now)

            let combined = try store.loadTokenSummary(providerId: nil, now: now)
            expect(combined.today.total == 1100, "combined today = 700 + 400 = 1100")
            expect(combined.scannedFiles == 2, "combined scannedFiles = 2")

            // Day rollover: tomorrow's byModelToday must be empty (no stale today model leak)
            let tomorrow = now.addingTimeInterval(86400)
            let tomorrowCombined = try store.loadTokenSummary(providerId: nil, now: tomorrow)
            expect(tomorrowCombined.byModelToday.isEmpty, "day rollover clears byModelToday")

            // Bucket-filtered quota history
            let q = QuotaSnapshot(groups: [
                QuotaGroup(name: "G", buckets: [
                    QuotaBucket(id: "gemini-5h", name: "5h", window: "5h", remainingFraction: 0.9),
                    QuotaBucket(id: "gemini-weekly", name: "wk", window: "weekly", remainingFraction: 0.8)
                ])
            ], fetchedAt: now)
            try store.recordQuotaSnapshot(q, providerId: ProviderID.antigravity.rawValue)
            let filtered = try store.loadQuotaHistory(providerId: ProviderID.antigravity.rawValue, bucketId: "gemini-5h", limit: 10)
            expect(filtered.count == 1 && filtered[0].bucketId == "gemini-5h", "bucketId filter works")

            let jsonData = try HistoryExporter.exportJSON(store: store, now: now)
            let jsonStr = String(data: jsonData, encoding: .utf8) ?? ""
            expect(jsonStr.contains("m-agy") && jsonStr.contains("m-oc"), "exporter includes all providers")
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("PASS: testHistoryStoreCombinedAndExporter")
    }

    static func testReviewRound1Regressions() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("vista-r1-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }

        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let dbURL = dir.appendingPathComponent("history.db")
            let store = try HistoryStore(databaseURL: dbURL)
            let cal = Calendar.current
            let day1 = cal.startOfDay(for: Date(timeIntervalSince1970: 1_765_000_000))
            let day2 = cal.date(byAdding: .day, value: 1, to: day1)!
            let day11 = cal.date(byAdding: .day, value: 10, to: day1)!

            // F1 + F2: Rotation allTime accumulation & 7d model retention across day rollover
            let cDay1 = TokenCounts(input: 1_000_000, cacheRead: 200_000, output: 100_000, turns: 5)
            let sDay1 = TokenSummary(
                today: cDay1, last7Days: cDay1, allTime: cDay1,
                byModelToday: [ModelTokenUsage(model: "m-day1", counts: cDay1)],
                byModel7Days: [ModelTokenUsage(model: "m-day1", counts: cDay1)],
                byModelAllTime: [ModelTokenUsage(model: "m-day1", counts: cDay1)],
                daily7Days: [DailyTokenPoint(dayStart: day1, label: "D1", counts: cDay1)],
                recentSessions: [SessionTokenUsage(conversationId: "s-d1", title: "Day1", lastModified: day1, counts: cDay1, primaryModel: "m-day1")],
                scannedFiles: 1, skippedMalformedLines: 0, scanDurationMs: 1, scannedAt: day1
            )
            try store.syncTokenSummary(sDay1, providerId: ProviderID.antigravity.rawValue, now: day1)

            // Day 2 rollover with empty scan: byModel7Days must retain m-day1
            let loadedDay2 = try store.loadTokenSummary(providerId: ProviderID.antigravity.rawValue, now: day2)
            expect(loadedDay2.byModel7Days.first?.model == "m-day1", "F2: byModel7Days retained on day rollover")
            expect(loadedDay2.byModel7Days.first?.counts.total == 1_300_000, "F2: byModel7Days total retained")

            // Day 11 after Day 1 rotated out: allTime must equal Day1(1.3M) + Day11(0.5M) = 1.8M
            let cDay11 = TokenCounts(input: 400_000, cacheRead: 50_000, output: 50_000, turns: 2)
            let sDay11 = TokenSummary(
                today: cDay11, last7Days: cDay11, allTime: cDay11,
                byModelToday: [ModelTokenUsage(model: "m-day11", counts: cDay11)],
                byModel7Days: [ModelTokenUsage(model: "m-day11", counts: cDay11)],
                byModelAllTime: [ModelTokenUsage(model: "m-day11", counts: cDay11)],
                daily7Days: [DailyTokenPoint(dayStart: day11, label: "D11", counts: cDay11)],
                recentSessions: [SessionTokenUsage(conversationId: "s-d11", title: "Day11", lastModified: day11, counts: cDay11, primaryModel: "m-day11")],
                scannedFiles: 1, skippedMalformedLines: 0, scanDurationMs: 1, scannedAt: day11
            )
            try store.syncTokenSummary(sDay11, providerId: ProviderID.antigravity.rawValue, now: day11)
            let loadedDay11 = try store.loadTokenSummary(providerId: ProviderID.antigravity.rawValue, now: day11)
            expect(loadedDay11.allTime.total == 1_800_000, "F1: allTime accumulates rotated days (1.8M)")
            expect(loadedDay11.byModelAllTime.count == 2, "F1: byModelAllTime retains both rotated and current models")

            // F8: Equal fetchedAt deduplication & unchanged consecutive quota snapshot skip
            let qSame = QuotaSnapshot(groups: [
                QuotaGroup(name: "G", buckets: [QuotaBucket(id: "gemini-5h", name: "5h", window: "5h", remainingFraction: 0.5)])
            ], fetchedAt: day1)
            try store.recordQuotaSnapshot(qSame, providerId: ProviderID.antigravity.rawValue)
            try store.recordQuotaSnapshot(qSame, providerId: ProviderID.antigravity.rawValue)
            let latestQ = try store.loadLatestQuotaSnapshot(providerId: ProviderID.antigravity.rawValue)
            expect(latestQ?.groups.first?.buckets.count == 1, "F8: no duplicate buckets on equal fetchedAt")
            let qHist = try store.loadQuotaHistory(providerId: ProviderID.antigravity.rawValue, bucketId: "gemini-5h", limit: 10)
            expect(qHist.count == 1, "F8: unchanged consecutive quota snapshot skipped")

            // F3 + F5: OpenCode standard session schema (no tokens_* columns) + cache.write
            let ocDB = dir.appendingPathComponent("oc-std.db")
            var rawDB: OpaquePointer?
            expect(sqlite3_open(ocDB.path, &rawDB) == SQLITE_OK, "open oc-std.db")
            if let rawDB {
                let schema = """
                CREATE TABLE session (id TEXT PRIMARY KEY, project_id TEXT, title TEXT, time_created INTEGER, time_updated INTEGER);
                CREATE TABLE message (id TEXT PRIMARY KEY, session_id TEXT, time_created INTEGER, data TEXT);
                INSERT INTO session VALUES ('ses_1', 'p1', 'Standard OpenCode Title', 1765000000000, 1765000000000);
                INSERT INTO message VALUES ('m1', 'ses_1', 1765000000000, '{"role":"assistant","modelID":"qwen3.5","tokens":{"input":100,"output":50,"reasoning":25,"cache":{"read":200,"write":500}}}');
                """
                sqlite3_exec(rawDB, schema, nil, nil, nil)
                sqlite3_close(rawDB)
            }
            let ocRes = OpenCodeProvider(databaseURL: ocDB).scanTokens(now: day1)
            if case .success(let ocSum) = ocRes {
                expect(ocSum.recentSessions.first?.title == "Standard OpenCode Title", "F3: standard session title parsed")
                expect(ocSum.allTime.input == 600, "F5: cache.write included in input (100+500)")
                expect(ocSum.allTime.total == 875, "F5: total includes cache.write (875)")
            } else {
                expect(false, "OpenCode scan failed")
            }

            // F4: Claude Code subagent sessionId aggregation (no duplicate conversationIds)
            let ccRoot = dir.appendingPathComponent("claude", isDirectory: true)
            let ccSessDir = ccRoot.appendingPathComponent("projects/proj-a/sess-abc/subagents", isDirectory: true)
            try fm.createDirectory(at: ccSessDir, withIntermediateDirectories: true)
            let mainLine = #"{"sessionId":"sess-abc","timestamp":"2026-12-09T10:00:00Z","message":{"model":"claude-sonnet-4","usage":{"input_tokens":100,"output_tokens":50}}}"#
            let subLine = #"{"sessionId":"sess-abc","timestamp":"2026-12-09T10:05:00Z","message":{"model":"claude-sonnet-4","usage":{"input_tokens":200,"output_tokens":100}}}"#
            try mainLine.write(to: ccRoot.appendingPathComponent("projects/proj-a/sess-abc.jsonl"), atomically: true, encoding: .utf8)
            try subLine.write(to: ccSessDir.appendingPathComponent("agent-1.jsonl"), atomically: true, encoding: .utf8)

            let ccRes = ClaudeCodeProvider(rootDirectory: ccRoot).scanTokens(now: day1)
            if case .success(let ccSum) = ccRes {
                expect(ccSum.recentSessions.count == 1, "F4: main + subagent merged into 1 session")
                expect(ccSum.recentSessions.first?.counts.total == 450, "F4: merged session total = 450")
                expect(ccSum.recentSessions.first?.title == "proj-a", "F4: fallback title skips 'subagents'")
            } else {
                expect(false, "ClaudeCode scan failed")
            }
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("PASS: testReviewRound1Regressions")
    }

    static func testSessionLauncherAndProviderMetadata() {
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory.appendingPathComponent("vista-session-launcher-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmpDir) }

        do {
            try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)

            let claudeSession = SessionTokenUsage(
                conversationId: "cc-abc'123",
                title: "Claude session",
                lastModified: Date(),
                counts: TokenCounts(input: 100, output: 50, turns: 1),
                primaryModel: "claude-sonnet-4",
                providerId: .claudeCode,
                workingDirectory: tmpDir.path
            )
            let claudePlan = SessionLauncher.launchPlan(for: claudeSession, fileManager: fm)
            expect(claudePlan != nil, "Claude session has launch plan")
            expect(claudePlan?.command == "claude --resume 'cc-abc'\\''123'", "Claude command escapes single quotes")
            expect(claudePlan?.workingDirectory == tmpDir.path, "Claude workingDirectory preserved when existing")
            expect(claudePlan?.scriptContents.contains("cd '\(tmpDir.path)'\nexec claude --resume") == true, "Claude script cds and execs")

            let opencodeSession = SessionTokenUsage(
                conversationId: "ses_oc_42",
                title: "OpenCode session",
                lastModified: Date(),
                counts: TokenCounts(input: 100, output: 50, turns: 1),
                primaryModel: "qwen3.5",
                providerId: .opencode,
                workingDirectory: "/nonexistent/vista/path"
            )
            let opencodePlan = SessionLauncher.launchPlan(for: opencodeSession, fileManager: fm)
            expect(opencodePlan?.command == "opencode -s 'ses_oc_42'", "OpenCode command uses -s")
            expect(opencodePlan?.workingDirectory == nil, "Nonexistent working directory is omitted")

            let agySession = SessionTokenUsage(
                conversationId: "agy-uuid-99",
                title: "Antigravity session",
                lastModified: Date(),
                counts: TokenCounts(input: 100, output: 50, turns: 1),
                primaryModel: "gemini-4-hydrogen",
                providerId: .antigravity
            )
            let agyPlan = SessionLauncher.launchPlan(for: agySession, fileManager: fm)
            expect(agyPlan?.command == "agy --resume 'agy-uuid-99'", "Antigravity command uses agy --resume")

            let remoteSession = SessionTokenUsage(
                conversationId: "mini::ses_1",
                title: "[Mini] Remote",
                lastModified: Date(),
                counts: TokenCounts(input: 10, output: 10, turns: 1),
                primaryModel: "claude-sonnet-4",
                providerId: .claudeCode
            )
            expect(SessionLauncher.launchPlan(for: remoteSession, fileManager: fm) == nil, "Remote session cannot launch locally")
            expect(!SessionLauncher.canOpen(remoteSession), "canOpen false for remote session")
            expect(SessionLauncher.resumeCommand(for: remoteSession, fileManager: fm) == nil, "resumeCommand nil for remote session")

            let noProviderSession = SessionTokenUsage(
                conversationId: "ses_no_provider",
                title: "No provider",
                lastModified: Date(),
                counts: TokenCounts(input: 10, output: 10, turns: 1),
                primaryModel: nil,
                providerId: nil
            )
            expect(SessionLauncher.resumeCommand(for: noProviderSession, fileManager: fm) == nil, "resumeCommand nil when providerId missing")

            let blankIdSession = SessionTokenUsage(
                conversationId: "   ",
                title: "Blank ID",
                lastModified: Date(),
                counts: TokenCounts(input: 10, output: 10, turns: 1),
                primaryModel: nil,
                providerId: .claudeCode
            )
            expect(SessionLauncher.resumeCommand(for: blankIdSession, fileManager: fm) == nil, "resumeCommand nil for blank conversationId")

            expect(
                SessionLauncher.resumeCommand(for: claudeSession, fileManager: fm)
                    == "cd '\(tmpDir.path)' && claude --resume 'cc-abc'\\''123'",
                "resumeCommand includes cd && command when workingDirectory exists"
            )
            expect(
                SessionLauncher.resumeCommand(for: opencodeSession, fileManager: fm)
                    == "opencode -s 'ses_oc_42'",
                "resumeCommand omits cd when workingDirectory does not exist"
            )
            expect(
                SessionLauncher.resumeCommand(for: agySession, fileManager: fm)
                    == "agy --resume 'agy-uuid-99'",
                "resumeCommand omits cd when workingDirectory is nil"
            )

            let specialDir = tmpDir.appendingPathComponent("dir with spaces & 'quotes'", isDirectory: true)
            try fm.createDirectory(at: specialDir, withIntermediateDirectories: true)
            let specialSession = SessionTokenUsage(
                conversationId: "id with $special 'chars'",
                title: "Special chars",
                lastModified: Date(),
                counts: TokenCounts(input: 10, output: 10, turns: 1),
                primaryModel: "claude-sonnet-4",
                providerId: .claudeCode,
                workingDirectory: specialDir.path
            )
            expect(
                SessionLauncher.resumeCommand(for: specialSession, fileManager: fm)
                    == "cd '\(specialDir.path.replacingOccurrences(of: "'", with: "'\\''"))' && claude --resume 'id with $special '\\''chars'\\'''",
                "resumeCommand shell-quotes special characters in directory and session ID"
            )

            let scriptURL = try SessionLauncher.createLaunchScript(for: claudePlan!, directory: tmpDir, fileManager: fm)
            expect(scriptURL.pathExtension == "command", "Launch script uses .command extension")
            let attrs = try fm.attributesOfItem(atPath: scriptURL.path)
            let perms = (attrs[.posixPermissions] as? NSNumber)?.intValue ?? 0
            expect((perms & 0o111) != 0, "Launch script is executable")

            // Verify HistoryStore persists providerId and workingDirectory
            let dbURL = tmpDir.appendingPathComponent("history.sqlite")
            let store = try HistoryStore(databaseURL: dbURL)
            let summary = TokenSummary(
                today: claudeSession.counts,
                last7Days: claudeSession.counts,
                allTime: claudeSession.counts,
                byModelToday: [],
                byModel7Days: [],
                byModelAllTime: [],
                daily7Days: [],
                recentSessions: [claudeSession],
                scannedFiles: 1,
                skippedMalformedLines: 0,
                scanDurationMs: 1,
                scannedAt: Date()
            )
            try store.syncTokenSummary(summary, providerId: ProviderID.claudeCode.rawValue, now: Date())
            let loaded = try store.loadTokenSummary(providerId: ProviderID.claudeCode.rawValue, now: Date())
            expect(loaded.recentSessions.first?.providerId == .claudeCode, "HistoryStore restores providerId")
            expect(loaded.recentSessions.first?.workingDirectory == tmpDir.path, "HistoryStore restores workingDirectory")
        } catch {
            expect(false, "unexpected error in testSessionLauncherAndProviderMetadata: \(error)")
        }
        print("PASS: testSessionLauncherAndProviderMetadata")
    }
}
