import SwiftUI
import VistaCore

struct RecentSessionsView: View {
    let sessions: [SessionTokenUsage]
    let includeCache: Bool
    let palette: VistaPalette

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
                    .padding(.vertical, 2)
                    .help("Total: \(VistaFormat.exactTokens(includeCache ? session.counts.total : session.counts.nonCachedTotal)) tokens (IN \(VistaFormat.exactTokens(session.counts.input)) · OUT \(VistaFormat.exactTokens(session.counts.output)) · CACHE \(VistaFormat.exactTokens(session.counts.cacheRead)))")
                }
            }
        }
        .vistaCard(palette: palette)
    }
}
