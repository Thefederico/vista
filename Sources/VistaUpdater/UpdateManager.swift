import AppKit
import Foundation

public enum UpdateState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(currentVersion: SemanticVersion, checkedAt: Date)
    case available(ReleaseInfo)
    case downloading(ReleaseInfo, progress: Double?)
    case verifying(ReleaseInfo)
    case installing(ReleaseInfo)
    case failed(String)

    public var isBusy: Bool {
        switch self {
        case .checking, .downloading, .verifying, .installing:
            return true
        default:
            return false
        }
    }

    public var availableRelease: ReleaseInfo? {
        if case .available(let release) = self {
            return release
        }
        return nil
    }
}

@MainActor
public final class UpdateManager: ObservableObject {
    @Published public private(set) var state: UpdateState = .idle

    public let currentVersion: SemanticVersion
    public let currentBuildNumber: String?

    private let client: GitHubReleaseClient
    private let installer: ReleaseInstaller
    private let defaults: UserDefaults
    private let bundle: Bundle
    private let lastCheckKey = "vista.updater.lastAutoCheckAt"
    private let autoCheckInterval: TimeInterval = 6 * 3600

    public init(
        client: GitHubReleaseClient = GitHubReleaseClient(),
        installer: ReleaseInstaller = ReleaseInstaller(),
        defaults: UserDefaults = .standard,
        bundle: Bundle = .main
    ) {
        self.client = client
        self.installer = installer
        self.defaults = defaults
        self.bundle = bundle
        self.currentVersion = SemanticVersion.currentBundleVersion(bundle: bundle)
        self.currentBuildNumber = SemanticVersion.currentBuildNumber(bundle: bundle)
    }

    public func checkInBackgroundIfNeeded(autoCheckEnabled: Bool, now: Date = Date()) {
        guard autoCheckEnabled, !state.isBusy else { return }
        if let last = defaults.object(forKey: lastCheckKey) as? Date,
           now.timeIntervalSince(last) < autoCheckInterval {
            return
        }
        defaults.set(now, forKey: lastCheckKey)
        Task {
            await checkForUpdates(silentIfUpToDateOrFailed: true)
        }
    }

    public func checkForUpdates(silentIfUpToDateOrFailed: Bool = false) async {
        guard !state.isBusy else { return }
        state = .checking
        do {
            let release = try await client.fetchLatestRelease(userAgentVersion: currentVersion.description)
            if release.version > currentVersion {
                state = .available(release)
            } else if !silentIfUpToDateOrFailed {
                state = .upToDate(currentVersion: currentVersion, checkedAt: Date())
            } else {
                state = .idle
            }
        } catch {
            if silentIfUpToDateOrFailed {
                state = .idle
            } else {
                state = .failed(error.localizedDescription)
            }
        }
    }

    public func installUpdate(_ release: ReleaseInfo) async {
        guard !state.isBusy else { return }
        do {
            let targetAppURL = try ReleaseInstaller.currentAppBundleURL(bundle: bundle)
            state = .downloading(release, progress: 0)
            let staged = try await installer.downloadAndStage(
                release: release,
                client: client,
                expectedBundleIdentifier: bundle.bundleIdentifier ?? "dev.vista.antigravity"
            ) { [weak self] progress in
                Task { @MainActor in
                    guard let self, case .downloading = self.state else { return }
                    self.state = .downloading(release, progress: progress)
                }
            }
            state = .verifying(release)
            state = .installing(release)
            try installer.scheduleInstallAndRelaunch(staged: staged, targetAppURL: targetAppURL)
            NSApplication.shared.terminate(nil)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}
