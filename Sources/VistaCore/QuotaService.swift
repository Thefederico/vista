import Foundation

public struct QuotaBucket: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let description: String?
    public let window: String
    public let remainingFraction: Double
    public let resetTime: Date?

    public var remainingPercent: Int {
        Int((clampedFraction * 100.0).rounded())
    }

    public var clampedFraction: Double {
        min(max(remainingFraction, 0.0), 1.0)
    }

    public init(
        id: String,
        name: String,
        description: String? = nil,
        window: String,
        remainingFraction: Double,
        resetTime: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.description = description
        self.window = window
        self.remainingFraction = min(max(remainingFraction, 0.0), 1.0)
        self.resetTime = resetTime
    }
}

public struct QuotaGroup: Codable, Equatable, Sendable, Identifiable {
    public var id: String { name }
    public let name: String
    public let description: String?
    public let buckets: [QuotaBucket]

    public init(name: String, description: String? = nil, buckets: [QuotaBucket]) {
        self.name = name
        self.description = description
        self.buckets = buckets
    }
}

public struct QuotaSnapshot: Codable, Equatable, Sendable {
    public let description: String?
    public let groups: [QuotaGroup]
    public let fetchedAt: Date

    public init(description: String? = nil, groups: [QuotaGroup], fetchedAt: Date = Date()) {
        self.description = description
        self.groups = groups
        self.fetchedAt = fetchedAt
    }

    /// Primary 5-hour Gemini bucket, or lowest remaining bucket across all groups.
    public var primaryBucket: QuotaBucket? {
        if let gemini5h = groups.flatMap(\.buckets).first(where: { $0.id == "gemini-5h" }) {
            return gemini5h
        }
        return groups.flatMap(\.buckets).min(by: { $0.clampedFraction < $1.clampedFraction })
    }

    /// Lowest remaining fraction across all buckets (for low-quota warning).
    public var lowestFraction: Double? {
        groups.flatMap(\.buckets).map(\.clampedFraction).min()
    }
}

public enum QuotaServiceError: Error, LocalizedError, Sendable {
    case agyNotFound
    case executionFailed(Int32, String)
    case timedOut
    case invalidJSON(String)

    public var errorDescription: String? {
        switch self {
        case .agyNotFound:
            return "Could not find agy CLI in PATH or ~/.local/bin."
        case .executionFailed(let code, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "agy usage exited with code \(code)." : trimmed
        case .timedOut:
            return "agy usage timed out after 15s."
        case .invalidJSON(let detail):
            return "Could not parse agy usage --json: \(detail)"
        }
    }
}

public struct AgyUsageParser: Sendable {
    private struct RawResponse: Decodable {
        let status: String?
        let command: RawCommand?
    }

    private struct RawCommand: Decodable {
        let name: String?
        let data: RawData?
    }

    private struct RawData: Decodable {
        let description: String?
        let groups: [RawGroup]?
    }

    private struct RawGroup: Decodable {
        let name: String
        let description: String?
        let buckets: [RawBucket]
    }

    private struct RawBucket: Decodable {
        let id: String
        let name: String
        let description: String?
        let window: String
        let remaining_fraction: Double
        let reset_time: String?
    }

    public static func parse(data: Data, fetchedAt: Date = Date()) throws -> QuotaSnapshot {
        let decoder = JSONDecoder()
        let raw: RawResponse
        do {
            raw = try decoder.decode(RawResponse.self, from: data)
        } catch {
            throw QuotaServiceError.invalidJSON(error.localizedDescription)
        }

        guard let usageData = raw.command?.data, let rawGroups = usageData.groups else {
            throw QuotaServiceError.invalidJSON("Missing command.data.groups")
        }

        let isoWithFrac = ISO8601DateFormatter()
        isoWithFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        isoPlain.formatOptions = [.withInternetDateTime]

        let groups = rawGroups.map { g in
            let buckets = g.buckets.map { b in
                var parsedDate: Date? = nil
                if let rt = b.reset_time, !rt.isEmpty {
                    parsedDate = isoWithFrac.date(from: rt) ?? isoPlain.date(from: rt)
                }
                return QuotaBucket(
                    id: b.id,
                    name: b.name,
                    description: b.description,
                    window: b.window,
                    remainingFraction: b.remaining_fraction,
                    resetTime: parsedDate
                )
            }
            return QuotaGroup(name: g.name, description: g.description, buckets: buckets)
        }

        return QuotaSnapshot(description: usageData.description, groups: groups, fetchedAt: fetchedAt)
    }
}

public struct AgyLocator: Sendable {
    public static func resolveAgyPath(
        environmentPATH: String? = ProcessInfo.processInfo.environment["PATH"],
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> String? {
        var candidates: [String] = []
        if let pathEnv = environmentPATH {
            for dir in pathEnv.split(separator: ":") {
                candidates.append(String(dir) + "/agy")
            }
        }
        candidates.append(homeDirectory.appendingPathComponent(".local/bin/agy").path)
        candidates.append("/opt/homebrew/bin/agy")
        candidates.append("/usr/local/bin/agy")
        candidates.append("/usr/bin/agy")

        var seen = Set<String>()
        for candidate in candidates where seen.insert(candidate).inserted {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }
}

public actor QuotaService {
    private let timeoutSeconds: TimeInterval

    public init(timeoutSeconds: TimeInterval = 15.0) {
        self.timeoutSeconds = timeoutSeconds
    }

    public func fetchUsage() async throws -> QuotaSnapshot {
        guard let agyPath = AgyLocator.resolveAgyPath() else {
            throw QuotaServiceError.agyNotFound
        }

        let data = try await runProcess(executable: agyPath, arguments: ["usage", "--json"], timeout: timeoutSeconds)
        return try AgyUsageParser.parse(data: data, fetchedAt: Date())
    }

    private func runProcess(executable: String, arguments: [String], timeout: TimeInterval) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: executable)
                process.arguments = arguments

                var env = ProcessInfo.processInfo.environment
                let home = FileManager.default.homeDirectoryForCurrentUser.path
                let extraPaths = "\(home)/.local/bin:/opt/homebrew/bin:/usr/local/bin"
                let existingPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
                env["PATH"] = "\(extraPaths):\(existingPath)"
                process.environment = env

                let stdoutPipe = Pipe()
                let stderrPipe = Pipe()
                process.standardOutput = stdoutPipe
                process.standardError = stderrPipe

                let lock = NSLock()
                var resumed = false

                let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
                timer.schedule(deadline: .now() + timeout)
                timer.setEventHandler {
                    lock.lock()
                    defer { lock.unlock() }
                    if !resumed {
                        resumed = true
                        if process.isRunning {
                            process.terminate()
                        }
                        continuation.resume(throwing: QuotaServiceError.timedOut)
                    }
                }
                timer.resume()

                final class DataBox: @unchecked Sendable { var data = Data() }
                do {
                    try process.run()
                    let outBox = DataBox()
                    let errBox = DataBox()
                    let pipeGroup = DispatchGroup()
                    pipeGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        outBox.data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                        pipeGroup.leave()
                    }
                    pipeGroup.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        errBox.data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                        pipeGroup.leave()
                    }
                    pipeGroup.wait()
                    process.waitUntilExit()
                    timer.cancel()

                    let outData = outBox.data
                    let errData = errBox.data

                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return }
                    resumed = true

                    if process.terminationStatus != 0 {
                        let errStr = String(data: errData, encoding: .utf8) ?? ""
                        continuation.resume(throwing: QuotaServiceError.executionFailed(process.terminationStatus, errStr))
                        return
                    }
                    continuation.resume(returning: outData)
                } catch {
                    timer.cancel()
                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return }
                    resumed = true
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
