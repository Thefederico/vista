import Foundation
import VistaUpdater

private struct MockHTTPFetcher: HTTPDataFetching {
    let handler: @Sendable (URLRequest) throws -> (Data, Int)

    func fetch(request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, status) = try handler(request)
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://api.github.com")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: nil
        )!
        return (data, response)
    }
}

extension VistaTestRunner {
    static func testVistaUpdaterModule() async {
        // 1. SemanticVersion parsing & comparison
        let v010 = SemanticVersion(parsing: "v0.1.0")
        let v010Bare = SemanticVersion(parsing: "0.1.0")
        let v020 = SemanticVersion(parsing: "v0.2.0+build.9")
        let v100Alpha = SemanticVersion(parsing: "v1.0.0-alpha.1")
        let v100Beta = SemanticVersion(parsing: "v1.0.0-beta.2")
        let v100 = SemanticVersion(parsing: "v1.0.0")

        expect(v010 != nil && v010 == v010Bare, "v0.1.0 equals 0.1.0")
        expect(v010! < v020!, "0.1.0 < 0.2.0")
        expect(v020! < v100Alpha!, "0.2.0 < 1.0.0-alpha.1")
        expect(v100Alpha! < v100Beta!, "1.0.0-alpha.1 < 1.0.0-beta.2")
        expect(v100Beta! < v100!, "1.0.0-beta.2 < 1.0.0")
        expect(SemanticVersion(parsing: "100x/build") == nil, "reject non-semver tag 100x/build")
        expect(SemanticVersion(parsing: "v1.2") == nil, "reject 2-part version")
        expect(SemanticVersion(parsing: "") == nil, "reject empty version")

        // 2. SHA256Checksum parser
        let sampleHex = String(repeating: "a", count: 64)
        expect(SHA256Checksum.parse(from: "\(sampleHex.uppercased())  Vista-0.2.0-macOS-arm64.zip\n") == sampleHex, "parse shasum output")
        expect(SHA256Checksum.parse(from: "not-a-hash") == nil, "reject invalid sha256")

        // 3. GitHubReleaseClient asset matching & error cases
        let releaseJSON = """
        {
          "tag_name": "v0.2.0",
          "name": "Vista v0.2.0",
          "body": "Auto-updater support",
          "html_url": "https://github.com/Thefederico/vista/releases/tag/v0.2.0",
          "draft": false,
          "prerelease": false,
          "published_at": "2026-12-14T10:00:00Z",
          "assets": [
            {
              "name": "Vista-0.2.0-macOS-arm64.zip",
              "browser_download_url": "https://github.com/Thefederico/vista/releases/download/v0.2.0/Vista-0.2.0-macOS-arm64.zip",
              "size": 575000
            },
            {
              "name": "Vista-0.2.0-macOS-arm64.zip.sha256",
              "browser_download_url": "https://github.com/Thefederico/vista/releases/download/v0.2.0/Vista-0.2.0-macOS-arm64.zip.sha256",
              "size": 94
            }
          ]
        }
        """.data(using: .utf8)!

        let client = GitHubReleaseClient(
            config: ReleaseFeedConfig(owner: "Thefederico", repo: "vista", architecture: "arm64"),
            fetcher: MockHTTPFetcher { _ in (releaseJSON, 200) }
        )

        do {
            let release = try await client.fetchLatestRelease()
            expect(release.version == SemanticVersion(major: 0, minor: 2, patch: 0), "parsed release version 0.2.0")
            expect(release.zipAsset.name == "Vista-0.2.0-macOS-arm64.zip", "selected arm64 zip")
            expect(release.sha256Asset?.name == "Vista-0.2.0-macOS-arm64.zip.sha256", "selected matching sha256")
        } catch {
            expect(false, "fetchLatestRelease threw unexpectedly: \(error)")
        }

        let missingArchClient = GitHubReleaseClient(
            config: ReleaseFeedConfig(owner: "Thefederico", repo: "vista", architecture: "x86_64"),
            fetcher: MockHTTPFetcher { _ in (releaseJSON, 200) }
        )
        do {
            _ = try await missingArchClient.fetchLatestRelease()
            expect(false, "expected missingZipAsset for x86_64")
        } catch let err as UpdaterError {
            expect(err == .missingZipAsset(tag: "v0.2.0", arch: "x86_64"), "missingZipAsset error matches")
        } catch {
            expect(false, "unexpected error type: \(error)")
        }

        // 4. ReleaseInstaller sha256 + ditto extract + bundle validation + relaunch script
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("vista-updater-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        do {
            let appDir = tempRoot.appendingPathComponent("src/Vista.app", isDirectory: true)
            let contentsDir = appDir.appendingPathComponent("Contents", isDirectory: true)
            let macOSDir = contentsDir.appendingPathComponent("MacOS", isDirectory: true)
            try fm.createDirectory(at: macOSDir, withIntermediateDirectories: true)

            let execURL = macOSDir.appendingPathComponent("VistaApp")
            try "#!/bin/sh\nexit 0\n".write(to: execURL, atomically: true, encoding: .utf8)
            try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)

            let plist: [String: Any] = [
                "CFBundleIdentifier": "dev.vista.antigravity",
                "CFBundleExecutable": "VistaApp",
                "CFBundleShortVersionString": "0.2.0"
            ]
            let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
            try plistData.write(to: contentsDir.appendingPathComponent("Info.plist"))

            let zipURL = tempRoot.appendingPathComponent("Vista-0.2.0-macOS-arm64.zip")
            let dittoProc = Process()
            dittoProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
            dittoProc.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", appDir.path, zipURL.path]
            try dittoProc.run()
            dittoProc.waitUntilExit()
            expect(dittoProc.terminationStatus == 0, "ditto created test zip")

            let digest = try ReleaseInstaller.sha256Hex(of: zipURL)
            expect(digest.count == 64 && digest.allSatisfy({ $0.isHexDigit }), "sha256Hex produces 64 hex chars")

            let extractDir = tempRoot.appendingPathComponent("extracted", isDirectory: true)
            try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)
            try ReleaseInstaller.extractZip(at: zipURL, to: extractDir)
            let validatedApp = try ReleaseInstaller.locateAndValidateAppBundle(in: extractDir, expectedBundleIdentifier: "dev.vista.antigravity")
            expect(validatedApp.lastPathComponent == "Vista.app", "validated extracted Vista.app")
        } catch {
            expect(false, "installer test failed: \(error)")
        }

        let script = ReleaseInstaller.buildRelaunchScript(
            pid: 4242,
            currentAppPath: "/Applications/My Apps/Vista.app",
            newAppPath: "/tmp/staging/Vista.app",
            stagingPath: "/tmp/staging"
        )
        expect(script.contains("PID=4242"), "script waits for PID")
        expect(script.contains("'/Applications/My Apps/Vista.app'"), "script shell-quotes spaces")
        expect(script.contains("open -n \"$CURRENT\""), "script relaunches app")

        // 5. UpdateManager state transitions
        let suiteName = "vista.updater.test.\(UUID().uuidString)"
        let testDefaults = UserDefaults(suiteName: suiteName)!
        defer { testDefaults.removePersistentDomain(forName: suiteName) }

        let manager = UpdateManager(client: client, defaults: testDefaults, bundle: .main)
        await manager.checkForUpdates(silentIfUpToDateOrFailed: false)
        expect(manager.state.availableRelease?.tagName == "v0.2.0", "UpdateManager transitions to .available(v0.2.0)")

        print("PASS: testVistaUpdaterModule")
    }
}
