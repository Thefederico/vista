import Foundation
import VistaCore

extension VistaTestRunner {
    static func testMultiDeviceHistoryStoreIdempotencyAndRemoval() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("vista-sync-hist-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }

        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let dbURL = dir.appendingPathComponent("vista-history.db")
            let store = try HistoryStore(databaseURL: dbURL)
            let now = Date(timeIntervalSince1970: 1_765_600_000)
            let todayStart = Calendar.current.startOfDay(for: now)

            // Local: 1,000 tokens
            let localCounts = TokenCounts(input: 600, cacheRead: 100, output: 200, thinking: 100, turns: 2)
            let localSummary = TokenSummary(
                today: localCounts,
                last7Days: localCounts,
                allTime: localCounts,
                byModelToday: [ModelTokenUsage(model: "gemini-2.5-pro", counts: localCounts)],
                byModel7Days: [ModelTokenUsage(model: "gemini-2.5-pro", counts: localCounts)],
                byModelAllTime: [ModelTokenUsage(model: "gemini-2.5-pro", counts: localCounts)],
                daily7Days: [DailyTokenPoint(dayStart: todayStart, label: "Sun", counts: localCounts)],
                recentSessions: [SessionTokenUsage(conversationId: "local-1", title: "Local Session", lastModified: now, counts: localCounts, primaryModel: "gemini-2.5-pro")],
                scannedFiles: 1,
                skippedMalformedLines: 0,
                scanDurationMs: 1,
                scannedAt: now
            )
            try store.syncTokenSummary(localSummary, providerId: ProviderID.antigravity.rawValue, now: now)

            // Remote Mac mini: 2,500 tokens
            let remoteCounts = TokenCounts(input: 1500, cacheRead: 300, output: 500, thinking: 200, turns: 4)
            let remoteQuota = QuotaSnapshot(
                groups: [QuotaGroup(name: "Gemini", buckets: [QuotaBucket(id: "gemini-5h", name: "5h", window: "5h", remainingFraction: 0.72)])],
                fetchedAt: now
            )
            let remotePayload = SyncPayload(
                deviceId: "mac-mini-1",
                deviceName: "Mac mini",
                exportedAt: now,
                providers: [
                    SyncedProviderData(
                        providerId: ProviderID.antigravity.rawValue,
                        latestQuota: remoteQuota,
                        dailyUsage: [DailyTokenPoint(dayStart: todayStart, label: "Sun", counts: remoteCounts)],
                        recentSessions: [SessionTokenUsage(conversationId: "mini-1", title: "Mini Build", lastModified: now.addingTimeInterval(10), counts: remoteCounts, primaryModel: "gemini-2.5-pro")],
                        allTime: remoteCounts,
                        byModelToday: [ModelTokenUsage(model: "gemini-2.5-pro", counts: remoteCounts)],
                        byModel7Days: [ModelTokenUsage(model: "gemini-2.5-pro", counts: remoteCounts)],
                        byModelAllTime: [ModelTokenUsage(model: "gemini-2.5-pro", counts: remoteCounts)]
                    )
                ]
            )

            // Sync identical payload 3 times -> must stay 1x (idempotent)
            try store.upsertRemoteSyncPayload(remotePayload, endpoint: "100.64.0.10:48215", now: now)
            try store.upsertRemoteSyncPayload(remotePayload, endpoint: "100.64.0.10:48215", now: now)
            try store.upsertRemoteSyncPayload(remotePayload, endpoint: "100.64.0.10:48215", now: now)

            let localOnly = try store.loadCombinedTokenSummary(providerId: nil, includeRemote: false, now: now)
            expect(localOnly.today.total == 1_000, "local-only today == 1000")
            expect(localOnly.allTime.total == 1_000, "local-only allTime == 1000")

            let combined = try store.loadCombinedTokenSummary(providerId: nil, includeRemote: true, now: now)
            expect(combined.today.total == 3_500, "combined today == 3500 (1000 + 2500)")
            expect(combined.last7Days.total == 3_500, "combined 7d == 3500")
            expect(combined.allTime.total == 3_500, "combined allTime == 3500")
            expect(combined.today.total <= combined.last7Days.total && combined.last7Days.total <= combined.allTime.total, "today <= 7d <= allTime")
            expect(combined.recentSessions.count == 2, "combined sessions == 2")
            expect(combined.recentSessions.first?.title == "[Mac mini] Mini Build", "remote session attributed to Mac mini")
            expect(combined.byModelAllTime.first?.counts.total == 3_500, "combined model usage == 3500")

            let remoteQuotas = try store.loadRemoteLatestQuotas(providerId: ProviderID.antigravity.rawValue)
            expect(remoteQuotas.count == 1 && remoteQuotas.first?.deviceName == "Mac mini", "remote quota loaded")

            let peers = try store.loadSyncedPeers()
            expect(peers.count == 1 && peers.first?.lastError == nil, "synced peer recorded cleanly")

            try store.removeSyncedPeer(deviceId: "mac-mini-1")
            let afterRemoval = try store.loadCombinedTokenSummary(providerId: nil, includeRemote: true, now: now)
            expect(afterRemoval.allTime.total == 1_000, "after peer removal combined == local 1000")
            let peersAfterRemoval = try store.loadSyncedPeers()
            expect(peersAfterRemoval.isEmpty, "peer list empty after removal")
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("PASS: testMultiDeviceHistoryStoreIdempotencyAndRemoval")
    }

    static func testSyncServerAndClientLoopbackAndAuth() async {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("vista-sync-net-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: dir) }

        let server = SyncServer()
        defer { server.stop() }

        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let remoteStore = try HistoryStore(databaseURL: dir.appendingPathComponent("remote.db"))
            let localStore = try HistoryStore(databaseURL: dir.appendingPathComponent("local.db"))
            let now = Date(timeIntervalSince1970: 1_765_600_000)
            let counts = TokenCounts(input: 400, cacheRead: 100, output: 200, thinking: 50, turns: 1)
            let summary = TokenSummary(
                today: counts,
                last7Days: counts,
                allTime: counts,
                byModelToday: [],
                byModel7Days: [],
                byModelAllTime: [],
                daily7Days: [DailyTokenPoint(dayStart: Calendar.current.startOfDay(for: now), label: "Sun", counts: counts)],
                recentSessions: [],
                scannedFiles: 1,
                skippedMalformedLines: 0,
                scanDurationMs: 1,
                scannedAt: now
            )
            try remoteStore.syncTokenSummary(summary, providerId: ProviderID.opencode.rawValue, now: now)

            let port = try await server.start(
                port: 0,
                authToken: "tailnet-secret",
                deviceId: "mini-uuid",
                deviceName: "Mac mini",
                payloadProvider: {
                    try remoteStore.exportSyncPayload(deviceId: "mini-uuid", deviceName: "Mac mini", now: now)
                }
            )
            expect(port > 0, "SyncServer bound ephemeral port \(port)")

            let client = SyncClient(timeout: 2.0)
            let validPeer = SyncPeerConfig(name: "Mac mini", host: "127.0.0.1", port: Int(port), authToken: "tailnet-secret")
            let health = try await client.checkHealth(peer: validPeer)
            expect(health.status == "ok" && health.deviceId == "mini-uuid", "health check matches")

            let badPeer = SyncPeerConfig(name: "Mac mini", host: "127.0.0.1", port: Int(port), authToken: "wrong-token")
            var got401 = false
            do {
                _ = try await client.fetchPayload(peer: badPeer)
            } catch let err as SyncClientError {
                got401 = (err == .unauthorized)
            }
            expect(got401, "401 unauthorized returned on mismatched bearer token")

            let coordinator = SyncCoordinator(historyStore: localStore, client: client)
            let status = await coordinator.syncSinglePeer(validPeer, now: now)
            expect(status.lastError == nil && status.deviceName == "Mac mini", "coordinator synced valid peer")

            let combined = try localStore.loadCombinedTokenSummary(providerId: nil, includeRemote: true, now: now)
            expect(combined.allTime.total == 750, "localStore merged 750 tokens from loopback SyncServer")

            // Offline / unreachable control
            server.stop()
            let offlineStatus = await coordinator.syncSinglePeer(validPeer, now: now)
            expect(offlineStatus.lastError != nil, "offline peer records error gracefully")
        } catch {
            expect(false, "unexpected error: \(error)")
        }
        print("PASS: testSyncServerAndClientLoopbackAndAuth")
    }

    static func testTailscaleDiscoveryPlantedAndMissing() {
        let json = """
        {
          "Self": {
            "HostName": "macbook-air",
            "DNSName": "macbook-air.tail123.ts.net.",
            "TailscaleIPs": ["100.64.0.2", "fd7a:115c:a1e0::2"]
          },
          "Peer": {
            "node-mini": {
              "HostName": "mac-mini",
              "DNSName": "mac-mini.tail123.ts.net.",
              "TailscaleIPs": ["100.64.0.10", "fd7a:115c:a1e0::a"],
              "OS": "macOS",
              "Online": true
            },
            "node-linux": {
              "HostName": "homelab",
              "DNSName": "homelab.tail123.ts.net.",
              "TailscaleIPs": ["100.64.0.25"],
              "OS": "linux",
              "Online": false
            }
          }
        }
        """
        do {
            let parsed = try TailscaleDiscovery.parseStatusJSON(Data(json.utf8))
            expect(parsed.isAvailable, "parsed tailscale JSON isAvailable")
            expect(parsed.selfIPv4 == "100.64.0.2", "self IPv4 extracted")
            expect(parsed.peers.count == 2, "2 peers parsed")
            expect(parsed.peers.first?.hostName == "mac-mini" && parsed.peers.first?.online == true, "online peer sorted first")
            expect(parsed.peers.first?.dnsName == "mac-mini.tail123.ts.net", "trailing dot trimmed from DNSName")
        } catch {
            expect(false, "parseStatusJSON failed: \(error)")
        }

        let missing = TailscaleDiscovery.discover(binaryPaths: ["/nonexistent/vista-missing-tailscale"])
        expect(!missing.isAvailable && missing.peers.isEmpty, "missing tailscale CLI falls back gracefully")
        print("PASS: testTailscaleDiscoveryPlantedAndMissing")
    }

    static func testSyncPreferencesPersistence() {
        let suiteName = "vista.test.sync.\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            expect(false, "create UserDefaults suite")
            return
        }
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let prefs1 = VistaPreferences(defaults: defaults)
        let generatedId = prefs1.deviceId
        expect(!generatedId.isEmpty, "deviceId generated")
        prefs1.deviceName = "My MacBook"
        prefs1.syncSharingEnabled = true
        prefs1.syncPort = 49000
        prefs1.syncAuthToken = "abc123"
        prefs1.deviceScope = .thisMac
        prefs1.syncPeers = [SyncPeerConfig(name: "Mac mini", host: "100.64.0.10", port: 48215, authToken: "abc123")]

        let prefs2 = VistaPreferences(defaults: defaults)
        expect(prefs2.deviceId == generatedId, "deviceId persisted")
        expect(prefs2.deviceName == "My MacBook", "deviceName persisted")
        expect(prefs2.syncSharingEnabled == true, "syncSharingEnabled persisted")
        expect(prefs2.syncPort == 49000, "syncPort persisted")
        expect(prefs2.syncAuthToken == "abc123", "syncAuthToken persisted")
        expect(prefs2.deviceScope == .thisMac, "deviceScope persisted")
        expect(prefs2.syncPeers.count == 1 && prefs2.syncPeers.first?.host == "100.64.0.10", "syncPeers persisted")
        print("PASS: testSyncPreferencesPersistence")
    }
}
