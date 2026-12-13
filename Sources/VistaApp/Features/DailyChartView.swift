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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        VStack(alignment: .leading, spacing: VistaSpacing.itemGap) {
            HStack {
                Text("7-DAY BURN")
                    .font(VistaTypography.sectionHeader)
                    .tracking(0.6)
                    .foregroundStyle(palette.mute)
                Spacer()
                if let hovered = uiState.hoveredDay, let pt = points.first(where: { $0.dayStart == hovered }), hasAnyData {
                    let v = value(for: pt.counts)
                    Text("\(pt.label): \(VistaFormat.compactTokens(v)) (\(VistaFormat.exactTokens(v)))")
                        .font(VistaTypography.labelMicro)
                        .monospacedDigit()
                        .foregroundStyle(palette.accent)
                } else {
                    Text(!hasAnyData ? "NO DATA" : "PEAK \(VistaFormat.compactTokens(maxTokens))")
                        .font(VistaTypography.labelMicro)
                        .monospacedDigit()
                        .foregroundStyle(palette.mute)
                }
            }

            if !hasAnyData {
                Text("No 7-day token activity recorded.")
                    .font(VistaTypography.bodyCompact)
                    .foregroundStyle(palette.mute)
                    .frame(maxWidth: .infinity, minHeight: 84, maxHeight: 84, alignment: .leading)
            } else {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(points) { pt in
                        let v = value(for: pt.counts)
                        let ratio = Double(v) / Double(maxTokens)
                        let isHovered = uiState.hoveredDay == pt.dayStart
                        VStack(spacing: 4) {
                            ZStack(alignment: .bottom) {
                                RoundedRectangle(cornerRadius: VistaRadius.sm)
                                    .fill(palette.inset)
                                    .frame(height: 60)
                                RoundedRectangle(cornerRadius: VistaRadius.sm)
                                    .fill(isHovered ? palette.accent : palette.primaryContainer)
                                    .frame(height: v > 0 ? max(3, 60 * ratio) : 2)
                            }
                            Text(String(pt.label.prefix(2)).uppercased())
                                .font(VistaTypography.labelMicro)
                                .foregroundStyle(isHovered ? palette.ink : palette.mute)
                        }
                        .frame(maxWidth: .infinity)
                        .contentShape(Rectangle())
                        .help("\(pt.label): \(VistaFormat.exactTokens(v)) tokens (\(pt.counts.turns) turns)")
                        .onHover { inside in
                            withAnimation(VistaMotion.hoverSnap(reduceMotion: reduceMotion)) {
                                if inside {
                                    uiState.hoveredDay = pt.dayStart
                                } else if uiState.hoveredDay == pt.dayStart {
                                    uiState.hoveredDay = nil
                                }
                            }
                        }
                    }
                }
                .frame(minHeight: 84, maxHeight: 84, alignment: .bottom)
            }
        }
        .vistaCard(palette: palette)
    }
}
