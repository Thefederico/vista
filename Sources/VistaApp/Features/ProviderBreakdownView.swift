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
            VStack(alignment: .leading, spacing: 6) {
                Text("BY PROVIDER · \(window.label)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(palette.mute)

                ForEach(items, id: \.id) { item in
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Text(item.name)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(palette.ink)
                            if item.isAlpha {
                                Text("ALPHA")
                                    .font(.system(size: 7, weight: .bold, design: .monospaced))
                                    .padding(.horizontal, 3)
                                    .padding(.vertical, 1)
                                    .background(palette.accent.opacity(0.2), in: RoundedRectangle(cornerRadius: 2))
                                    .foregroundStyle(palette.accent)
                            }
                        }
                        .frame(width: 120, alignment: .leading)

                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 2).fill(palette.inset)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(item.isAlpha ? palette.accent.opacity(0.8) : palette.signal.opacity(0.85))
                                    .frame(width: item.tokens > 0 ? max(3, geo.size.width * (Double(item.tokens) / Double(maxVal))) : 0)
                            }
                        }
                        .frame(height: 5)

                        Text(VistaFormat.compactTokens(item.tokens))
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .foregroundStyle(palette.mute)
                            .frame(width: 48, alignment: .trailing)
                    }
                }
            }
            .padding(10)
            .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))
        }
    }
}
