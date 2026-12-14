import Foundation
#if canImport(AppKit)
import AppKit
#endif

public struct SessionLaunchPlan: Equatable, Sendable {
    public let command: String
    public let workingDirectory: String?
    public let scriptContents: String

    public init(command: String, workingDirectory: String?, scriptContents: String) {
        self.command = command
        self.workingDirectory = workingDirectory
        self.scriptContents = scriptContents
    }
}

public enum SessionLauncher {
    public static func canOpen(_ session: SessionTokenUsage) -> Bool {
        launchPlan(for: session) != nil
    }

    public static func launchPlan(
        for session: SessionTokenUsage,
        fileManager: FileManager = .default
    ) -> SessionLaunchPlan? {
        guard let providerId = session.providerId else { return nil }
        let sessionId = session.conversationId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !sessionId.isEmpty, !sessionId.contains("::") else { return nil }

        let command: String
        switch providerId {
        case .claudeCode:
            command = "claude --resume \(shellQuote(sessionId))"
        case .opencode:
            command = "opencode -s \(shellQuote(sessionId))"
        case .antigravity:
            command = "agy --resume \(shellQuote(sessionId))"
        }

        let validDir: String?
        if let rawDir = session.workingDirectory?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawDir.isEmpty {
            var isDirectory: ObjCBool = false
            if fileManager.fileExists(atPath: rawDir, isDirectory: &isDirectory), isDirectory.boolValue {
                validDir = rawDir
            } else {
                validDir = nil
            }
        } else {
            validDir = nil
        }

        var lines = [
            "#!/bin/zsh -il",
            "rm -f -- \"$0\""
        ]
        if let validDir {
            lines.append("cd \(shellQuote(validDir))")
        }
        lines.append("exec \(command)")

        return SessionLaunchPlan(
            command: command,
            workingDirectory: validDir,
            scriptContents: lines.joined(separator: "\n") + "\n"
        )
    }

    public static func resumeCommand(
        for session: SessionTokenUsage,
        fileManager: FileManager = .default
    ) -> String? {
        guard let plan = launchPlan(for: session, fileManager: fileManager) else { return nil }
        if let validDir = plan.workingDirectory {
            return "cd \(shellQuote(validDir)) && \(plan.command)"
        }
        return plan.command
    }

    public static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public static func createLaunchScript(
        for plan: SessionLaunchPlan,
        directory: URL? = nil,
        fileManager: FileManager = .default
    ) throws -> URL {
        let baseDir = directory ?? fileManager.temporaryDirectory
        let scriptURL = baseDir.appendingPathComponent("vista-session-\(UUID().uuidString).command")
        try plan.scriptContents.write(to: scriptURL, atomically: true, encoding: .utf8)
        try fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)
        return scriptURL
    }

    @discardableResult
    public static func openInDefaultTerminal(_ session: SessionTokenUsage) -> Bool {
        guard let plan = launchPlan(for: session) else { return false }
        guard let scriptURL = try? createLaunchScript(for: plan) else { return false }
        #if canImport(AppKit)
        return NSWorkspace.shared.open(scriptURL)
        #else
        return false
        #endif
    }
}
