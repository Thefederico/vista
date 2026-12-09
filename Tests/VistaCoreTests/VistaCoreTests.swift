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

    static func main() {
        testFormattingBasics()
        testParsePlantedUsage()
        testParseMalformedUsageThrows()
        testStatusBarFormatterModes()
        testScannerPlantedCase()
        testScannerEmptyControl()
        testAgyLocatorMissing()

        if failures == 0 {
            print("ALL 7 TEST SUITES PASSED (0 failures)")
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
}
