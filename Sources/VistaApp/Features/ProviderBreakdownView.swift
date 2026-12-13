import SwiftUI
import VistaCore

struct ProviderBreakdownView: View {
    let snapshots: [ProviderID: ProviderSnapshot]
    let window: TokenWindow
    let includeCache: Bool
    let palette: VistaPalette

    private var rows: [(id: ProviderID, name: String, isAlpha: Bool, tokens: Int64)] {
        ProviderID.allCases.compactMap { pid in
            guard let snap = snapshots[pid] else { return nil }
            let counts: TokenCounts
            switch window {
            case .today: counts = snap.tokens.today
            case .sevenDays: counts = snap.tokens.last7Days
            case .allTime: counts = snap.tokens.allTime
            }
            let val = includeCache ? counts.total : counts.nonCachedTotal
            return (pid, snap.capabilities.displayName, snap.capabilities.isAlpha, val)
        }
    }

    var body: some View {
        let items = rows
        let maxVal = max(1, items.map(\.tokens).max() ?? 1)
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: VistaSpacing.itemGap) {
                Text("BY PROVIDER · \(window.label.uppercased())")
                    .font(VistaTypography.sectionHeader)
                    .tracking(0.6)
                    .foregroundStyle(palette.mute)

                ForEach(items, id: \.id) { item in
                    HStack(spacing: VistaSpacing.itemGap) {
                        HStack(spacing: 6) {
                            ProviderMarkView(provider: item.id, palette: palette, size: 16)
                            Text(item.name)
                                .font(VistaTypography.bodyCompact)
                                .foregroundStyle(palette.ink)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            if item.isAlpha {
                                Text("ALPHA")
                                    .font(VistaTypography.labelMicro)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(palette.alphaSurface, in: Capsule())
                                    .foregroundStyle(palette.alpha)
                            }
                        }
                        .frame(width: 142, alignment: .leading)

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(palette.inset)
                                Capsule()
                                    .fill(item.isAlpha ? palette.alpha.opacity(0.85) : palette.primaryContainer)
                                    .frame(width: item.tokens > 0 ? max(4, geo.size.width * (Double(item.tokens) / Double(maxVal))) : 0)
                            }
                        }
                        .frame(height: 6)

                        Text(VistaFormat.compactTokens(item.tokens))
                            .font(VistaTypography.monoMetric)
                            .monospacedDigit()
                            .foregroundStyle(palette.mute)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
            }
            .vistaCard(palette: palette)
        }
    }
}
