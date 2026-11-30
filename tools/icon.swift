// Draws the app icon (Mintlight: a mint lens on near-black, a sparkle of light on its edge): 1024 x 1024, opaque PNG, as the App Store asks,
// with Core Graphics alone, so the icon carries no third-party artwork.
//
//   swift tools/icon.swift            writes App/Assets.xcassets/AppIcon.appiconset/Icon.png
//   swift tools/icon.swift <file>     writes the PNG to <file> instead

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [
        CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255, CGFloat(hex & 0xFF) / 255, alpha,
    ])!
}

func canvas(_ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    // Top-left origin, like the design coordinates below.
    ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: 1, y: -1)
    draw(ctx)
    return ctx.makeImage()!
}

func verticalGradient(_ ctx: CGContext, _ top: UInt32, _ bottom: UInt32) {
    let gradient = CGGradient(colorsSpace: space, colors: [color(top), color(bottom)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size), options: [])
}

func glow(_ ctx: CGContext, at center: CGPoint, radius: CGFloat, _ hex: UInt32, _ alpha: CGFloat) {
    let gradient = CGGradient(colorsSpace: space, colors: [color(hex, alpha), color(hex, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(gradient, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
}

/// A four-pointed sparkle, its points on the axes.
func sparkle(center: CGPoint, radius: CGFloat, waist: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let points = [CGPoint(x: 0, y: -1), CGPoint(x: 1, y: 0), CGPoint(x: 0, y: 1), CGPoint(x: -1, y: 0)]
    path.move(to: CGPoint(x: center.x, y: center.y - radius))
    for index in 0..<4 {
        let next = points[(index + 1) % 4]
        let end = CGPoint(x: center.x + next.x * radius, y: center.y + next.y * radius)
        path.addQuadCurve(to: end, control: CGPoint(x: center.x + (points[index].x + next.x) * waist,
                                                     y: center.y + (points[index].y + next.y) * waist))
    }
    path.closeSubpath()
    return path
}

/// Mintlight: a mint lens on near-black, a sparkle of light on its edge.
func mintlight() -> CGImage {
    canvas { ctx in
        verticalGradient(ctx, 0x10211B, 0x070D0B)
        let center = CGPoint(x: 492, y: 540)
        glow(ctx, at: center, radius: 470, 0x7FE3B0, 0.28)
        let lens = CGRect(x: center.x - 268, y: center.y - 268, width: 536, height: 536)
        let mint = CGGradient(colorsSpace: space, colors: [color(0xD4FBE4), color(0x8EEBB9), color(0x3FBF8A)] as CFArray,
                              locations: [0, 0.5, 1])!
        ctx.saveGState()
        ctx.addEllipse(in: lens); ctx.clip()
        ctx.drawLinearGradient(mint, start: CGPoint(x: lens.minX, y: lens.minY), end: CGPoint(x: lens.maxX, y: lens.maxY), options: [])
        ctx.restoreGState()
        // The lens's inner ring.
        ctx.setStrokeColor(color(0x0B1A15, 0.85)); ctx.setLineWidth(34)
        ctx.strokeEllipse(in: lens.insetBy(dx: 120, dy: 120))
        // The sparkle on the upper-right edge, with a small one beside it.
        let star = CGPoint(x: center.x + 212, y: center.y - 212)
        glow(ctx, at: star, radius: 200, 0xFFFFFF, 0.45)
        ctx.setFillColor(color(0xFFFFFF))
        ctx.addPath(sparkle(center: star, radius: 150, waist: 0.13)); ctx.fillPath()
        ctx.addPath(sparkle(center: CGPoint(x: star.x + 118, y: star.y + 168), radius: 54, waist: 0.13)); ctx.fillPath()
    }
}

func write(_ image: CGImage, to url: URL) throws {
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    guard let out = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown)
    }
    CGImageDestinationAddImage(out, image, nil)
    guard CGImageDestinationFinalize(out) else { throw CocoaError(.fileWriteUnknown) }
    print(url.path)
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let target = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0) }
    ?? root.appendingPathComponent("App/Assets.xcassets/AppIcon.appiconset/Icon.png")
try write(mintlight(), to: target)
