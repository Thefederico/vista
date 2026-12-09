import SwiftUI
import VistaCore

final class DailyChartUIState: ObservableObject {
    @Published var hoveredDay: Date?
}

struct DailyChartView: View {
    let points: [DailyTokenPoint]
    let includeCache: Bool
    let palette: VistaPalette

    @StateObject private var uiState = DailyChartUIState()

    private func value(for counts: TokenCounts) -> Int64 {
        includeCache ? counts.total : counts.nonCachedTotal
    }

    private var hasAnyData: Bool {
        points.contains { value(for: $0.counts) > 0 }
    }

    private var maxTokens: Int64 {
        max(1, points.map { value(for: $0.counts) }.max() ?? 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("7-DAY BURN")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(palette.mute)
                Spacer()
                if let hovered = uiState.hoveredDay, let pt = points.first(where: { $0.dayStart == hovered }), hasAnyData {
                    let v = value(for: pt.counts)
                    Text("\(pt.label): \(VistaFormat.compactTokens(v)) (\(VistaFormat.exactTokens(v)))")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.accent)
                } else {
                    Text(!hasAnyData ? "NO DATA" : "PEAK \(VistaFormat.compactTokens(maxTokens))")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.mute)
                }
            }

            if !hasAnyData {
                Text("No 7-day token activity recorded.")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.mute)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(points) { pt in
                        let v = value(for: pt.counts)
                        let ratio = Double(v) / Double(maxTokens)
                        let isHovered = uiState.hoveredDay == pt.dayStart
                        VStack(spacing: 4) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(palette.inset)
                                    .frame(height: 38)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(isHovered ? palette.accent : palette.signal.opacity(0.85))
                                    .frame(height: v > 0 ? max(3, 38 * ratio) : 2)
                            }
                            Text(String(pt.label.prefix(2)).uppercased())
                                .font(.system(size: 8, weight: .medium, design: .monospaced))
                                .foregroundStyle(isHovered ? palette.ink : palette.mute)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .help("\(pt.label): \(VistaFormat.exactTokens(v)) tokens (\(pt.counts.turns) turns)")
                        .onHover { inside in
                            if inside {
                                uiState.hoveredDay = pt.dayStart
                            } else if uiState.hoveredDay == pt.dayStart {
                                uiState.hoveredDay = nil
                            }
                        }
                    }
                }
            }
        }
        .padding(10)
        .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))
    }
}
