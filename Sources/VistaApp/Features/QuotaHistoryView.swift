import SwiftUI
import VistaCore

final class QuotaHistoryUIState: ObservableObject {
    @Published var hoveredIndex: Int?
}

struct QuotaHistoryView: View {
    let points: [QuotaHistoryPoint]
    let bucketId: String
    let palette: VistaPalette

    @StateObject private var uiState = QuotaHistoryUIState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let timeFormatter: DateFormatter = {
        let fmt = DateFormatter()
        fmt.dateStyle = .none
        fmt.timeStyle = .short
        return fmt
    }()

    private var filteredPoints: [QuotaHistoryPoint] {
        points
            .filter { $0.bucketId == bucketId }
            .sorted { $0.fetchedAt < $1.fetchedAt }
            .suffix(18)
            .map { $0 }
    }

    var body: some View {
        let series = filteredPoints
        VStack(alignment: .leading, spacing: VistaSpacing.itemGap) {
            HStack {
                Text("QUOTA HISTORY · SQLITE")
                    .font(VistaTypography.sectionHeader)
                    .tracking(0.6)
                    .foregroundStyle(palette.mute)
                Spacer()
                if let idx = uiState.hoveredIndex, series.indices.contains(idx) {
                    let pt = series[idx]
                    let pct = Int((pt.remainingFraction * 100.0).rounded())
                    Text("\(pct)% · \(Self.timeFormatter.string(from: pt.fetchedAt))")
                        .font(VistaTypography.labelMicro)
                        .monospacedDigit()
                        .foregroundStyle(palette.accent)
                } else {
                    Text(series.isEmpty ? "0 pts" : "\(series.count) pts")
                        .font(VistaTypography.labelMicro)
                        .monospacedDigit()
                        .foregroundStyle(palette.mute)
                }
            }

            if series.isEmpty {
                Text("No quota history recorded yet.")
                    .font(VistaTypography.bodyCompact)
                    .foregroundStyle(palette.mute)
                    .frame(maxWidth: .infinity, minHeight: 64, maxHeight: 64, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .bottom, spacing: 3) {
                        ForEach(Array(series.enumerated()), id: \.offset) { idx, pt in
                            let pct = Int((pt.remainingFraction * 100.0).rounded())
                            let barColor: Color = pct < 20 ? palette.danger : (pct < 45 ? palette.caution : palette.signal)
                            let isHovered = uiState.hoveredIndex == idx
                            RoundedRectangle(cornerRadius: VistaRadius.xs)
                                .fill(isHovered ? barColor : barColor.opacity(0.88))
                                .frame(minWidth: 10, maxWidth: 18)
                                .frame(height: max(4, CGFloat(pt.remainingFraction) * 32))
                                .help("\(pt.bucketName): \(pct)% at \(Self.timeFormatter.string(from: pt.fetchedAt))")
                                .onHover { inside in
                                    withAnimation(VistaMotion.hoverSnap(reduceMotion: reduceMotion)) {
                                        if inside {
                                            uiState.hoveredIndex = idx
                                        } else if uiState.hoveredIndex == idx {
                                            uiState.hoveredIndex = nil
                                        }
                                    }
                                }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(height: 36, alignment: .bottom)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .background(palette.inset, in: RoundedRectangle(cornerRadius: VistaRadius.sm))

                    if let first = series.first, let last = series.last {
                        HStack {
                            Text(Self.timeFormatter.string(from: first.fetchedAt))
                            Spacer()
                            Text(Self.timeFormatter.string(from: last.fetchedAt))
                        }
                        .font(VistaTypography.labelMicro)
                        .monospacedDigit()
                        .foregroundStyle(palette.mute.opacity(0.85))
                    }
                }
                .frame(minHeight: 64, maxHeight: 64, alignment: .bottom)
            }
        }
        .vistaCard(palette: palette)
    }
}
