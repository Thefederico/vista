import AppKit
import SwiftUI
import VistaCore

struct VistaPalette {
    let bg: Color
    let panel: Color
    let inset: Color
    let ink: Color
    let mute: Color
    let accent: Color
    let accentInk: Color
    let signal: Color
    let danger: Color
    let border: Color
    let isGlass: Bool

    static func forTheme(_ theme: VisualTheme) -> VistaPalette {
        switch theme {
        case .instrument:
            return VistaPalette(
                bg: Color(red: 0.043, green: 0.071, blue: 0.125),      // #0B1220
                panel: Color(red: 0.078, green: 0.133, blue: 0.220),   // #142238
                inset: Color(red: 0.031, green: 0.055, blue: 0.098),   // #080E19
                ink: Color(red: 0.910, green: 0.933, blue: 0.973),     // #E8EEF8
                mute: Color(red: 0.561, green: 0.639, blue: 0.749),    // #8FA3BF
                accent: Color(red: 0.831, green: 0.655, blue: 0.173),  // #D4A72C
                accentInk: Color(red: 0.043, green: 0.071, blue: 0.125), // #0B1220
                signal: Color(red: 0.290, green: 0.871, blue: 0.502),  // #4ADE80
                danger: Color(red: 0.973, green: 0.443, blue: 0.443),  // #F87171
                border: Color(red: 0.910, green: 0.933, blue: 0.973).opacity(0.09),
                isGlass: false
            )
        case .glass:
            let adaptiveAccent = Color(nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return isDark
                    ? NSColor(red: 0.831, green: 0.655, blue: 0.173, alpha: 1.0) // #D4A72C
                    : NSColor(red: 0.620, green: 0.431, blue: 0.016, alpha: 1.0) // #9E6E04
            })
            let adaptiveAccentInk = Color(nsColor: NSColor(name: nil) { appearance in
                let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return isDark
                    ? NSColor(red: 0.043, green: 0.071, blue: 0.125, alpha: 1.0)
                    : NSColor.white
            })
            return VistaPalette(
                bg: Color(nsColor: .windowBackgroundColor).opacity(0.65),
                panel: Color(nsColor: .controlBackgroundColor).opacity(0.55),
                inset: Color.primary.opacity(0.08),
                ink: Color.primary,
                mute: Color.primary.opacity(0.68),
                accent: adaptiveAccent,
                accentInk: adaptiveAccentInk,
                signal: Color(red: 0.180, green: 0.720, blue: 0.400),
                danger: Color(red: 0.880, green: 0.280, blue: 0.280),
                border: Color.primary.opacity(0.18),
                isGlass: true
            )
        }
    }
}
