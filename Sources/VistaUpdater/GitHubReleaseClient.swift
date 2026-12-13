import Foundation

public struct ReleaseFeedConfig: Sendable, Equatable {
    public let owner: String
    public let repo: String
    public let architecture: String
    public let includePrereleases: Bool

    public init(
        owner: String = "Thefederico",
        repo: String = "vista",
        architecture: String = ReleaseFeedConfig.hostArchitecture(),
        includePrereleases: Bool = false
    ) {
        self.owner = owner
        self.repo = repo
        self.architecture = architecture
        self.includePrereleases = includePrereleases
    }

    public var latestReleaseURL: URL {
        URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest")!
    }

    public var releasesListURL: URL {
        URL(string: "https://api.github.com/repos/\(owner)/\(repo)/releases?per_page=10")!
    }

    public static func hostArchitecture() -> String {
        #if arch(arm64)
        return "arm64"
        #elseif arch(x86_64)
        return "x86_64"
        #else
        var sysinfo = utsname()
        uname(&sysinfo)
        let machine = withUnsafePointer(to: &sysinfo.machine) {
            $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
        }
        return machine.isEmpty ? "arm64" : machine
        #endif
    }
}

public struct ReleaseAsset: Codable, Equatable, Sendable {
    public let name: String
    public let downloadURL: URL
    public let size: Int64

    enum CodingKeys: String, CodingKey {
        case name
        case downloadURL = "browser_download_url"
        case size
    }

    public init(name: String, downloadURL: URL, size: Int64) {
        self.name = name
        self.downloadURL = downloadURL
        self.size = size
    }
}

public struct ReleaseInfo: Equatable, Sendable {
    public let tagName: String
    public let version: SemanticVersion
    public let title: String
    public let body: String
    public let htmlURL: URL
    public let publishedAt: String?
    public let zipAsset: ReleaseAsset
    public let sha256Asset: ReleaseAsset?

    public init(
        tagName: String,
        version: SemanticVersion,
        title: String,
        body: String,
        htmlURL: URL,
        publishedAt: String?,
        zipAsset: ReleaseAsset,
        sha256Asset: ReleaseAsset?
    ) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.body = body
        self.htmlURL = htmlURL
        self.publishedAt = publishedAt
        self.zipAsset = zipAsset
        self.sha256Asset = sha256Asset
    }
}

public enum UpdaterError: LocalizedError, Equatable, Sendable {
    case invalidHTTPStatus(Int)
    case noCompatibleReleaseFound
    case missingZipAsset(tag: String, arch: String)
    case invalidChecksumFormat
    case checksumMismatch(expected: String, actual: String)
    case extractionFailed(String)
    case invalidAppBundle(String)
    case notRunningFromAppBundle(String)
    case destinationNotWritable(String)
    case relaunchFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidHTTPStatus(let code):
            return "GitHub API returned HTTP \(code)."
        case .noCompatibleReleaseFound:
            return "No compatible release was found."
        case .missingZipAsset(let tag, let arch):
            return "Release \(tag) has no macOS-\(arch) .zip asset."
        case .invalidChecksumFormat:
            return "The .sha256 asset could not be parsed."
        case .checksumMismatch(let expected, let actual):
            return "SHA-256 mismatch (expected \(expected.prefix(12))…, got \(actual.prefix(12))…)."
        case .extractionFailed(let detail):
            return "Failed to extract update archive: \(detail)"
        case .invalidAppBundle(let detail):
            return "Downloaded update is not a valid Vista.app bundle: \(detail)"
        case .notRunningFromAppBundle(let path):
            return "Auto-update requires running Vista from a .app bundle (current: \(path))."
        case .destinationNotWritable(let path):
            return "Cannot write to \(path). Move Vista.app to a writable folder such as ~/Applications or /Applications."
        case .relaunchFailed(let detail):
            return "Failed to launch the updater helper: \(detail)"
        }
    }
}

public protocol HTTPDataFetching: Sendable {
    func fetch(request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionHTTPFetcher: HTTPDataFetching {
    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    public func fetch(request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdaterError.invalidHTTPStatus(-1)
        }
        return (data, http)
    }
}

public enum SHA256Checksum {
    /// Parses `shasum -a 256` output (`<64-hex>  <filename>`) or a bare 64-char hex digest.
    public static func parse(from text: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline)
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let token = trimmed.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? ""
            if token.count == 64, token.allSatisfy({ $0.isHexDigit }) {
                return token.lowercased()
            }
        }
        return nil
    }
}

public struct GitHubReleaseClient: Sendable {
    private struct GitHubReleaseDTO: Decodable {
        let tagName: String
        let name: String?
        let body: String?
        let htmlURL: URL
        let draft: Bool
        let prerelease: Bool
        let publishedAt: String?
        let assets: [ReleaseAsset]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case name
            case body
            case htmlURL = "html_url"
            case draft
            case prerelease
            case publishedAt = "published_at"
            case assets
        }
    }

    public let config: ReleaseFeedConfig
    private let fetcher: any HTTPDataFetching

    public init(
        config: ReleaseFeedConfig = ReleaseFeedConfig(),
        fetcher: any HTTPDataFetching = URLSessionHTTPFetcher()
    ) {
        self.config = config
        self.fetcher = fetcher
    }

    public func fetchLatestRelease(userAgentVersion: String = "0.1.0") async throws -> ReleaseInfo {
        let url = config.includePrereleases ? config.releasesListURL : config.latestReleaseURL
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("Vista-Updater/\(userAgentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, http) = try await fetcher.fetch(request: request)
        guard (200..<300).contains(http.statusCode) else {
            throw UpdaterError.invalidHTTPStatus(http.statusCode)
        }

        let decoder = JSONDecoder()
        if config.includePrereleases {
            let list = try decoder.decode([GitHubReleaseDTO].self, from: data)
            let parsed = list.compactMap { try? mapRelease($0) }
            guard let best = parsed.max(by: { $0.version < $1.version }) else {
                throw UpdaterError.noCompatibleReleaseFound
            }
            return best
        } else {
            let dto = try decoder.decode(GitHubReleaseDTO.self, from: data)
            return try mapRelease(dto)
        }
    }

    public func fetchExpectedSHA256(for asset: ReleaseAsset, userAgentVersion: String = "0.1.0") async throws -> String {
        var request = URLRequest(url: asset.downloadURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.setValue("Vista-Updater/\(userAgentVersion)", forHTTPHeaderField: "User-Agent")
        let (data, http) = try await fetcher.fetch(request: request)
        guard (200..<300).contains(http.statusCode) else {
            throw UpdaterError.invalidHTTPStatus(http.statusCode)
        }
        guard let text = String(data: data, encoding: .utf8),
              let digest = SHA256Checksum.parse(from: text) else {
            throw UpdaterError.invalidChecksumFormat
        }
        return digest
    }

    private func mapRelease(_ dto: GitHubReleaseDTO) throws -> ReleaseInfo {
        if dto.draft {
            throw UpdaterError.noCompatibleReleaseFound
        }
        if dto.prerelease && !config.includePrereleases {
            throw UpdaterError.noCompatibleReleaseFound
        }
        guard let version = SemanticVersion(parsing: dto.tagName) else {
            throw UpdaterError.noCompatibleReleaseFound
        }

        let expectedZipName = "Vista-\(version.description)-macOS-\(config.architecture).zip"
        let archSuffix = "macOS-\(config.architecture).zip"

        guard let zipAsset = dto.assets.first(where: { $0.name == expectedZipName })
            ?? dto.assets.first(where: { $0.name.hasSuffix(archSuffix) && $0.name.hasPrefix("Vista-") }) else {
            throw UpdaterError.missingZipAsset(tag: dto.tagName, arch: config.architecture)
        }

        let shaAsset = dto.assets.first(where: { $0.name == "\(zipAsset.name).sha256" })

        return ReleaseInfo(
            tagName: dto.tagName,
            version: version,
            title: dto.name ?? dto.tagName,
            body: dto.body ?? "",
            htmlURL: dto.htmlURL,
            publishedAt: dto.publishedAt,
            zipAsset: zipAsset,
            sha256Asset: shaAsset
        )
    }
}
