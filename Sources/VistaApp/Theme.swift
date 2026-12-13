import AppKit
import SwiftUI
import VistaCore

// MARK: - Design Tokens (Vista — macOS Menu Bar Design System)

enum VistaSpacing {
    static let micro: CGFloat = 4
    static let itemGap: CGFloat = 8
    static let cardPad: CGFloat = 12
    static let popoverGutter: CGFloat = 12
    static let sectionGap: CGFloat = 12
    static let popoverWidth: CGFloat = 376
    static let headerHeight: CGFloat = 32
    static let segmentedHeight: CGFloat = 28
    static let footerHeight: CGFloat = 32
}

enum VistaRadius {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 6
    static let regular: CGFloat = 8
    static let md: CGFloat = 10
    static let lg: CGFloat = 12
    static let full: CGFloat = 9999
}

enum VistaTypography {
    /// 28pt Bold SF Pro, tabular numerals — hero token count
    static let heroMetric = Font.system(size: 28, weight: .bold, design: .default)
    /// 15pt Semibold SF Pro — active scope / header title
    static let titleScope = Font.system(size: 15, weight: .semibold, design: .default)
    /// 11pt Semibold SF Pro — uppercase section headers & window labels
    static let sectionHeader = Font.system(size: 11, weight: .semibold, design: .default)
    /// 13pt Medium SF Pro — primary body
    static let bodyMd = Font.system(size: 13, weight: .medium, design: .default)
    /// 12pt Regular SF Pro — model rows, sessions, settings
    static let bodyCompact = Font.system(size: 12, weight: .regular, design: .default)
    /// 12pt Semibold SF Pro — prominent labels
    static let labelLg = Font.system(size: 12, weight: .semibold, design: .default)
    /// 11pt Medium SF Pro — secondary labels & segmented items
    static let labelSm = Font.system(size: 11, weight: .medium, design: .default)
    /// 10pt Semibold SF Mono — micro badges, footer metadata, chart axes
    static let labelMicro = Font.system(size: 10, weight: .semibold, design: .monospaced)
    /// 12pt Semibold SF Mono — tabular numeric metrics
    static let monoMetric = Font.system(size: 12, weight: .semibold, design: .monospaced)
}

enum VistaMotion {
    static func hoverSnap(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.08)
    }

    static func stateChange(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .timingCurve(0.2, 0, 0, 1, duration: 0.12)
    }

    static func progressFill(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .timingCurve(0.2, 0, 0, 1, duration: 0.24)
    }
}

// MARK: - Palette

struct VistaPalette {
    // Surfaces & Elevation
    let bg: Color
    let panel: Color            // Level 1: surface-container-low (Light) / surface-container (Dark)
    let inset: Color            // Level 2: surface-container-high (tracks, segmented bg)
    let elevated: Color         // Level 3: surface-container-lowest (Light) / highest (Dark)

    // Ink & Borders
    let ink: Color              // on-surface
    let mute: Color             // on-surface-variant
    let border: Color           // outline-variant @ 50%

    // Brand Accent (Optical Sapphire)
    let accent: Color           // primary
    let accentInk: Color        // on-primary
    let primaryContainer: Color // #1D5B8E
    let onPrimaryContainer: Color
    let secondaryContainer: Color
    let onSecondaryContainer: Color

    // Semantic Quota & Status
    let signal: Color           // healthy (>=45%)
    let signalSurface: Color    // healthy-surface
    let caution: Color          // caution (<45%)
    let cautionSurface: Color   // caution-surface
    let danger: Color           // critical (<20%) / error
    let dangerSurface: Color    // critical-surface / error-container
    let alpha: Color            // alpha / local
    let alphaSurface: Color     // alpha-surface

    let isGlass: Bool

    static func forTheme(_ theme: VisualTheme) -> VistaPalette {
        switch theme {
        case .instrument:
            return VistaPalette(
                bg: Color(hex: 0x111417),
                panel: Color(hex: 0x1D2023),
                inset: Color(hex: 0x282A2E),
                elevated: Color(hex: 0x323539),
                ink: Color(hex: 0xE1E2E7),
                mute: Color(hex: 0xC1C7D0),
                border: Color(hex: 0x41474F).opacity(0.50),
                accent: Color(hex: 0x9BCAFF),
                accentInk: Color(hex: 0x003256),
                primaryContainer: Color(hex: 0x1D5B8E),
                onPrimaryContainer: Color(hex: 0xABD2FF),
                secondaryContainer: Color(hex: 0x36485D),
                onSecondaryContainer: Color(hex: 0xA4B7CF),
                signal: Color(hex: 0x22C55E),
                signalSurface: Color(hex: 0x15803D).opacity(0.22),
                caution: Color(hex: 0xF59E0B),
                cautionSurface: Color(hex: 0xB45309).opacity(0.24),
                danger: Color(hex: 0xFFB4AB),
                dangerSurface: Color(hex: 0x93000A).opacity(0.55),
                alpha: Color(hex: 0xA5B4FC),
                alphaSurface: Color(hex: 0x4F46E5).opacity(0.26),
                isGlass: false
            )

        case .glass:
            return VistaPalette(
                bg: Color.adaptive(light: 0xF8F9FE, dark: 0x111417).opacity(0.82),
                panel: Color.adaptive(light: 0xF3F3F8, dark: 0x1D2023).opacity(0.76),
                inset: Color.adaptive(light: 0xE7E8ED, dark: 0x282A2E).opacity(0.80),
                elevated: Color.adaptive(light: 0xFFFFFF, dark: 0x323539).opacity(0.92),
                ink: Color.adaptive(light: 0x191C1F, dark: 0xE1E2E7),
                mute: Color.adaptive(light: 0x41474F, dark: 0xC1C7D0),
                border: Color.adaptive(light: 0xC1C7D0, dark: 0x41474F).opacity(0.50),
                accent: Color.adaptive(light: 0x004370, dark: 0x9BCAFF),
                accentInk: Color.adaptive(light: 0xFFFFFF, dark: 0x003256),
                primaryContainer: Color(hex: 0x1D5B8E),
                onPrimaryContainer: Color(hex: 0xABD2FF),
                secondaryContainer: Color.adaptive(light: 0xCEE1FB, dark: 0x36485D),
                onSecondaryContainer: Color.adaptive(light: 0x52647A, dark: 0xA4B7CF),
                signal: Color.adaptive(light: 0x15803D, dark: 0x22C55E),
                signalSurface: Color.adaptive(light: 0xDCFCE7, dark: 0x15803D, darkAlpha: 0.22),
                caution: Color.adaptive(light: 0xB45309, dark: 0xF59E0B),
                cautionSurface: Color.adaptive(light: 0xFEF3C7, dark: 0xB45309, darkAlpha: 0.24),
                danger: Color.adaptive(light: 0xBA1A1A, dark: 0xFFB4AB),
                dangerSurface: Color.adaptive(light: 0xFFDAD6, dark: 0x93000A, darkAlpha: 0.55),
                alpha: Color.adaptive(light: 0x4F46E5, dark: 0xA5B4FC),
                alphaSurface: Color.adaptive(light: 0xE0E7FF, dark: 0x4F46E5, darkAlpha: 0.26),
                isGlass: true
            )
        }
    }
}

// MARK: - Color Helpers

private extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, opacity: alpha)
    }

    static func adaptive(
        light: UInt32,
        lightAlpha: Double = 1.0,
        dark: UInt32,
        darkAlpha: Double = 1.0
    ) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let hex = isDark ? dark : light
            let alpha = isDark ? darkAlpha : lightAlpha
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return NSColor(red: r, green: g, blue: b, alpha: alpha)
        })
    }
}

// MARK: - Reusable Card Surface Modifier

struct VistaCardModifier: ViewModifier {
    let palette: VistaPalette
    var borderColor: Color? = nil

    func body(content: Content) -> some View {
        content
            .padding(VistaSpacing.cardPad)
            .background(palette.panel, in: RoundedRectangle(cornerRadius: VistaRadius.md))
            .overlay(
                RoundedRectangle(cornerRadius: VistaRadius.md)
                    .stroke(borderColor ?? palette.border, lineWidth: 1)
            )
    }
}

extension View {
    func vistaCard(palette: VistaPalette, borderColor: Color? = nil) -> some View {
        modifier(VistaCardModifier(palette: palette, borderColor: borderColor))
    }
}

// MARK: - Brand Mark ("El Mirador Óptico")

struct VistaMarkView: View {
    let strokeColor: Color
    let barColor: Color
    var size: CGFloat = 16

    var body: some View {
        Canvas { context, canvasSize in
            let sx = canvasSize.width / 24.0
            let sy = canvasSize.height / 24.0
            let s = min(sx, sy)

            var frame = Path()
            frame.move(to: CGPoint(x: 3 * s, y: 6.5 * s))
            frame.addCurve(
                to: CGPoint(x: 5.5 * s, y: 4 * s),
                control1: CGPoint(x: 3 * s, y: 5.11929 * s),
                control2: CGPoint(x: 4.11929 * s, y: 4 * s)
            )
            frame.addLine(to: CGPoint(x: 8.2 * s, y: 4 * s))
            frame.addLine(to: CGPoint(x: 12.0 * s, y: 8.2 * s))
            frame.addLine(to: CGPoint(x: 15.8 * s, y: 4 * s))
            frame.addLine(to: CGPoint(x: 18.5 * s, y: 4 * s))
            frame.addCurve(
                to: CGPoint(x: 21 * s, y: 6.5 * s),
                control1: CGPoint(x: 19.8807 * s, y: 4 * s),
                control2: CGPoint(x: 21 * s, y: 5.11929 * s)
            )
            frame.addLine(to: CGPoint(x: 21 * s, y: 17.5 * s))
            frame.addCurve(
                to: CGPoint(x: 18.5 * s, y: 20 * s),
                control1: CGPoint(x: 21 * s, y: 18.8807 * s),
                control2: CGPoint(x: 19.8807 * s, y: 20 * s)
            )
            frame.addLine(to: CGPoint(x: 5.5 * s, y: 20 * s))
            frame.addCurve(
                to: CGPoint(x: 3 * s, y: 17.5 * s),
                control1: CGPoint(x: 4.11929 * s, y: 20 * s),
                control2: CGPoint(x: 3 * s, y: 18.8807 * s)
            )
            frame.closeSubpath()

            context.stroke(
                frame,
                with: .color(strokeColor),
                style: StrokeStyle(lineWidth: 2.25 * s, lineCap: .round, lineJoin: .round)
            )

            let barRect = CGRect(x: 6.5 * s, y: 13.5 * s, width: 11 * s, height: 2.5 * s)
            let barPath = RoundedRectangle(cornerRadius: 1.25 * s).path(in: barRect)
            context.fill(barPath, with: .color(barColor))
        }
        .frame(width: size, height: size)
    }
}

struct VistaLockupView: View {
    let palette: VistaPalette
    var markSize: CGFloat = 24

    var body: some View {
        HStack(spacing: 8) {
            VistaMarkView(
                strokeColor: palette.accent,
                barColor: palette.primaryContainer,
                size: markSize
            )
            Text("Vista")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .tracking(-0.4)
                .foregroundStyle(palette.ink)
        }
    }
}

struct ProviderMarkView: View {
    let provider: ProviderID
    let palette: VistaPalette
    var size: CGFloat = 16

    private var symbolName: String {
        switch provider {
        case .antigravity: return "sparkles"
        case .opencode: return "terminal"
        case .claudeCode: return "asterisk"
        }
    }

    private var tint: Color {
        switch provider {
        case .antigravity: return palette.accent
        case .opencode: return palette.primaryContainer
        case .claudeCode: return palette.alpha
        }
    }

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: size * 0.58, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
    }
}

// MARK: - Interactive Controls (80ms hover-snap)

private final class HoverUIState: ObservableObject {
    @Published var isHovered = false
}

struct VistaIconButton<Content: View>: View {
    let palette: VistaPalette
    var isActive: Bool = false
    var tint: Color? = nil
    let action: () -> Void
    @ViewBuilder let content: () -> Content

    @StateObject private var hoverState = HoverUIState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            content()
                .foregroundStyle(isActive ? palette.ink : (hoverState.isHovered ? palette.ink : (tint ?? palette.mute)))
                .frame(width: 26, height: 26)
                .background(
                    (isActive || hoverState.isHovered) ? palette.inset : Color.clear,
                    in: RoundedRectangle(cornerRadius: VistaRadius.sm)
                )
                .contentShape(RoundedRectangle(cornerRadius: VistaRadius.sm))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(VistaMotion.hoverSnap(reduceMotion: reduceMotion)) {
                hoverState.isHovered = hovering
            }
        }
    }
}

struct VistaGhostDangerButton: View {
    let title: String
    let palette: VistaPalette
    let action: () -> Void

    @StateObject private var hoverState = HoverUIState()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(VistaTypography.labelSm)
                .foregroundStyle(hoverState.isHovered ? palette.danger : palette.mute)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(
                    hoverState.isHovered ? palette.dangerSurface : Color.clear,
                    in: RoundedRectangle(cornerRadius: VistaRadius.sm)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: VistaRadius.sm)
                        .stroke(hoverState.isHovered ? palette.danger.opacity(0.35) : palette.border, lineWidth: 1)
                )
                .contentShape(RoundedRectangle(cornerRadius: VistaRadius.sm))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(VistaMotion.hoverSnap(reduceMotion: reduceMotion)) {
                hoverState.isHovered = hovering
            }
        }
    }
}

struct VistaSegmentedPillModifier: ViewModifier {
    let isSelected: Bool
    let palette: VistaPalette
    var cornerRadius: CGFloat = VistaRadius.sm

    func body(content: Content) -> some View {
        content
            .background(
                Group {
                    if isSelected {
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .fill(palette.elevated)
                            .overlay(
                                RoundedRectangle(cornerRadius: cornerRadius)
                                    .stroke(palette.border.opacity(0.75), lineWidth: 0.5)
                            )
                            .shadow(color: Color.black.opacity(0.12), radius: 2, x: 0, y: 1)
                    } else {
                        Color.clear
                    }
                }
            )
    }
}

extension View {
    func vistaSegmentedPill(isSelected: Bool, palette: VistaPalette, cornerRadius: CGFloat = VistaRadius.sm) -> some View {
        modifier(VistaSegmentedPillModifier(isSelected: isSelected, palette: palette, cornerRadius: cornerRadius))
    }
}
