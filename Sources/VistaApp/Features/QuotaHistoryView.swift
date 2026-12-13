import SwiftUI
import VistaCore

struct QuotaHistoryView: View {
    let points: [QuotaHistoryPoint]
    let bucketId: String
    let palette: VistaPalette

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
        if !series.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("QUOTA HISTORY · SQLITE")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .tracking(0.8)
                        .foregroundStyle(palette.mute)
                    Spacer()
                    Text("\(series.count) pts")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundStyle(palette.mute)
                }

                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(series.enumerated()), id: \.offset) { _, pt in
                        let pct = Int((pt.remainingFraction * 100.0).rounded())
                        let barColor: Color = pct < 20 ? palette.danger : (pct < 45 ? palette.accent : palette.signal)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(barColor.opacity(0.88))
                            .frame(minWidth: 10, maxWidth: 18)
                            .frame(height: max(4, CGFloat(pt.remainingFraction) * 26))
                            .help("\(pt.bucketName): \(pct)% at \(Self.timeFormatter.string(from: pt.fetchedAt))")
                    }
                    Spacer(minLength: 0)
                }
                .frame(height: 28, alignment: .bottom)
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
                .background(palette.inset, in: RoundedRectangle(cornerRadius: 4))

                if let first = series.first, let last = series.last {
                    HStack {
                        Text(Self.timeFormatter.string(from: first.fetchedAt))
                        Spacer()
                        Text(Self.timeFormatter.string(from: last.fetchedAt))
                    }
                    .font(.system(size: 8, design: .monospaced))
                    .foregroundStyle(palette.mute.opacity(0.8))
                }
            }
            .padding(10)
            .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))
        }
    }
}
