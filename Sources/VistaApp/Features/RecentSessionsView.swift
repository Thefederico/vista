import AppKit
import SwiftUI
import VistaCore

final class RecentSessionsUIState: ObservableObject {
    @Published var hoveredSessionId: String?
    @Published var copiedSessionId: String?
    private var copyResetTask: Task<Void, Never>?

    @MainActor
    func copyResumeCommand(_ command: String, for sessionId: String, reduceMotion: Bool) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        copyResetTask?.cancel()
        withAnimation(VistaMotion.hoverSnap(reduceMotion: reduceMotion)) {
            copiedSessionId = sessionId
        }
        copyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            withAnimation(VistaMotion.hoverSnap(reduceMotion: reduceMotion)) {
                if self.copiedSessionId == sessionId {
                    self.copiedSessionId = nil
                }
            }
        }
    }
}

struct RecentSessionsView: View {
    let sessions: [SessionTokenUsage]
    let includeCache: Bool
    let palette: VistaPalette

    @StateObject private var uiState = RecentSessionsUIState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: VistaSpacing.itemGap) {
            Text("RECENT SESSIONS")
                .font(VistaTypography.sectionHeader)
                .tracking(0.6)
                .foregroundStyle(palette.mute)

            if sessions.isEmpty {
                Text("No local sessions yet.")
                    .font(VistaTypography.bodyCompact)
                    .foregroundStyle(palette.mute)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(sessions.prefix(4)) { session in
                    let isHovered = uiState.hoveredSessionId == session.id
                    let isCopied = uiState.copiedSessionId == session.id
                    let resumeCommand = SessionLauncher.resumeCommand(for: session)
                    let canOpen = resumeCommand != nil
                    let tok = includeCache ? session.counts.total : session.counts.nonCachedTotal
                    let tokenHelp = "Total: \(VistaFormat.exactTokens(tok)) tokens (IN \(VistaFormat.exactTokens(session.counts.input)) · OUT \(VistaFormat.exactTokens(session.counts.output)) · CACHE \(VistaFormat.exactTokens(session.counts.cacheRead)))"

                    let mainRowContent = HStack(spacing: VistaSpacing.itemGap) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(session.title)
                                .font(VistaTypography.bodyCompact)
                                .fontWeight(.medium)
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if let model = session.primaryModel {
                                Text(VistaFormat.shortModelName(model))
                                    .font(VistaTypography.labelMicro)
                                    .foregroundStyle(palette.mute)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        Spacer()
                        if canOpen && isHovered {
                            Image(systemName: "terminal")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(palette.mute)
                        }
                        Text(VistaFormat.compactTokens(tok))
                            .font(VistaTypography.monoMetric)
                            .monospacedDigit()
                            .foregroundStyle(palette.accent)
                    }
                    .contentShape(Rectangle())

                    HStack(spacing: VistaSpacing.itemGap) {
                        if canOpen {
                            Button(action: {
                                SessionLauncher.openInDefaultTerminal(session)
                            }) {
                                mainRowContent
                            }
                            .buttonStyle(.plain)
                            .help("Click to open in default terminal · \(tokenHelp)")
                        } else {
                            mainRowContent
                                .help(tokenHelp)
                        }

                        if let resumeCommand {
                            Button(action: {
                                uiState.copyResumeCommand(resumeCommand, for: session.id, reduceMotion: reduceMotion)
                            }) {
                                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundStyle(isCopied ? palette.signal : palette.mute)
                                    .frame(width: 20, height: 20)
                                    .background(
                                        isCopied ? palette.signalSurface : (isHovered ? palette.elevated.opacity(0.8) : Color.clear),
                                        in: RoundedRectangle(cornerRadius: VistaRadius.sm)
                                    )
                                    .contentShape(RoundedRectangle(cornerRadius: VistaRadius.sm))
                            }
                            .buttonStyle(.plain)
                            .help(isCopied ? "Copied resume command" : "Copy resume command")
                            .accessibilityLabel(isCopied ? "Copied resume command" : "Copy resume command")
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 4)
                    .background(
                        isHovered ? palette.inset.opacity(0.6) : Color.clear,
                        in: RoundedRectangle(cornerRadius: VistaRadius.sm)
                    )
                    .contentShape(RoundedRectangle(cornerRadius: VistaRadius.sm))
                    .onHover { inside in
                        withAnimation(VistaMotion.hoverSnap(reduceMotion: reduceMotion)) {
                            if inside {
                                uiState.hoveredSessionId = session.id
                            } else if uiState.hoveredSessionId == session.id {
                                uiState.hoveredSessionId = nil
                            }
                        }
                    }
                }
            }
        }
        .vistaCard(palette: palette)
    }
}
