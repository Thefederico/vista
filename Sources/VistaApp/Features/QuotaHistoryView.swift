import SwiftUI
import VistaCore

struct QuotaHistoryView: View {
    let points: [QuotaHistoryPoint]
    let palette: VistaPalette

    private var gemini5hPoints: [QuotaHistoryPoint] {
        points
            .filter { $0.bucketId == "gemini-5h" }
            .sorted { $0.fetchedAt < $1.fetchedAt }
            .suffix(18)
            .map { $0 }
    }

    var body: some View {
        let series = gemini5hPoints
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
                            .frame(maxWidth: .infinity)
                            .frame(height: max(4, CGFloat(pt.remainingFraction) * 26))
                            .help("\(pt.bucketName): \(pct)% at \(formattedTime(pt.fetchedAt))")
                    }
                }
                .frame(height: 28, alignment: .bottom)
                .padding(.horizontal, 4)
                .padding(.vertical, 4)
                .background(palette.inset, in: RoundedRectangle(cornerRadius: 4))
            }
            .padding(10)
            .background(palette.panel, in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(palette.border, lineWidth: 1))
        }
    }

    private func formattedTime(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateStyle = .none
        fmt.timeStyle = .short
        return fmt.string(from: date)
    }
}
