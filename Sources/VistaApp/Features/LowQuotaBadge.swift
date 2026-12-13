import AppKit
import VistaCore

enum MenuBarIconState {
    case quota(fraction: Double, showWarningDot: Bool)
    case offline
    case syncing
}

enum LowQuotaBadge {
    static let warningThreshold = 0.20

    static func shouldShowWarning(snapshot: QuotaSnapshot?, enabled: Bool) -> Bool {
        guard enabled, let lowest = snapshot?.lowestFraction else { return false }
        return Int((lowest * 100.0).rounded()) < 20
    }

    static func renderStatusIcon(fraction: Double, showWarningDot: Bool) -> NSImage {
        renderStatusIcon(state: .quota(fraction: fraction, showWarningDot: showWarningDot))
    }

    static func renderStatusIcon(state: MenuBarIconState) -> NSImage {
        let showWarningDot: Bool
        switch state {
        case .quota(_, let warn): showWarningDot = warn
        case .offline, .syncing: showWarningDot = false
        }

        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: true) { _ in
            let ink = NSColor.labelColor

            switch state {
            case .quota(let fraction, let warn):
                let clamped = min(max(fraction, 0.0), 1.0)
                if warn {
                    drawNotchedFrameWithGap(color: ink)
                    let dotRect = NSRect(x: 15.0 - 2.2, y: 3.2 - 2.2, width: 4.4, height: 4.4)
                    NSColor.systemRed.setFill()
                    NSBezierPath(ovalIn: dotRect).fill()
                } else {
                    drawNotchedFrame(color: ink)
                }
                let barWidth = max(2.0, 9.0 * clamped)
                let barRect = NSRect(x: 4.5, y: 10.25, width: barWidth, height: 2.25)
                let barPath = NSBezierPath(roundedRect: barRect, xRadius: 1.125, yRadius: 1.125)
                ink.setFill()
                barPath.fill()

            case .offline:
                drawNotchedFrame(color: ink.withAlphaComponent(0.55))
                let cross = NSBezierPath()
                cross.move(to: NSPoint(x: 7.2, y: 10.2))
                cross.line(to: NSPoint(x: 10.8, y: 13.2))
                cross.move(to: NSPoint(x: 10.8, y: 10.2))
                cross.line(to: NSPoint(x: 7.2, y: 13.2))
                cross.lineWidth = 1.75
                cross.lineCapStyle = .round
                ink.setStroke()
                cross.stroke()

            case .syncing:
                drawNotchedFrame(color: ink)
                let dots: [(x: CGFloat, alpha: CGFloat)] = [(6.2, 1.0), (9.0, 0.6), (11.8, 0.3)]
                for dot in dots {
                    let dotRect = NSRect(x: dot.x - 1.1, y: 11.4 - 1.1, width: 2.2, height: 2.2)
                    ink.withAlphaComponent(dot.alpha).setFill()
                    NSBezierPath(ovalIn: dotRect).fill()
                }
            }
            return true
        }
        image.isTemplate = !showWarningDot
        return image
    }

    private static func drawNotchedFrame(color: NSColor) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 2, y: 5))
        path.curve(to: NSPoint(x: 4, y: 3), controlPoint1: NSPoint(x: 2, y: 3.89543), controlPoint2: NSPoint(x: 2.89543, y: 3))
        path.line(to: NSPoint(x: 6.4, y: 3))
        path.line(to: NSPoint(x: 9.0, y: 5.8))
        path.line(to: NSPoint(x: 11.6, y: 3))
        path.line(to: NSPoint(x: 14, y: 3))
        path.curve(to: NSPoint(x: 16, y: 5), controlPoint1: NSPoint(x: 15.1046, y: 3), controlPoint2: NSPoint(x: 16, y: 3.89543))
        path.line(to: NSPoint(x: 16, y: 13))
        path.curve(to: NSPoint(x: 14, y: 15), controlPoint1: NSPoint(x: 16, y: 14.1046), controlPoint2: NSPoint(x: 15.1046, y: 15))
        path.line(to: NSPoint(x: 4, y: 15))
        path.curve(to: NSPoint(x: 2, y: 13), controlPoint1: NSPoint(x: 2.89543, y: 15), controlPoint2: NSPoint(x: 2, y: 14.1046))
        path.close()
        path.lineWidth = 1.75
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.setStroke()
        path.stroke()
    }

    private static func drawNotchedFrameWithGap(color: NSColor) {
        let top = NSBezierPath()
        top.move(to: NSPoint(x: 2, y: 5))
        top.curve(to: NSPoint(x: 4, y: 3), controlPoint1: NSPoint(x: 2, y: 3.89543), controlPoint2: NSPoint(x: 2.89543, y: 3))
        top.line(to: NSPoint(x: 6.4, y: 3))
        top.line(to: NSPoint(x: 9.0, y: 5.8))
        top.line(to: NSPoint(x: 11.6, y: 3))
        top.line(to: NSPoint(x: 12.5, y: 3))
        top.lineWidth = 1.75
        top.lineCapStyle = .round
        top.lineJoinStyle = .round
        color.setStroke()
        top.stroke()

        let body = NSBezierPath()
        body.move(to: NSPoint(x: 16, y: 6.8))
        body.line(to: NSPoint(x: 16, y: 13))
        body.curve(to: NSPoint(x: 14, y: 15), controlPoint1: NSPoint(x: 16, y: 14.1046), controlPoint2: NSPoint(x: 15.1046, y: 15))
        body.line(to: NSPoint(x: 4, y: 15))
        body.curve(to: NSPoint(x: 2, y: 13), controlPoint1: NSPoint(x: 2.89543, y: 15), controlPoint2: NSPoint(x: 2, y: 14.1046))
        body.line(to: NSPoint(x: 2, y: 5))
        body.lineWidth = 1.75
        body.lineCapStyle = .round
        body.lineJoinStyle = .round
        color.setStroke()
        body.stroke()
    }
}
