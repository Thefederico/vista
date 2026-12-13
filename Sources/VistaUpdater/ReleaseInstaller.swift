import CryptoKit
import Foundation

public struct DownloadedUpdate: Sendable {
    public let stagingDirectory: URL
    public let extractedAppURL: URL
    public let verifiedSHA256: String?

    public init(stagingDirectory: URL, extractedAppURL: URL, verifiedSHA256: String?) {
        self.stagingDirectory = stagingDirectory
        self.extractedAppURL = extractedAppURL
        self.verifiedSHA256 = verifiedSHA256
    }
}

public struct ReleaseInstaller: Sendable {
    public init() {}

    public func downloadAndStage(
        release: ReleaseInfo,
        client: GitHubReleaseClient,
        expectedBundleIdentifier: String? = "dev.vista.antigravity",
        progressHandler: (@Sendable (Double?) -> Void)? = nil
    ) async throws -> DownloadedUpdate {
        let fm = FileManager.default
        let stagingDir = fm.temporaryDirectory.appendingPathComponent("vista-update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        let zipURL = stagingDir.appendingPathComponent(release.zipAsset.name)
        let extractDir = stagingDir.appendingPathComponent("extracted", isDirectory: true)
        try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

        do {
            try await downloadFile(
                from: release.zipAsset.downloadURL,
                to: zipURL,
                expectedSize: release.zipAsset.size,
                progressHandler: progressHandler
            )

            var verifiedDigest: String?
            if let shaAsset = release.sha256Asset {
                let expected = try await client.fetchExpectedSHA256(for: shaAsset)
                let actual = try Self.sha256Hex(of: zipURL)
                guard expected == actual else {
                    throw UpdaterError.checksumMismatch(expected: expected, actual: actual)
                }
                verifiedDigest = actual
            }

            try Self.extractZip(at: zipURL, to: extractDir)
            let appURL = try Self.locateAndValidateAppBundle(
                in: extractDir,
                expectedBundleIdentifier: expectedBundleIdentifier
            )

            return DownloadedUpdate(
                stagingDirectory: stagingDir,
                extractedAppURL: appURL,
                verifiedSHA256: verifiedDigest
            )
        } catch {
            try? fm.removeItem(at: stagingDir)
            throw error
        }
    }

    public static func currentAppBundleURL(bundle: Bundle = .main) throws -> URL {
        let url = bundle.bundleURL
        guard url.pathExtension == "app" else {
            throw UpdaterError.notRunningFromAppBundle(url.path)
        }
        let parent = url.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            throw UpdaterError.destinationNotWritable(parent.path)
        }
        return url
    }

    public static func buildRelaunchScript(
        pid: Int32,
        currentAppPath: String,
        newAppPath: String,
        stagingPath: String
    ) -> String {
        let qPID = "\(pid)"
        let qCurrent = shellQuote(currentAppPath)
        let qNew = shellQuote(newAppPath)
        let qStaging = shellQuote(stagingPath)
        let backupPath = "\(currentAppPath).backup-\(pid)"
        let qBackup = shellQuote(backupPath)

        return """
        #!/bin/sh
        PID=\(qPID)
        CURRENT=\(qCurrent)
        NEW_APP=\(qNew)
        STAGING=\(qStaging)
        BACKUP=\(qBackup)

        # Wait up to 15 seconds for the running Vista process to exit
        i=0
        while kill -0 "$PID" 2>/dev/null && [ "$i" -lt 150 ]; do
            sleep 0.1
            i=$((i + 1))
        done

        if [ -e "$CURRENT" ]; then
            mv "$CURRENT" "$BACKUP" || exit 1
        fi

        if mv "$NEW_APP" "$CURRENT"; then
            rm -rf "$BACKUP" "$STAGING"
            open -n "$CURRENT"
        else
            if [ -e "$BACKUP" ] && [ ! -e "$CURRENT" ]; then
                mv "$BACKUP" "$CURRENT"
            fi
            rm -rf "$STAGING"
            exit 1
        fi
        """
    }

    public func scheduleInstallAndRelaunch(
        staged: DownloadedUpdate,
        targetAppURL: URL,
        pid: Int32 = ProcessInfo.processInfo.processIdentifier
    ) throws {
        let parent = targetAppURL.deletingLastPathComponent()
        guard FileManager.default.isWritableFile(atPath: parent.path) else {
            throw UpdaterError.destinationNotWritable(parent.path)
        }

        let scriptURL = staged.stagingDirectory.appendingPathComponent("install-and-relaunch.sh")
        let script = Self.buildRelaunchScript(
            pid: pid,
            currentAppPath: targetAppURL.path,
            newAppPath: staged.extractedAppURL.path,
            stagingPath: staged.stagingDirectory.path
        )
        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [scriptURL.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            throw UpdaterError.relaunchFailed(error.localizedDescription)
        }
    }

    public static func sha256Hex(of fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 65_536) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func extractZip(at zipURL: URL, to destinationDir: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", zipURL.path, destinationDir.path]
        let errPipe = Pipe()
        process.standardError = errPipe
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            let errText = String(data: errData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "ditto exited \(process.terminationStatus)"
            throw UpdaterError.extractionFailed(errText)
        }
    }

    public static func locateAndValidateAppBundle(
        in directory: URL,
        expectedBundleIdentifier: String?
    ) throws -> URL {
        let fm = FileManager.default
        let directCandidate = directory.appendingPathComponent("Vista.app", isDirectory: true)
        let appURL: URL
        if fm.fileExists(atPath: directCandidate.path) {
            appURL = directCandidate
        } else {
            let entries = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            guard let firstApp = entries.first(where: { $0.pathExtension == "app" }) else {
                throw UpdaterError.invalidAppBundle("No .app bundle found in archive.")
            }
            appURL = firstApp
        }

        let plistURL = appURL.appendingPathComponent("Contents/Info.plist")
        guard let plistData = try? Data(contentsOf: plistURL),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any] else {
            throw UpdaterError.invalidAppBundle("Missing or unreadable Contents/Info.plist.")
        }

        if let expectedBundleIdentifier {
            let actualID = plist["CFBundleIdentifier"] as? String
            guard actualID == expectedBundleIdentifier else {
                throw UpdaterError.invalidAppBundle("Unexpected bundle identifier: \(actualID ?? "nil").")
            }
        }

        guard let execName = plist["CFBundleExecutable"] as? String, !execName.isEmpty else {
            throw UpdaterError.invalidAppBundle("Missing CFBundleExecutable.")
        }
        let execURL = appURL.appendingPathComponent("Contents/MacOS/\(execName)")
        guard fm.isExecutableFile(atPath: execURL.path) else {
            throw UpdaterError.invalidAppBundle("Missing executable at Contents/MacOS/\(execName).")
        }

        return appURL
    }

    private func downloadFile(
        from url: URL,
        to destination: URL,
        expectedSize: Int64,
        progressHandler: (@Sendable (Double?) -> Void)?
    ) async throws {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 120)
        request.setValue("Vista-Updater", forHTTPHeaderField: "User-Agent")

        let (bytes, response) = try await URLSession.shared.bytes(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode ?? -1
            throw UpdaterError.invalidHTTPStatus(code)
        }

        let totalBytes = expectedSize > 0 ? expectedSize : response.expectedContentLength
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destination)
        defer { try? handle.close() }

        var buffer = Data()
        buffer.reserveCapacity(65_536)
        var received: Int64 = 0

        for try await byte in bytes {
            buffer.append(byte)
            received += 1
            if buffer.count >= 65_536 {
                try handle.write(contentsOf: buffer)
                buffer.removeAll(keepingCapacity: true)
                if totalBytes > 0 {
                    progressHandler?(min(1.0, Double(received) / Double(totalBytes)))
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
        }
        if totalBytes > 0 {
            progressHandler?(1.0)
        }
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }
}
