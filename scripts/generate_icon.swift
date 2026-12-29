import AppKit
import CoreGraphics
import Foundation

// Generates a crisp 1024x1024 PNG app icon for EggControl (wireless mouse + battery arc).
let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon-1024.png"
let size = 1024
let rect = CGRect(x: 0, y: 0, width: size, height: size)

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Failed to create bitmap\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
let nsCtx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = nsCtx
let ctx = nsCtx.cgContext

// Outer macOS squircle background
let bgRect = rect.insetBy(dx: 72, dy: 72)
let bgPath = CGPath(roundedRect: bgRect, cornerWidth: 196, cornerHeight: 196, transform: nil)
ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()

let colors = [
    CGColor(red: 0.08, green: 0.11, blue: 0.17, alpha: 1.0),
    CGColor(red: 0.04, green: 0.06, blue: 0.10, alpha: 1.0),
] as CFArray
let space = CGColorSpaceCreateDeviceRGB()
let gradient = CGGradient(colorsSpace: space, colors: colors, locations: [0.0, 1.0])!
ctx.drawLinearGradient(
    gradient,
    start: CGPoint(x: CGFloat(size) / 2, y: bgRect.maxY),
    end: CGPoint(x: CGFloat(size) / 2, y: bgRect.minY),
    options: []
)

// Subtle radial glow behind mouse
let glowColors = [
    CGColor(red: 0.18, green: 0.56, blue: 0.98, alpha: 0.28),
    CGColor(red: 0.18, green: 0.56, blue: 0.98, alpha: 0.0),
] as CFArray
let glow = CGGradient(colorsSpace: space, colors: glowColors, locations: [0.0, 1.0])!
ctx.drawRadialGradient(
    glow,
    startCenter: CGPoint(x: 512, y: 512),
    startRadius: 20,
    endCenter: CGPoint(x: 512, y: 512),
    endRadius: 380,
    options: []
)
ctx.restoreGState()

// Subtle border
ctx.addPath(bgPath)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
ctx.setLineWidth(6)
ctx.strokePath()

// Battery ring arc around mouse
let center = CGPoint(x: 512, y: 512)
ctx.setLineWidth(28)
ctx.setLineCap(.round)
ctx.addArc(center: center, radius: 318, startAngle: 0, endAngle: .pi * 2, clockwise: false)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.10))
ctx.strokePath()

ctx.addArc(center: center, radius: 318, startAngle: .pi * 0.5, endAngle: -.pi * 1.12, clockwise: true)
ctx.setStrokeColor(CGColor(red: 0.22, green: 0.85, blue: 0.48, alpha: 0.95))
ctx.strokePath()

// Minimalist symmetrical gaming mouse silhouette
let mouseW: CGFloat = 248
let mouseH: CGFloat = 404
let mouseRect = CGRect(x: 512 - mouseW / 2, y: 512 - mouseH / 2, width: mouseW, height: mouseH)
let mousePath = CGPath(roundedRect: mouseRect, cornerWidth: 124, cornerHeight: 146, transform: nil)
ctx.addPath(mousePath)
ctx.setFillColor(CGColor(red: 0.95, green: 0.97, blue: 1.0, alpha: 1.0))
ctx.fillPath()

// Button split line
ctx.setStrokeColor(CGColor(red: 0.08, green: 0.11, blue: 0.17, alpha: 0.85))
ctx.setLineWidth(10)
ctx.move(to: CGPoint(x: 512, y: mouseRect.maxY - 12))
ctx.addLine(to: CGPoint(x: 512, y: mouseRect.maxY - 148))
ctx.strokePath()

// Scroll wheel pill
let wheelRect = CGRect(x: 512 - 18, y: mouseRect.maxY - 128, width: 36, height: 78)
let wheelPath = CGPath(roundedRect: wheelRect, cornerWidth: 18, cornerHeight: 18, transform: nil)
ctx.addPath(wheelPath)
ctx.setFillColor(CGColor(red: 0.08, green: 0.11, blue: 0.17, alpha: 1.0))
ctx.fillPath()

// Small subtle accent dot (DPI LED)
let dotRect = CGRect(x: 512 - 12, y: mouseRect.minY + 96, width: 24, height: 24)
ctx.addEllipse(in: dotRect)
ctx.setFillColor(CGColor(red: 0.18, green: 0.56, blue: 0.98, alpha: 1.0))
ctx.fillPath()

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try png.write(to: URL(fileURLWithPath: outputPath))
