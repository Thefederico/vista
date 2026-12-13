import SwiftUI
import VistaCore

final class RecentSessionsUIState: ObservableObject {
    @Published var hoveredSessionId: String?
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
                    HStack(spacing: VistaSpacing.itemGap) {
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
                        let tok = includeCache ? session.counts.total : session.counts.nonCachedTotal
                        Text(VistaFormat.compactTokens(tok))
                            .font(VistaTypography.monoMetric)
                            .monospacedDigit()
                            .foregroundStyle(palette.accent)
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
                    .help("Total: \(VistaFormat.exactTokens(includeCache ? session.counts.total : session.counts.nonCachedTotal)) tokens (IN \(VistaFormat.exactTokens(session.counts.input)) · OUT \(VistaFormat.exactTokens(session.counts.output)) · CACHE \(VistaFormat.exactTokens(session.counts.cacheRead)))")
                }
            }
        }
        .vistaCard(palette: palette)
    }
}
