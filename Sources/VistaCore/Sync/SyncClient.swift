import Foundation

public enum SyncClientError: Error, LocalizedError, Equatable, Sendable {
    case invalidEndpoint(String)
    case unauthorized
    case httpStatus(Int)
    case payloadTooLarge(Int)
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint(let endpoint):
            return "Invalid peer endpoint: \(endpoint)"
        case .unauthorized:
            return "Unauthorized (401): check sync bearer token"
        case .httpStatus(let code):
            return "Peer returned HTTP \(code)"
        case .payloadTooLarge(let bytes):
            return "Sync payload exceeds 10 MB cap (\(bytes) bytes)"
        case .invalidResponse(let detail):
            return "Invalid sync response: \(detail)"
        }
    }
}

public struct SyncClient: Sendable {
    public static let maxPayloadBytes = 10 * 1024 * 1024
    public static let requestTimeoutSeconds: TimeInterval = 5.0

    private let session: URLSession

    public init(timeout: TimeInterval = SyncClient.requestTimeoutSeconds) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)
    }

    public func checkHealth(peer: SyncPeerConfig) async throws -> SyncHealthResponse {
        let data = try await fetchData(peer: peer, path: "/v1/health")
        do {
            return try JSONDecoder().decode(SyncHealthResponse.self, from: data)
        } catch {
            throw SyncClientError.invalidResponse(error.localizedDescription)
        }
    }

    public func fetchPayload(peer: SyncPeerConfig) async throws -> SyncPayload {
        let data = try await fetchData(peer: peer, path: "/v1/sync")
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        do {
            return try decoder.decode(SyncPayload.self, from: data)
        } catch {
            throw SyncClientError.invalidResponse(error.localizedDescription)
        }
    }

    private func fetchData(peer: SyncPeerConfig, path: String) async throws -> Data {
        guard let baseURL = peer.baseURL else {
            throw SyncClientError.invalidEndpoint(peer.endpoint)
        }
        let url = baseURL.appendingPathComponent(path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = Self.requestTimeoutSeconds
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let token = peer.authToken.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SyncClientError.invalidResponse("Non-HTTP response")
        }
        if http.statusCode == 401 {
            throw SyncClientError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else {
            throw SyncClientError.httpStatus(http.statusCode)
        }
        if data.count > Self.maxPayloadBytes {
            throw SyncClientError.payloadTooLarge(data.count)
        }
        return data
    }
}
