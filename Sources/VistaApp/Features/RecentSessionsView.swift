import SwiftUI
import VistaCore

struct RecentSessionsView: View {
    let sessions: [SessionTokenUsage]
    let includeCache: Bool
    let palette: VistaPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("RECENT SESSIONS")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .tracking(0.8)
                .foregroundStyle(palette.mute)

            if sessions.isEmpty {
                Text("No local sessions found.")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.mute)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                ForEach(sessions.prefix(4)) { session in
                    HStack(spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(session.title)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if let model = session.primaryModel {
                                Text(VistaFormat.shortModelName(model))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundStyle(palette.mute)
                            }
                        }
                        Spacer()
                        let tok = includeCache ? session.counts.total : session.counts.nonCachedTotal
                        Text(VistaFormat.compactTokens(tok))
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.accent)
                    }
                    .padding(.vertical, 2)
                    .help("Total: \(VistaFormat.exactTokens(includeCache ? session.counts.total : session.counts.nonCachedTotal)) tokens (IN \(VistaFormat.exactTokens(session.counts.input)) · OUT \(VistaFormat.exactTokens(session.counts.output)) · CACHE \(VistaFormat.exactTokens(session.counts.cacheRead)))")
                }
            }
        }
        .padding(10)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))
    }
}
