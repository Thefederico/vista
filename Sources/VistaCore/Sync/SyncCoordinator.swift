import Foundation

public actor SyncCoordinator {
    private let historyStore: HistoryStore?
    private let client: SyncClient
    private let server: SyncServer

    public init(
        historyStore: HistoryStore?,
        client: SyncClient = SyncClient(),
        server: SyncServer = SyncServer()
    ) {
        self.historyStore = historyStore
        self.client = client
        self.server = server
    }

    public func configureServer(
        enabled: Bool,
        port: Int,
        authToken: String,
        deviceId: String,
        deviceName: String
    ) async throws -> UInt16? {
        guard enabled else {
            server.stop()
            return nil
        }
        guard let historyStore else {
            throw HistoryStoreError.openFailed("HistoryStore unavailable")
        }
        let resolvedPort: UInt16 = (0...65535).contains(port) ? UInt16(port) : UInt16(SyncPeerConfig.defaultPort)
        return try await server.start(
            port: resolvedPort,
            authToken: authToken,
            deviceId: deviceId,
            deviceName: deviceName,
            payloadProvider: {
                try historyStore.exportSyncPayload(deviceId: deviceId, deviceName: deviceName)
            }
        )
    }

    public func stopServer() {
        server.stop()
    }

    public func syncPeers(_ peers: [SyncPeerConfig], now: Date = Date()) async -> [SyncedPeerStatus] {
        let enabledPeers = peers.filter(\.isEnabled)
        guard !enabledPeers.isEmpty else { return [] }

        return await withTaskGroup(of: SyncedPeerStatus.self) { group in
            for peer in enabledPeers {
                group.addTask {
                    await self.syncSinglePeer(peer, now: now)
                }
            }
            var statuses: [SyncedPeerStatus] = []
            for await status in group {
                statuses.append(status)
            }
            return statuses.sorted { $0.deviceName.localizedCaseInsensitiveCompare($1.deviceName) == .orderedAscending }
        }
    }

    public func syncSinglePeer(_ peer: SyncPeerConfig, now: Date = Date()) async -> SyncedPeerStatus {
        do {
            let payload = try await client.fetchPayload(peer: peer)
            try historyStore?.upsertRemoteSyncPayload(payload, endpoint: peer.endpoint, now: now)
            return SyncedPeerStatus(
                deviceId: payload.deviceId,
                deviceName: payload.deviceName,
                endpoint: peer.endpoint,
                lastSyncAt: now,
                lastError: nil
            )
        } catch {
            let msg = error.localizedDescription
            let existing = (try? historyStore?.loadSyncedPeers())?.first(where: { $0.endpoint == peer.endpoint })
            let fallbackId = existing?.deviceId ?? "endpoint:\(peer.endpoint)"
            let fallbackName = existing?.deviceName ?? (peer.name.isEmpty ? peer.host : peer.name)
            try? historyStore?.recordPeerSyncError(
                deviceId: fallbackId,
                deviceName: fallbackName,
                endpoint: peer.endpoint,
                error: msg,
                now: now
            )
            return SyncedPeerStatus(
                deviceId: fallbackId,
                deviceName: fallbackName,
                endpoint: peer.endpoint,
                lastSyncAt: existing?.lastSyncAt,
                lastError: msg
            )
        }
    }
}
