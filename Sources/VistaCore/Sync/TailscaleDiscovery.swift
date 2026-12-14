import Foundation

public struct TailscalePeerInfo: Equatable, Sendable, Identifiable {
    public var id: String { ipv4 }
    public let hostName: String
    public let dnsName: String?
    public let ipv4: String
    public let os: String
    public let online: Bool

    public init(hostName: String, dnsName: String?, ipv4: String, os: String, online: Bool) {
        self.hostName = hostName
        self.dnsName = dnsName
        self.ipv4 = ipv4
        self.os = os
        self.online = online
    }

    public var preferredHost: String {
        if let dnsName, !dnsName.isEmpty {
            return dnsName
        }
        return ipv4
    }
}

public struct TailscaleStatusResult: Equatable, Sendable {
    public let isAvailable: Bool
    public let selfIPv4: String?
    public let selfHostName: String?
    public let peers: [TailscalePeerInfo]
    public let note: String?

    public init(
        isAvailable: Bool,
        selfIPv4: String?,
        selfHostName: String?,
        peers: [TailscalePeerInfo],
        note: String? = nil
    ) {
        self.isAvailable = isAvailable
        self.selfIPv4 = selfIPv4
        self.selfHostName = selfHostName
        self.peers = peers
        self.note = note
    }
}

public enum TailscaleDiscovery {
    public static let defaultBinaryPaths = [
        "/usr/local/bin/tailscale",
        "/opt/homebrew/bin/tailscale",
        "/Applications/Tailscale.app/Contents/MacOS/Tailscale"
    ]

    public static func discover(
        binaryPaths: [String] = defaultBinaryPaths,
        timeout: TimeInterval = 2.0
    ) -> TailscaleStatusResult {
        guard let binary = binaryPaths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return TailscaleStatusResult(
                isAvailable: false,
                selfIPv4: nil,
                selfHostName: nil,
                peers: [],
                note: "Tailscale CLI not found"
            )
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.arguments = ["status", "--json"]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        do {
            try process.run()
        } catch {
            return TailscaleStatusResult(
                isAvailable: false,
                selfIPv4: nil,
                selfHostName: nil,
                peers: [],
                note: error.localizedDescription
            )
        }

        let deadline = Date().addingTimeInterval(max(0.2, timeout))
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
            return TailscaleStatusResult(
                isAvailable: false,
                selfIPv4: nil,
                selfHostName: nil,
                peers: [],
                note: "Tailscale status timed out"
            )
        }

        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus == 0, !outData.isEmpty else {
            let errData = stderr.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return TailscaleStatusResult(
                isAvailable: false,
                selfIPv4: nil,
                selfHostName: nil,
                peers: [],
                note: (errText?.isEmpty == false) ? errText : "Tailscale is not connected"
            )
        }

        do {
            return try parseStatusJSON(outData)
        } catch {
            return TailscaleStatusResult(
                isAvailable: false,
                selfIPv4: nil,
                selfHostName: nil,
                peers: [],
                note: "Unable to parse Tailscale status"
            )
        }
    }

    public static func parseStatusJSON(_ data: Data) throws -> TailscaleStatusResult {
        let jsonObject = try JSONSerialization.jsonObject(with: data)
        guard let root = jsonObject as? [String: Any] else {
            throw NSError(domain: "TailscaleDiscovery", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid JSON root"])
        }

        let selfNode = root["Self"] as? [String: Any]
        let selfIPv4 = extractIPv4(from: selfNode?["TailscaleIPs"] as? [String])
        let selfHostName = (selfNode?["HostName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)

        var peers: [TailscalePeerInfo] = []
        if let peerMap = root["Peer"] as? [String: Any] {
            for (_, value) in peerMap {
                guard let node = value as? [String: Any] else { continue }
                guard let ipv4 = extractIPv4(from: node["TailscaleIPs"] as? [String]) else { continue }
                let hostName = (node["HostName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let hostName, !hostName.isEmpty else { continue }
                let rawDNS = (node["DNSName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let dnsName = rawDNS.map { $0.hasSuffix(".") ? String($0.dropLast()) : $0 }
                let os = (node["OS"] as? String) ?? "unknown"
                let online = (node["Online"] as? Bool) ?? false
                peers.append(TailscalePeerInfo(
                    hostName: hostName,
                    dnsName: (dnsName?.isEmpty == false) ? dnsName : nil,
                    ipv4: ipv4,
                    os: os,
                    online: online
                ))
            }
        }

        peers.sort { lhs, rhs in
            if lhs.online != rhs.online { return lhs.online && !rhs.online }
            return lhs.hostName.localizedCaseInsensitiveCompare(rhs.hostName) == .orderedAscending
        }

        return TailscaleStatusResult(
            isAvailable: true,
            selfIPv4: selfIPv4,
            selfHostName: selfHostName,
            peers: peers,
            note: nil
        )
    }

    private static func extractIPv4(from ips: [String]?) -> String? {
        guard let ips else { return nil }
        return ips.first { ip in
            ip.contains(".") && !ip.contains(":")
        }
    }
}
