#!/usr/bin/env swift
import AppKit
import CoreGraphics
import CoreImage
import Foundation

// Deterministic programmatic renderer for Agent Island's macOS App Icon (Option 3: Obsidian Glass).
// Outputs a 1024x1024 transparent PNG and a full AppIcon.icns via iconutil.

let args = CommandLine.arguments
let outPNG = args.count > 1 ? args[1] : "docs/assets/app-icon.png"
let outICNS = args.count > 2 ? args[2] : "Resources/AppIcon.icns"

func color(_ hex: UInt32, alpha: CGFloat = 1.0) -> CGColor {
    let r = CGFloat((hex >> 16) & 0xFF) / 255.0
    let g = CGFloat((hex >> 8) & 0xFF) / 255.0
    let b = CGFloat(hex & 0xFF) / 255.0
    return CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
}

// Smooth C1-continuous macOS squircle (superellipse approximation)
func squirclePath(in rect: CGRect, radius r: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let minX = rect.minX, maxX = rect.maxX
    let minY = rect.minY, maxY = rect.maxY
    let ext = min(r * 1.25, min(rect.width, rect.height) * 0.48)
    let c = ext * 0.32

    path.move(to: CGPoint(x: minX + ext, y: minY))
    path.addLine(to: CGPoint(x: maxX - ext, y: minY))
    // Top-right corner
    path.addCurve(to: CGPoint(x: maxX, y: minY + ext),
                  control1: CGPoint(x: maxX - c, y: minY),
                  control2: CGPoint(x: maxX, y: minY + c))
    path.addLine(to: CGPoint(x: maxX, y: maxY - ext))
    // Bottom-right corner
    path.addCurve(to: CGPoint(x: maxX - ext, y: maxY),
                  control1: CGPoint(x: maxX, y: maxY - c),
                  control2: CGPoint(x: maxX - c, y: maxY))
    path.addLine(to: CGPoint(x: minX + ext, y: maxY))
    // Bottom-left corner
    path.addCurve(to: CGPoint(x: minX, y: maxY - ext),
                  control1: CGPoint(x: minX + c, y: maxY),
                  control2: CGPoint(x: minX, y: maxY - c))
    path.addLine(to: CGPoint(x: minX, y: minY + ext))
    // Top-left corner
    path.addCurve(to: CGPoint(x: minX + ext, y: minY),
                  control1: CGPoint(x: minX, y: minY + c),
                  control2: CGPoint(x: minX + c, y: minY))
    path.closeSubpath()
    return path
}

func notchPath(centerX: CGFloat, topY: CGFloat, width: CGFloat, height: CGFloat, bottomRadius br: CGFloat, shoulderRadius sr: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let left = centerX - width / 2
    let right = centerX + width / 2
    let bottom = topY + height

    // Start at top-left outer shoulder
    path.move(to: CGPoint(x: left - sr, y: topY))
    // Concave top-left shoulder curving down into notch left wall
    path.addQuadCurve(to: CGPoint(x: left, y: topY + sr),
                      control: CGPoint(x: left, y: topY))
    // Left wall down to bottom-left corner
    path.addLine(to: CGPoint(x: left, y: bottom - br))
    // Bottom-left corner
    path.addQuadCurve(to: CGPoint(x: left + br, y: bottom),
                      control: CGPoint(x: left, y: bottom))
    // Bottom edge
    path.addLine(to: CGPoint(x: right - br, y: bottom))
    // Bottom-right corner
    path.addQuadCurve(to: CGPoint(x: right, y: bottom - br),
                      control: CGPoint(x: right, y: bottom))
    // Right wall up to concave top-right shoulder
    path.addLine(to: CGPoint(x: right, y: topY + sr))
    // Concave top-right shoulder curving out to top edge
    path.addQuadCurve(to: CGPoint(x: right + sr, y: topY),
                      control: CGPoint(x: right, y: topY))
    path.closeSubpath()
    return path
}

func capsulePath(in rect: CGRect) -> CGPath {
    let r = min(rect.width, rect.height) / 2.0
    return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
}

func drawRadialGlow(in ctx: CGContext, center: CGPoint, rx: CGFloat, ry: CGFloat, hex: UInt32, peakAlpha: CGFloat) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.scaleBy(x: rx, y: ry)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let colors = [
        color(hex, alpha: peakAlpha),
        color(hex, alpha: peakAlpha * 0.55),
        color(hex, alpha: peakAlpha * 0.18),
        color(hex, alpha: 0.0)
    ] as CFArray
    let locations: [CGFloat] = [0.0, 0.35, 0.70, 1.0]
    let grad = CGGradient(colorsSpace: cs, colors: colors, locations: locations)!
    ctx.drawRadialGradient(grad,
                           startCenter: .zero, startRadius: 0,
                           endCenter: .zero, endRadius: 1.0,
                           options: [.drawsAfterEndLocation])
    ctx.restoreGState()
}

func renderMasterIcon(size: Int) -> CGImage {
    let s = CGFloat(size)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: size,
        height: size,
        bitsPerComponent: 8,
        bytesPerRow: size * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high

    // Flip to top-down coordinate system (0,0 at top-left)
    ctx.translateBy(x: 0, y: s)
    ctx.scaleBy(x: 1, y: -1)

    let scale = s / 1024.0
    ctx.scaleBy(x: scale, y: scale)

    // macOS HIG icon grid: 824x824 squircle centered in 1024x1024 canvas
    let outerRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let outerPath = squirclePath(in: outerRect, radius: 185)

    // 1. Subtle macOS drop shadow behind outer squircle
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: color(0x000000, alpha: 0.38))
    ctx.addPath(outerPath)
    ctx.setFillColor(color(0x0A0C10, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Outer anodized metallic bezel gradient clipped to outer squircle
    ctx.saveGState()
    ctx.addPath(outerPath)
    ctx.clip()

    let bezelGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            color(0x2D3546),
            color(0x1B202C),
            color(0x10141C),
            color(0x0A0C11)
        ] as CFArray,
        locations: [0.0, 0.28, 0.72, 1.0]
    )!
    ctx.drawLinearGradient(bezelGrad,
                           start: CGPoint(x: 512, y: outerRect.minY),
                           end: CGPoint(x: 512, y: outerRect.maxY),
                           options: [])

    // 3. Inner obsidian panel (inset by 22px)
    let innerRect = outerRect.insetBy(dx: 22, dy: 22)
    let innerPath = squirclePath(in: innerRect, radius: 165)

    ctx.saveGState()
    ctx.addPath(innerPath)
    ctx.clip()

    let bgGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            color(0x1E2432),
            color(0x131722),
            color(0x0D1017),
            color(0x090B10)
        ] as CFArray,
        locations: [0.0, 0.32, 0.72, 1.0]
    )!
    ctx.drawLinearGradient(bgGrad,
                           start: CGPoint(x: 512, y: innerRect.minY),
                           end: CGPoint(x: 512, y: innerRect.maxY),
                           options: [])

    // 4. Downward tri-color aurora glow from the 3 Dynamic Island indicators
    ctx.saveGState()
    ctx.setBlendMode(.screen)
    // Wide ambient aurora cones
    drawRadialGlow(in: ctx, center: CGPoint(x: 378, y: 318), rx: 220, ry: 270, hex: 0x59B8FF, peakAlpha: 0.44)
    drawRadialGlow(in: ctx, center: CGPoint(x: 512, y: 308), rx: 205, ry: 265, hex: 0xFFC24A, peakAlpha: 0.42)
    drawRadialGlow(in: ctx, center: CGPoint(x: 646, y: 318), rx: 220, ry: 270, hex: 0x57E09E, peakAlpha: 0.44)

    // Brighter focused light shafts just below each pill
    drawRadialGlow(in: ctx, center: CGPoint(x: 400, y: 235), rx: 115, ry: 170, hex: 0x59B8FF, peakAlpha: 0.36)
    drawRadialGlow(in: ctx, center: CGPoint(x: 512, y: 230), rx: 110, ry: 165, hex: 0xFFC24A, peakAlpha: 0.34)
    drawRadialGlow(in: ctx, center: CGPoint(x: 624, y: 235), rx: 115, ry: 170, hex: 0x57E09E, peakAlpha: 0.36)
    ctx.restoreGState()

    // 5. Two frosted charcoal glass session capsules
    let capW: CGFloat = 532
    let capH: CGFloat = 138
    let capX: CGFloat = 512 - capW / 2
    let capRects = [
        CGRect(x: capX, y: 376, width: capW, height: capH),
        CGRect(x: capX, y: 566, width: capW, height: capH)
    ]

    for (idx, rect) in capRects.enumerated() {
        let cp = capsulePath(in: rect)

        // Soft floating shadow below each frosted pill
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: color(0x000000, alpha: 0.55))
        ctx.addPath(cp)
        ctx.setFillColor(color(0x141822, alpha: 0.55))
        ctx.fillPath()
        ctx.restoreGState()

        // Frosted glass body
        ctx.saveGState()
        ctx.addPath(cp)
        ctx.clip()

        let topAlpha: CGFloat = idx == 0 ? 0.24 : 0.17
        let botAlpha: CGFloat = idx == 0 ? 0.11 : 0.08
        let glassGrad = CGGradient(
            colorsSpace: cs,
            colors: [
                color(0x9FB0C9, alpha: topAlpha),
                color(0x69768B, alpha: (topAlpha + botAlpha) * 0.5),
                color(0x404959, alpha: botAlpha)
            ] as CFArray,
            locations: [0.0, 0.45, 1.0]
        )!
        ctx.drawLinearGradient(glassGrad,
                               start: CGPoint(x: 512, y: rect.minY),
                               end: CGPoint(x: 512, y: rect.maxY),
                               options: [])

        // Subtle aurora catchlight inside the glass pill
        ctx.setBlendMode(.screen)
        let catchBoost: CGFloat = idx == 0 ? 0.22 : 0.10
        drawRadialGlow(in: ctx, center: CGPoint(x: 386, y: rect.minY + 25), rx: 170, ry: 120, hex: 0x59B8FF, peakAlpha: catchBoost)
        drawRadialGlow(in: ctx, center: CGPoint(x: 512, y: rect.minY + 20), rx: 165, ry: 120, hex: 0xFFC24A, peakAlpha: catchBoost * 0.95)
        drawRadialGlow(in: ctx, center: CGPoint(x: 638, y: rect.minY + 25), rx: 170, ry: 120, hex: 0x57E09E, peakAlpha: catchBoost)
        ctx.restoreGState()

        // Crisp translucent glass rim stroke
        ctx.saveGState()
        let borderGrad = CGGradient(
            colorsSpace: cs,
            colors: [
                color(0xFFFFFF, alpha: idx == 0 ? 0.34 : 0.26),
                color(0xB8C7DE, alpha: 0.14),
                color(0xFFFFFF, alpha: 0.22)
            ] as CFArray,
            locations: [0.0, 0.55, 1.0]
        )!
        ctx.addPath(cp)
        ctx.setLineWidth(3.0)
        ctx.replacePathWithStrokedPath()
        ctx.clip()
        ctx.drawLinearGradient(borderGrad,
                               start: CGPoint(x: 512, y: rect.minY),
                               end: CGPoint(x: 512, y: rect.maxY),
                               options: [])
        ctx.restoreGState()
    }

    // 6. Top-center jet-black Dynamic Island notch anchored flush to top edge of inner rim
    let nPath = notchPath(centerX: 512, topY: innerRect.minY - 2, width: 356, height: 102, bottomRadius: 38, shoulderRadius: 30)
    ctx.saveGState()
    ctx.addPath(nPath)
    ctx.setFillColor(color(0x000000, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // 7. Three luminous glowing status pills inside the notch
    let pills: [(x: CGFloat, hex: UInt32, coreHex: UInt32)] = [
        (402, 0x59B8FF, 0x8ED2FF),
        (512, 0xFFC24A, 0xFFDA85),
        (622, 0x57E09E, 0x8EF0BF)
    ]
    let pillW: CGFloat = 82
    let pillH: CGFloat = 34
    let pillY: CGFloat = innerRect.minY + 48 - pillH / 2

    for p in pills {
        let pRect = CGRect(x: p.x - pillW / 2, y: pillY, width: pillW, height: pillH)
        let pPath = capsulePath(in: pRect)

        // Soft neon halo inside notch
        ctx.saveGState()
        ctx.setBlendMode(.screen)
        drawRadialGlow(in: ctx, center: CGPoint(x: p.x, y: pillY + pillH / 2), rx: 64, ry: 38, hex: p.hex, peakAlpha: 0.45)
        ctx.restoreGState()

        // Glowing pill body with soft shadow + vertical bright highlight
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 12, color: color(p.hex, alpha: 0.85))
        ctx.addPath(pPath)
        ctx.setFillColor(color(p.hex, alpha: 1.0))
        ctx.fillPath()
        ctx.restoreGState()

        // Inner top sheen for crisp LED jewel look
        ctx.saveGState()
        ctx.addPath(pPath)
        ctx.clip()
        let pillGrad = CGGradient(
            colorsSpace: cs,
            colors: [
                color(p.coreHex, alpha: 0.95),
                color(p.hex, alpha: 1.0)
            ] as CFArray,
            locations: [0.0, 0.7]
        )!
        ctx.drawLinearGradient(pillGrad,
                               start: CGPoint(x: p.x, y: pRect.minY),
                               end: CGPoint(x: p.x, y: pRect.maxY),
                               options: [])
        ctx.restoreGState()
    }

    ctx.restoreGState() // end innerPath clip

    // 8. Crisp thin titanium inner rim stroke (drawn over inner boundary)
    ctx.saveGState()
    let rimGrad = CGGradient(
        colorsSpace: cs,
        colors: [
            color(0x748099, alpha: 0.90),
            color(0x525C72, alpha: 0.75),
            color(0x363D4E, alpha: 0.72),
            color(0x4D566A, alpha: 0.78)
        ] as CFArray,
        locations: [0.0, 0.35, 0.75, 1.0]
    )!
    ctx.addPath(innerPath)
    ctx.setLineWidth(5.5)
    ctx.replacePathWithStrokedPath()
    ctx.clip()
    ctx.drawLinearGradient(rimGrad,
                           start: CGPoint(x: 512, y: innerRect.minY),
                           end: CGPoint(x: 512, y: innerRect.maxY),
                           options: [])
    ctx.restoreGState()

    // Subtle outer hairline highlight at top edge of outer squircle
    ctx.saveGState()
    ctx.addPath(outerPath)
    ctx.setLineWidth(2.0)
    ctx.setStrokeColor(color(0xFFFFFF, alpha: 0.14))
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState() // end outerPath clip

    return ctx.makeImage()!
}

func savePNG(_ image: CGImage, to path: String) throws {
    let url = URL(fileURLWithPath: path)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let rep = NSBitmapImageRep(cgImage: image)
    rep.size = NSSize(width: image.width, height: image.height)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "IconGen", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to encode PNG"])
    }
    try data.write(to: url)
}

func resize(_ master: CGImage, to px: Int) -> CGImage {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(
        data: nil,
        width: px,
        height: px,
        bitsPerComponent: 8,
        bytesPerRow: px * 4,
        space: cs,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    ctx.interpolationQuality = .high
    ctx.draw(master, in: CGRect(x: 0, y: 0, width: px, height: px))
    return ctx.makeImage()!
}

do {
    let master = renderMasterIcon(size: 1024)
    try savePNG(master, to: outPNG)

    let fm = FileManager.default
    let tmpDir = fm.temporaryDirectory.appendingPathComponent("agent-island-icon-\(UUID().uuidString).iconset")
    try fm.createDirectory(at: tmpDir, withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: tmpDir) }

    let entries: [(name: String, px: Int)] = [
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
    for e in entries {
        let img = e.px == 1024 ? master : resize(master, to: e.px)
        try savePNG(img, to: tmpDir.appendingPathComponent(e.name).path)
    }

    let icnsURL = URL(fileURLWithPath: outICNS)
    try fm.createDirectory(at: icnsURL.deletingLastPathComponent(), withIntermediateDirectories: true)

    let proc = Process()
    proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    proc.arguments = ["-c", "icns", tmpDir.path, "-o", icnsURL.path]
    try proc.run()
    proc.waitUntilExit()
    guard proc.terminationStatus == 0 else {
        fputs("iconutil exited with status \(proc.terminationStatus)\n", stderr)
        exit(1)
    }
    print("Generated \(outPNG) and \(outICNS)")
} catch {
    fputs("Error: \(error)\n", stderr)
    exit(1)
}
