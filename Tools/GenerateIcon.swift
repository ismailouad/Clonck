#!/usr/bin/env swift

import AppKit
import CoreGraphics
import Foundation

// Generates a 1024x1024 3D sculpted mechanical keycap icon with a crisp 'C' legend,
// exports all iconset sizes, and compiles AppIcon.icns via iconutil.

let args = CommandLine.arguments
let outputDir = args.count > 1 ? args[1] : "Resources"

func createKeycapIcon(size: Int) -> CGImage? {
    let s = CGFloat(size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS icon safe inset (~9% margin so drop shadow + keycap sit comfortably inside grid)
    let margin = s * 0.085
    let outerRect = CGRect(x: margin, y: margin, width: s - margin * 2, height: s - margin * 2)
    let outerRadius = outerRect.width * 0.225

    // Note: CGContext has origin at bottom-left!
    // Soft ambient shadow beneath keycap
    ctx.saveGState()
    let shadowPath = CGPath(roundedRect: outerRect.offsetBy(dx: 0, dy: -s * 0.015),
                            cornerWidth: outerRadius, cornerHeight: outerRadius, transform: nil)
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.02), blur: s * 0.045,
                  color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.55))
    ctx.addPath(shadowPath)
    ctx.setFillColor(CGColor(red: 0.03, green: 0.03, blue: 0.035, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Outer keycap skirt body
    let outerPath = CGPath(roundedRect: outerRect, cornerWidth: outerRadius, cornerHeight: outerRadius, transform: nil)
    ctx.saveGState()
    ctx.addPath(outerPath)
    ctx.clip()

    // Base dark PBT skirt gradient (darker at bottom/top, subtle mid warmth)
    let skirtColors = [
        CGColor(red: 0.035, green: 0.035, blue: 0.040, alpha: 1.0), // bottom edge (y=min)
        CGColor(red: 0.085, green: 0.088, blue: 0.095, alpha: 1.0), // lower-mid skirt
        CGColor(red: 0.145, green: 0.148, blue: 0.158, alpha: 1.0), // upper bevel light catch
        CGColor(red: 0.060, green: 0.062, blue: 0.068, alpha: 1.0)  // top edge
    ] as CFArray
    let skirtLocs: [CGFloat] = [0.0, 0.26, 0.72, 1.0]
    if let grad = CGGradient(colorsSpace: colorSpace, colors: skirtColors, locations: skirtLocs) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: outerRect.midX, y: outerRect.minY),
            end: CGPoint(x: outerRect.midX, y: outerRect.maxY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    // Sweeping glossy specular highlights along bottom-left & bottom-right chamfered skirt
    func drawCornerHighlight(center: CGPoint, radius: CGFloat, alpha: CGFloat) {
        let hColors = [
            CGColor(red: 0.78, green: 0.80, blue: 0.84, alpha: alpha),
            CGColor(red: 0.45, green: 0.47, blue: 0.52, alpha: alpha * 0.35),
            CGColor(red: 0.10, green: 0.10, blue: 0.12, alpha: 0.0)
        ] as CFArray
        let locs: [CGFloat] = [0.0, 0.45, 1.0]
        if let g = CGGradient(colorsSpace: colorSpace, colors: hColors, locations: locs) {
            ctx.saveGState()
            ctx.translateBy(x: center.x, y: center.y)
            ctx.scaleBy(x: 1.35, y: 0.85)
            ctx.drawRadialGradient(g, startCenter: .zero, startRadius: 0,
                                   endCenter: .zero, endRadius: radius, options: [])
            ctx.restoreGState()
        }
    }

    drawCornerHighlight(center: CGPoint(x: outerRect.minX + outerRect.width * 0.19,
                                        y: outerRect.minY + outerRect.height * 0.16),
                        radius: outerRect.width * 0.23, alpha: 0.48)
    drawCornerHighlight(center: CGPoint(x: outerRect.maxX - outerRect.width * 0.19,
                                        y: outerRect.minY + outerRect.height * 0.16),
                        radius: outerRect.width * 0.20, alpha: 0.32)
    // Subtle top edge rim reflection
    drawCornerHighlight(center: CGPoint(x: outerRect.midX,
                                        y: outerRect.maxY - outerRect.height * 0.04),
                        radius: outerRect.width * 0.42, alpha: 0.18)

    // Subtle crisp outer rim bevel stroke
    ctx.addPath(outerPath)
    ctx.setStrokeColor(CGColor(red: 0.36, green: 0.37, blue: 0.40, alpha: 0.45))
    ctx.setLineWidth(max(1.0, s * 0.005))
    ctx.strokePath()
    ctx.restoreGState()

    // Keycap top surface (shifted upward for realistic front-angled perspective)
    let topWidth = outerRect.width * 0.76
    let topHeight = outerRect.height * 0.725
    let topRect = CGRect(
        x: outerRect.midX - topWidth / 2.0,
        y: outerRect.minY + outerRect.height * 0.195,
        width: topWidth,
        height: topHeight
    )
    let topRadius = topWidth * 0.175
    let topPath = CGPath(roundedRect: topRect, cornerWidth: topRadius, cornerHeight: topRadius, transform: nil)

    // Soft bevel transition ring around the top dish
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.008), blur: s * 0.022,
                  color: CGColor(red: 0.0, green: 0.0, blue: 0.0, alpha: 0.85))
    ctx.addPath(topPath)
    ctx.setFillColor(CGColor(red: 0.075, green: 0.077, blue: 0.082, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Concave top dish subtle shading
    ctx.saveGState()
    ctx.addPath(topPath)
    ctx.clip()

    let topColors = [
        CGColor(red: 0.055, green: 0.056, blue: 0.062, alpha: 1.0), // bottom of top dish
        CGColor(red: 0.088, green: 0.090, blue: 0.097, alpha: 1.0), // center
        CGColor(red: 0.118, green: 0.120, blue: 0.128, alpha: 1.0), // subtle highlight near upper rim
        CGColor(red: 0.078, green: 0.080, blue: 0.086, alpha: 1.0)  // top edge
    ] as CFArray
    let topLocs: [CGFloat] = [0.0, 0.45, 0.85, 1.0]
    if let topGrad = CGGradient(colorsSpace: colorSpace, colors: topColors, locations: topLocs) {
        ctx.drawLinearGradient(
            topGrad,
            start: CGPoint(x: topRect.midX, y: topRect.minY),
            end: CGPoint(x: topRect.midX, y: topRect.maxY),
            options: []
        )
    }

    // Subtle horizontal cylindrical concavity (center slightly darker than left/right lips)
    let cylColors = [
        CGColor(red: 0.16, green: 0.165, blue: 0.175, alpha: 0.16),
        CGColor(red: 0.03, green: 0.03, blue: 0.035, alpha: 0.18),
        CGColor(red: 0.16, green: 0.165, blue: 0.175, alpha: 0.14)
    ] as CFArray
    let cylLocs: [CGFloat] = [0.0, 0.5, 1.0]
    if let cylGrad = CGGradient(colorsSpace: colorSpace, colors: cylColors, locations: cylLocs) {
        ctx.drawLinearGradient(
            cylGrad,
            start: CGPoint(x: topRect.minX, y: topRect.midY),
            end: CGPoint(x: topRect.maxX, y: topRect.midY),
            options: []
        )
    }

    // Fine bevel highlight along top dish perimeter
    ctx.addPath(topPath)
    ctx.setStrokeColor(CGColor(red: 0.30, green: 0.31, blue: 0.34, alpha: 0.42))
    ctx.setLineWidth(max(1.0, s * 0.0045))
    ctx.strokePath()
    ctx.restoreGState()

    // Crisp Double-Shot PBT Legend: 'C' centered in the top dish (slightly above vertical center like keycaps)
    let fontSize = topWidth * 0.42
    let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
    let attrString = NSAttributedString(
        string: "C",
        attributes: [
            .font: font,
            .foregroundColor: NSColor(calibratedRed: 0.96, green: 0.955, blue: 0.94, alpha: 0.96)
        ]
    )

    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx
    let textSize = attrString.size()
    let textOrigin = CGPoint(
        x: topRect.midX - textSize.width / 2.0,
        y: topRect.midY - textSize.height / 2.0 + topHeight * 0.04
    )
    attrString.draw(at: textOrigin)
    NSGraphicsContext.restoreGraphicsState()

    return ctx.makeImage()
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "GenerateIcon", code: 1)
    }
    try data.write(to: url)
}

let fm = FileManager.default
let outURL = URL(fileURLWithPath: outputDir)
try fm.createDirectory(at: outURL, withIntermediateDirectories: true)

let iconsetURL = outURL.appendingPathComponent("AppIcon.iconset")
try? fm.removeItem(at: iconsetURL)
try fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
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

for (filename, px) in specs {
    if let img = createKeycapIcon(size: px) {
        try writePNG(img, to: iconsetURL.appendingPathComponent(filename))
    }
}

// Compile .icns using iconutil
let icnsURL = outURL.appendingPathComponent("AppIcon.icns")
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetURL.path, "-o", icnsURL.path]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(1)
}
print("Generated \(icnsURL.path)")
