import SwiftUI
import VistaCore

final class DailyChartUIState: ObservableObject {
    @Published var hoveredDay: Date?
}

struct DailyChartView: View {
    let points: [DailyTokenPoint]
    let palette: VistaPalette

    @ObservedObject private var uiState = DailyChartUIState()

    private var maxTokens: Int64 {
        max(1, points.map(\.counts.total).max() ?? 1)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("7-DAY BURN")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .tracking(0.8)
                    .foregroundStyle(palette.mute)
                Spacer()
                if let hovered = uiState.hoveredDay, let pt = points.first(where: { $0.dayStart == hovered }) {
                    Text("\(pt.label): \(VistaFormat.compactTokens(pt.counts.total))")
                        .font(.system(size: 10, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.accent)
                } else {
                    Text(points.isEmpty ? "NO DATA" : "PEAK \(VistaFormat.compactTokens(maxTokens))")
                        .font(.system(size: 9, weight: .medium, design: .monospaced))
                        .foregroundStyle(palette.mute)
                }
            }

            if points.isEmpty {
                Text("No 7-day token activity recorded.")
                    .font(.system(size: 11))
                    .foregroundStyle(palette.mute)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(points) { pt in
                        let ratio = Double(pt.counts.total) / Double(maxTokens)
                        let isHovered = uiState.hoveredDay == pt.dayStart
                        VStack(spacing: 4) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(palette.inset)
                                    .frame(height: 38)
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(isHovered ? palette.accent : palette.signal.opacity(0.85))
                                    .frame(height: pt.counts.total > 0 ? max(3, 38 * ratio) : 2)
                            }
                            Text(String(pt.label.prefix(2)).uppercased())
                                .font(.system(size: 8, weight: .medium, design: .monospaced))
                                .foregroundStyle(isHovered ? palette.ink : palette.mute)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .onHover { inside in
                            uiState.hoveredDay = inside ? pt.dayStart : nil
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
