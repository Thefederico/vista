import Foundation

public struct SemanticVersion: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: [String]

    public var description: String {
        let base = "\(major).\(minor).\(patch)"
        if prerelease.isEmpty {
            return base
        }
        return "\(base)-\(prerelease.joined(separator: "."))"
    }

    public var tagName: String {
        "v\(description)"
    }

    public init(major: Int, minor: Int, patch: Int, prerelease: [String] = []) {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    public init?(parsing raw: String) {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("v") || trimmed.hasPrefix("V") {
            trimmed.removeFirst()
        }
        guard !trimmed.isEmpty else { return nil }

        // Strip build metadata (+...)
        if let plusIdx = trimmed.firstIndex(of: "+") {
            trimmed = String(trimmed[..<plusIdx])
        }

        let coreAndPre = trimmed.split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
        let coreParts = coreAndPre[0].split(separator: ".", omittingEmptySubsequences: false)
        guard coreParts.count == 3,
              let maj = Int(coreParts[0]), maj >= 0,
              let min = Int(coreParts[1]), min >= 0,
              let pat = Int(coreParts[2]), pat >= 0 else {
            return nil
        }

        var preParts: [String] = []
        if coreAndPre.count == 2 {
            let preRaw = String(coreAndPre[1])
            guard !preRaw.isEmpty else { return nil }
            let tokens = preRaw.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
            guard !tokens.contains(where: \.isEmpty) else { return nil }
            preParts = tokens
        }

        self.major = maj
        self.minor = min
        self.patch = pat
        self.prerelease = preParts
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        // A normal version has higher precedence than a pre-release version.
        switch (lhs.prerelease.isEmpty, rhs.prerelease.isEmpty) {
        case (true, true): return false
        case (true, false): return false
        case (false, true): return true
        case (false, false):
            let count = max(lhs.prerelease.count, rhs.prerelease.count)
            for i in 0..<count {
                if i >= lhs.prerelease.count { return true }
                if i >= rhs.prerelease.count { return false }
                let a = lhs.prerelease[i]
                let b = rhs.prerelease[i]
                if a == b { continue }
                switch (Int(a), Int(b)) {
                case let (.some(ai), .some(bi)):
                    return ai < bi
                case (.some, .none):
                    return true
                case (.none, .some):
                    return false
                case (.none, .none):
                    return a < b
                }
            }
            return false
        }
    }

    public static func currentBundleVersion(bundle: Bundle = .main, fallback: String = "0.1.0") -> SemanticVersion {
        let raw = (bundle.infoDictionary?["CFBundleShortVersionString"] as? String) ?? fallback
        return SemanticVersion(parsing: raw) ?? SemanticVersion(major: 0, minor: 1, patch: 0)
    }

    public static func currentBuildNumber(bundle: Bundle = .main) -> String? {
        bundle.infoDictionary?["CFBundleVersion"] as? String
    }
}
