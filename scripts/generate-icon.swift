#!/usr/bin/env swift
import AppKit

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let iconsetURL = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

func renderIcon(pixels: Int) -> Data? {
    let size = NSSize(width: pixels, height: pixels)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = size

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let ctx = NSGraphicsContext.current!.cgContext
    let px = CGFloat(pixels)

    // macOS HIG squircle margin (~9.5% inset on 1024px canvas)
    let inset = px * 0.095
    let cardRect = CGRect(x: inset, y: inset, width: px - inset * 2, height: px - inset * 2)
    let cornerRadius = cardRect.width * 0.2237
    let squircle = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Subtle drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -px * 0.015), blur: px * 0.03, color: NSColor.black.withAlphaComponent(0.28).cgColor)
    ctx.addPath(squircle)
    ctx.setFillColor(NSColor(red: 0.0, green: 0.263, blue: 0.439, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Optical Sapphire linear gradient (#004370 bottom -> #1D5B8E top)
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let colors = [
        NSColor(red: 0x00 / 255.0, green: 0x43 / 255.0, blue: 0x70 / 255.0, alpha: 1.0).cgColor,
        NSColor(red: 0x1D / 255.0, green: 0x5B / 255.0, blue: 0x8E / 255.0, alpha: 1.0).cgColor
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: px / 2, y: cardRect.minY),
            end: CGPoint(x: px / 2, y: cardRect.maxY),
            options: []
        )
    }

    // Subtle top specular highlight
    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
    ctx.setLineWidth(max(1.0, px * 0.008))
    ctx.addPath(squircle)
    ctx.strokePath()
    ctx.restoreGState()

    // Isotipo "El Mirador Óptico" centered in white (flipped top-down transform)
    ctx.saveGState()
    let markSize = cardRect.width * 0.56
    let originX = (px - markSize) / 2.0
    let originY = (px + markSize) / 2.0
    ctx.translateBy(x: originX, y: originY)
    ctx.scaleBy(x: markSize / 24.0, y: -markSize / 24.0)

    let frame = CGMutablePath()
    frame.move(to: CGPoint(x: 3, y: 6.5))
    frame.addCurve(to: CGPoint(x: 5.5, y: 4), control1: CGPoint(x: 3, y: 5.11929), control2: CGPoint(x: 4.11929, y: 4))
    frame.addLine(to: CGPoint(x: 8.2, y: 4))
    frame.addLine(to: CGPoint(x: 12.0, y: 8.2))
    frame.addLine(to: CGPoint(x: 15.8, y: 4))
    frame.addLine(to: CGPoint(x: 18.5, y: 4))
    frame.addCurve(to: CGPoint(x: 21, y: 6.5), control1: CGPoint(x: 19.8807, y: 4), control2: CGPoint(x: 21, y: 5.11929))
    frame.addLine(to: CGPoint(x: 21, y: 17.5))
    frame.addCurve(to: CGPoint(x: 18.5, y: 20), control1: CGPoint(x: 21, y: 18.8807), control2: CGPoint(x: 19.8807, y: 20))
    frame.addLine(to: CGPoint(x: 5.5, y: 20))
    frame.addCurve(to: CGPoint(x: 3, y: 17.5), control1: CGPoint(x: 4.11929, y: 20), control2: CGPoint(x: 3, y: 18.8807))
    frame.closeSubpath()

    ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.96).cgColor)
    ctx.setLineWidth(2.25)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.addPath(frame)
    ctx.strokePath()

    let barRect = CGRect(x: 6.5, y: 13.5, width: 11, height: 2.5)
    let barPath = CGPath(roundedRect: barRect, cornerWidth: 1.25, cornerHeight: 1.25, transform: nil)
    ctx.setFillColor(NSColor(red: 0xAB / 255.0, green: 0xD2 / 255.0, blue: 0xFF / 255.0, alpha: 1.0).cgColor)
    ctx.addPath(barPath)
    ctx.fillPath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for spec in specs {
    if let data = renderIcon(pixels: spec.px) {
        try data.write(to: iconsetURL.appendingPathComponent(spec.name))
    }
}
