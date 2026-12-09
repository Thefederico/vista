import Foundation

public enum VistaFormat {
    public static func compactTokens(_ count: Int64) -> String {
        let absVal = abs(count)
        let sign = count < 0 ? "-" : ""
        switch absVal {
        case 1_000_000_000...:
            return String(format: "%@%.2fB", sign, Double(absVal) / 1_000_000_000.0)
        case 1_000_000...:
            return String(format: "%@%.1fM", sign, Double(absVal) / 1_000_000.0)
        case 1_000...:
            return String(format: "%@%.1fK", sign, Double(absVal) / 1_000.0)
        default:
            return "\(count)"
        }
    }

    public static func exactTokens(_ count: Int64) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: count)) ?? "\(count)"
    }

    public static func countdown(until target: Date?, now: Date = Date()) -> String {
        guard let target else { return "—" }
        let diff = Int(target.timeIntervalSince(now))
        if diff <= 0 { return "Resetting" }
        let days = diff / 86_400
        let hours = (diff % 86_400) / 3_600
        let mins = (diff % 3_600) / 60
        if days > 0 {
            return "\(days)d \(hours)h"
        } else if hours > 0 {
            return "\(hours)h \(mins)m"
        } else {
            return "\(max(1, mins))m"
        }
    }

    public static func shortModelName(_ raw: String) -> String {
        var s = raw
            .replacingOccurrences(of: "gemini-4-", with: "G4 ")
            .replacingOccurrences(of: "claude-", with: "Claude ")
            .replacingOccurrences(of: "-medium", with: " Med")
            .replacingOccurrences(of: "-high", with: " High")
            .replacingOccurrences(of: "-low", with: " Low")
        for word in ["hydrogen", "neon", "carbon", "argon", "opus", "sonnet", "haiku"] {
            s = s.replacingOccurrences(of: word, with: word.capitalized)
        }
        return s
    }
}
