import AppKit
import VistaCore

enum LowQuotaBadge {
    static let warningThreshold = 0.20

    static func shouldShowWarning(snapshot: QuotaSnapshot?, enabled: Bool) -> Bool {
        guard enabled, let lowest = snapshot?.lowestFraction else { return false }
        return Int((lowest * 100.0).rounded()) < 20
    }

    static func renderStatusIcon(fraction: Double, showWarningDot: Bool) -> NSImage {
        let size = NSSize(width: showWarningDot ? 20 : 17, height: 17)
        let image = NSImage(size: size, flipped: false) { rect in
            let center = NSPoint(x: 8.5, y: rect.midY)
            let radius: CGFloat = 6.0

            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 225, endAngle: -45, clockwise: true)
            track.lineWidth = 2.0
            track.lineCapStyle = .round
            NSColor.labelColor.withAlphaComponent(0.28).setStroke()
            track.stroke()

            let clamped = min(max(fraction, 0.0), 1.0)
            if clamped > 0.01 {
                let sweep = 270.0 * clamped
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: radius, startAngle: 225, endAngle: 225 - sweep, clockwise: true)
                arc.lineWidth = 2.2
                arc.lineCapStyle = .round
                NSColor.labelColor.setStroke()
                arc.stroke()
            }

            let dotRect = NSRect(x: center.x - 1.5, y: center.y - 1.5, width: 3, height: 3)
            NSColor.labelColor.setFill()
            NSBezierPath(ovalIn: dotRect).fill()

            if showWarningDot {
                let badgeRect = NSRect(x: 14.5, y: rect.maxY - 5.5, width: 4.5, height: 4.5)
                NSColor.systemRed.setFill()
                NSBezierPath(ovalIn: badgeRect).fill()
            }
            return true
        }
        image.isTemplate = !showWarningDot
        return image
    }
}
