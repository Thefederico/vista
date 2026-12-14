import Foundation
import Network

public enum SyncServerError: Error, LocalizedError, Sendable {
    case invalidPort(Int)
    case listenerFailed(String)
    case notStarted

    public var errorDescription: String? {
        switch self {
        case .invalidPort(let port):
            return "Invalid sync server port: \(port)"
        case .listenerFailed(let reason):
            return "Sync server failed: \(reason)"
        case .notStarted:
            return "Sync server is not running"
        }
    }
}

public final class SyncServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.vista.sync.server")
    private var listener: NWListener?
    private var authToken: String = ""
    private var deviceId: String = ""
    private var deviceName: String = ""
    private var payloadProvider: (@Sendable () async throws -> SyncPayload)?
    private(set) public var boundPort: UInt16?
    private(set) public var isRunning: Bool = false

    public init() {}

    deinit {
        listener?.cancel()
    }

    public func start(
        port: UInt16 = UInt16(SyncPeerConfig.defaultPort),
        authToken: String = "",
        deviceId: String,
        deviceName: String,
        payloadProvider: @escaping @Sendable () async throws -> SyncPayload
    ) async throws -> UInt16 {
        stop()

        let nwPort: NWEndpoint.Port
        if port == 0 {
            nwPort = .any
        } else if let p = NWEndpoint.Port(rawValue: port) {
            nwPort = p
        } else {
            throw SyncServerError.invalidPort(Int(port))
        }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let newListener = try NWListener(using: params, on: nwPort)

        self.authToken = authToken
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.payloadProvider = payloadProvider
        self.listener = newListener

        return try await withCheckedThrowingContinuation { continuation in
            final class ResumeBox: @unchecked Sendable {
                var resumed = false
                let lock = NSLock()
                func once(_ body: () -> Void) {
                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return }
                    resumed = true
                    body()
                }
            }
            let box = ResumeBox()

            newListener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    let actualPort = newListener.port?.rawValue ?? port
                    self?.boundPort = actualPort
                    self?.isRunning = true
                    box.once {
                        continuation.resume(returning: actualPort)
                    }
                case .failed(let error):
                    self?.isRunning = false
                    self?.boundPort = nil
                    newListener.cancel()
                    box.once {
                        continuation.resume(throwing: SyncServerError.listenerFailed(error.localizedDescription))
                    }
                case .cancelled:
                    self?.isRunning = false
                    self?.boundPort = nil
                    box.once {
                        continuation.resume(throwing: SyncServerError.notStarted)
                    }
                default:
                    break
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                self?.handleConnection(connection)
            }

            newListener.start(queue: queue)
        }
    }

    public func updateAuthToken(_ token: String) {
        queue.async {
            self.authToken = token
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        boundPort = nil
    }

    private func handleConnection(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(on: connection, buffer: Data())
    }

    private func receiveRequest(on connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            if error != nil {
                connection.cancel()
                return
            }
            var accumulated = buffer
            if let data {
                accumulated.append(data)
            }
            if accumulated.count > 65536 {
                self.sendHTTPResponse(connection: connection, status: "413 Payload Too Large", body: Data("{\"error\":\"Request too large\"}".utf8))
                return
            }

            let headerDelimiter = Data("\r\n\r\n".utf8)
            if accumulated.range(of: headerDelimiter) != nil || isComplete {
                self.processHTTPRequest(accumulated, on: connection)
            } else {
                self.receiveRequest(on: connection, buffer: accumulated)
            }
        }
    }

    private func processHTTPRequest(_ data: Data, on connection: NWConnection) {
        guard let raw = String(data: data, encoding: .utf8) else {
            sendHTTPResponse(connection: connection, status: "400 Bad Request", body: Data("{\"error\":\"Invalid UTF-8\"}".utf8))
            return
        }

        let lines = raw.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            sendHTTPResponse(connection: connection, status: "400 Bad Request", body: Data("{\"error\":\"Empty request\"}".utf8))
            return
        }

        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            sendHTTPResponse(connection: connection, status: "400 Bad Request", body: Data("{\"error\":\"Malformed request line\"}".utf8))
            return
        }

        let method = String(parts[0]).uppercased()
        let rawPath = String(parts[1])
        let path = rawPath.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawPath

        guard method == "GET" else {
            sendHTTPResponse(connection: connection, status: "405 Method Not Allowed", body: Data("{\"error\":\"Method not allowed\"}".utf8))
            return
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if line.isEmpty { break }
            if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[name] = value
            }
        }

        let expectedToken = self.authToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !expectedToken.isEmpty {
            let authHeader = headers["authorization"] ?? ""
            let providedToken: String
            if authHeader.lowercased().hasPrefix("bearer ") {
                providedToken = String(authHeader.dropFirst(7)).trimmingCharacters(in: .whitespaces)
            } else {
                providedToken = ""
            }
            guard providedToken == expectedToken else {
                sendHTTPResponse(connection: connection, status: "401 Unauthorized", body: Data("{\"error\":\"Unauthorized\"}".utf8))
                return
            }
        }

        switch path {
        case "/v1/health":
            let health = SyncHealthResponse(deviceId: deviceId, deviceName: deviceName)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            if let body = try? encoder.encode(health) {
                sendHTTPResponse(connection: connection, status: "200 OK", body: body)
            } else {
                sendHTTPResponse(connection: connection, status: "500 Internal Server Error", body: Data("{\"error\":\"Encoding failed\"}".utf8))
            }

        case "/v1/sync":
            guard let provider = payloadProvider else {
                sendHTTPResponse(connection: connection, status: "503 Service Unavailable", body: Data("{\"error\":\"Payload provider unavailable\"}".utf8))
                return
            }
            Task { [weak self] in
                guard let self else {
                    connection.cancel()
                    return
                }
                do {
                    let payload = try await provider()
                    let encoder = JSONEncoder()
                    encoder.dateEncodingStrategy = .iso8601
                    let body = try encoder.encode(payload)
                    self.queue.async {
                        self.sendHTTPResponse(connection: connection, status: "200 OK", body: body)
                    }
                } catch {
                    let errBody = Data("{\"error\":\"\(error.localizedDescription.replacingOccurrences(of: "\"", with: "'"))\"}".utf8)
                    self.queue.async {
                        self.sendHTTPResponse(connection: connection, status: "500 Internal Server Error", body: errBody)
                    }
                }
            }

        default:
            sendHTTPResponse(connection: connection, status: "404 Not Found", body: Data("{\"error\":\"Not found\"}".utf8))
        }
    }

    private func sendHTTPResponse(connection: NWConnection, status: String, body: Data) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: application/json; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var responseData = Data(header.utf8)
        responseData.append(body)
        connection.send(content: responseData, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
