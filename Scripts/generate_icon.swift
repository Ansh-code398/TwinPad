#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// Generates a crisp macOS TwinPad.icns iconset purely with CoreGraphics/AppKit.
// Usage: swift Scripts/generate_icon.swift [output_icns_path]

struct IconVariant {
    let filename: String
    let pixels: Int
}

let variants: [IconVariant] = [
    .init(filename: "icon_16x16.png", pixels: 16),
    .init(filename: "icon_16x16@2x.png", pixels: 32),
    .init(filename: "icon_32x32.png", pixels: 32),
    .init(filename: "icon_32x32@2x.png", pixels: 64),
    .init(filename: "icon_128x128.png", pixels: 128),
    .init(filename: "icon_128x128@2x.png", pixels: 256),
    .init(filename: "icon_256x256.png", pixels: 256),
    .init(filename: "icon_256x256@2x.png", pixels: 512),
    .init(filename: "icon_512x512.png", pixels: 512),
    .init(filename: "icon_512x512@2x.png", pixels: 1024),
]

func rgba(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1.0) -> CGColor {
    CGColor(
        colorSpace: CGColorSpaceCreateDeviceRGB(),
        components: [r / 255.0, g / 255.0, b / 255.0, a]
    )!
}

func makeGradient(_ colors: [CGColor], locations: [CGFloat]) -> CGGradient {
    CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: colors as CFArray,
        locations: locations
    )!
}

/// Builds a minimalist modern gamepad silhouette centered at (0, 0) in local units (~440w x 256h).
func makeGamepadPath() -> CGPath {
    let path = CGMutablePath()
    // Bottom-left origin, symmetrical around x = 0
    // Start top-center bridge
    path.move(to: CGPoint(x: -96, y: 106))
    path.addLine(to: CGPoint(x: 96, y: 106))

    // Right shoulder arc into right outer edge
    path.addCurve(
        to: CGPoint(x: 196, y: 26),
        control1: CGPoint(x: 158, y: 106),
        control2: CGPoint(x: 184, y: 76)
    )
    // Right ergonomic grip sweeping down
    path.addCurve(
        to: CGPoint(x: 212, y: -88),
        control1: CGPoint(x: 210, y: -22),
        control2: CGPoint(x: 220, y: -62)
    )
    // Rounded right grip tip
    path.addCurve(
        to: CGPoint(x: 138, y: -116),
        control1: CGPoint(x: 202, y: -120),
        control2: CGPoint(x: 162, y: -130)
    )
    // Right inner grip curve back up toward center bridge
    path.addCurve(
        to: CGPoint(x: 78, y: -40),
        control1: CGPoint(x: 112, y: -102),
        control2: CGPoint(x: 96, y: -56)
    )
    // Center lower arch
    path.addCurve(
        to: CGPoint(x: -78, y: -40),
        control1: CGPoint(x: 54, y: -28),
        control2: CGPoint(x: -54, y: -28)
    )
    // Left inner grip curve down
    path.addCurve(
        to: CGPoint(x: -138, y: -116),
        control1: CGPoint(x: -96, y: -56),
        control2: CGPoint(x: -112, y: -102)
    )
    // Rounded left grip tip
    path.addCurve(
        to: CGPoint(x: -212, y: -88),
        control1: CGPoint(x: -162, y: -130),
        control2: CGPoint(x: -202, y: -120)
    )
    // Left ergonomic grip sweeping up
    path.addCurve(
        to: CGPoint(x: -196, y: 26),
        control1: CGPoint(x: -220, y: -62),
        control2: CGPoint(x: -210, y: -22)
    )
    // Left shoulder arc back to top-center
    path.addCurve(
        to: CGPoint(x: -96, y: 106),
        control1: CGPoint(x: -184, y: 76),
        control2: CGPoint(x: -158, y: 106)
    )
    path.closeSubpath()
    return path
}

func drawGamepad(
    in ctx: CGContext,
    center: CGPoint,
    scale: CGFloat,
    rotationDegrees: CGFloat,
    bodyTop: CGColor,
    bodyBottom: CGColor,
    bumperColor: CGColor,
    rimColor: CGColor,
    glyphPrimary: CGColor,
    glyphAccent: CGColor,
    detailLevel: CGFloat
) {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: rotationDegrees * .pi / 180.0)
    ctx.scaleBy(x: scale, y: scale)

    let body = makeGamepadPath()

    // Left & right shoulder bumpers peeking cleanly behind top edge
    let leftBumper = CGPath(roundedRect: CGRect(x: -164, y: 84, width: 76, height: 34), cornerWidth: 14, cornerHeight: 14, transform: nil)
    let rightBumper = CGPath(roundedRect: CGRect(x: 88, y: 84, width: 76, height: 34), cornerWidth: 14, cornerHeight: 14, transform: nil)
    ctx.setFillColor(bumperColor)
    ctx.addPath(leftBumper)
    ctx.addPath(rightBumper)
    ctx.fillPath()

    // Soft drop shadow for clean separation between twin controllers and background
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: rgba(4, 8, 22, 0.58))
    ctx.addPath(body)
    ctx.setFillColor(bodyBottom)
    ctx.fillPath()
    ctx.restoreGState()

    // Body linear gradient
    ctx.saveGState()
    ctx.addPath(body)
    ctx.clip()
    let grad = makeGradient([bodyTop, bodyBottom], locations: [0.0, 1.0])
    ctx.drawLinearGradient(
        grad,
        start: CGPoint(x: 0, y: 120),
        end: CGPoint(x: 0, y: -130),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )
    // Subtle top specular sheen
    let sheen = makeGradient([rgba(255, 255, 255, 0.24), rgba(255, 255, 255, 0.0)], locations: [0.0, 1.0])
    ctx.drawLinearGradient(
        sheen,
        start: CGPoint(x: 0, y: 112),
        end: CGPoint(x: 0, y: 20),
        options: []
    )
    ctx.restoreGState()

    // Subtle crisp rim stroke
    ctx.addPath(body)
    ctx.setStrokeColor(rimColor)
    ctx.setLineWidth(4.0)
    ctx.strokePath()

    // Left D-pad cross
    let dpadCenter = CGPoint(x: -102, y: 24)
    let armLen: CGFloat = 68
    let armThick: CGFloat = 24
    ctx.setFillColor(glyphPrimary)
    let hBar = CGPath(
        roundedRect: CGRect(x: dpadCenter.x - armLen / 2, y: dpadCenter.y - armThick / 2, width: armLen, height: armThick),
        cornerWidth: 7,
        cornerHeight: 7,
        transform: nil
    )
    let vBar = CGPath(
        roundedRect: CGRect(x: dpadCenter.x - armThick / 2, y: dpadCenter.y - armLen / 2, width: armThick, height: armLen),
        cornerWidth: 7,
        cornerHeight: 7,
        transform: nil
    )
    ctx.addPath(hBar)
    ctx.addPath(vBar)
    ctx.fillPath()

    // Right face buttons (ABXY diamond)
    let abxyCenter = CGPoint(x: 102, y: 24)
    let dotOffset: CGFloat = 24
    let dotRadius: CGFloat = 12.5
    let buttons: [(CGPoint, CGColor)] = [
        (CGPoint(x: abxyCenter.x, y: abxyCenter.y + dotOffset), glyphPrimary), // Y
        (CGPoint(x: abxyCenter.x + dotOffset, y: abxyCenter.y), glyphAccent),  // B
        (CGPoint(x: abxyCenter.x, y: abxyCenter.y - dotOffset), glyphAccent),  // A
        (CGPoint(x: abxyCenter.x - dotOffset, y: abxyCenter.y), glyphPrimary), // X
    ]
    for (pt, color) in buttons {
        ctx.setFillColor(color)
        ctx.fillEllipse(in: CGRect(x: pt.x - dotRadius, y: pt.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2))
    }

    // Center micro pills + thumbstick rings for medium/large icon sizes
    if detailLevel >= 32 {
        ctx.setFillColor(glyphPrimary)
        let leftPill = CGPath(roundedRect: CGRect(x: -34, y: 40, width: 22, height: 10), cornerWidth: 5, cornerHeight: 5, transform: nil)
        let rightPill = CGPath(roundedRect: CGRect(x: 12, y: 40, width: 22, height: 10), cornerWidth: 5, cornerHeight: 5, transform: nil)
        ctx.addPath(leftPill)
        ctx.addPath(rightPill)
        ctx.fillPath()

        let stickR: CGFloat = 17.5
        let leftStickCenter = CGPoint(x: -60, y: -4)
        let rightStickCenter = CGPoint(x: 60, y: -4)
        for sc in [leftStickCenter, rightStickCenter] {
            let outer = CGRect(x: sc.x - stickR, y: sc.y - stickR, width: stickR * 2, height: stickR * 2)
            ctx.setFillColor(glyphPrimary)
            ctx.fillEllipse(in: outer)
            let inner = outer.insetBy(dx: 5.5, dy: 5.5)
            ctx.setStrokeColor(bodyTop)
            ctx.setLineWidth(2.4)
            ctx.strokeEllipse(in: inner)
        }
    }

    ctx.restoreGState()
}

func renderIcon(pixels: Int) -> CGImage {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let ctx = CGContext(
        data: nil,
        width: pixels,
        height: pixels,
        bitsPerComponent: 8,
        bytesPerRow: pixels * 4,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else {
        fatalError("Failed to create CGContext for \(pixels)px icon")
    }

    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))

    let s = CGFloat(pixels) / 1024.0
    ctx.scaleBy(x: s, y: s)

    // macOS standard icon safe rect (824x824 centered in 1024x1024)
    let squircleRect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let squircle = CGPath(roundedRect: squircleRect, cornerWidth: 185, cornerHeight: 185, transform: nil)

    // Outer ambient shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 32, color: rgba(4, 6, 18, 0.45))
    ctx.addPath(squircle)
    ctx.setFillColor(rgba(16, 20, 38, 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Clipped dark-indigo / slate squircle background
    ctx.saveGState()
    ctx.addPath(squircle)
    ctx.clip()

    let bgGrad = makeGradient(
        [rgba(33, 41, 74, 1.0), rgba(18, 23, 45, 1.0), rgba(11, 15, 30, 1.0)],
        locations: [0.0, 0.55, 1.0]
    )
    ctx.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: 180, y: 924),
        end: CGPoint(x: 844, y: 100),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
    )

    // Ambient teal glow behind Player 2 (upper-right)
    let tealGlow = makeGradient(
        [rgba(45, 212, 191, 0.30), rgba(20, 184, 166, 0.08), rgba(20, 184, 166, 0.0)],
        locations: [0.0, 0.48, 1.0]
    )
    ctx.drawRadialGradient(
        tealGlow,
        startCenter: CGPoint(x: 572, y: 650),
        startRadius: 0,
        endCenter: CGPoint(x: 572, y: 650),
        endRadius: 390,
        options: [.drawsBeforeStartLocation]
    )

    // Cool slate/white glow behind Player 1 (lower-left)
    let coolGlow = makeGradient(
        [rgba(186, 230, 253, 0.16), rgba(148, 163, 184, 0.0)],
        locations: [0.0, 1.0]
    )
    ctx.drawRadialGradient(
        coolGlow,
        startCenter: CGPoint(x: 448, y: 374),
        startRadius: 0,
        endCenter: CGPoint(x: 448, y: 374),
        endRadius: 350,
        options: [.drawsBeforeStartLocation]
    )

    // Subtle crisp inner highlight border
    let innerRect = squircleRect.insetBy(dx: 3, dy: 3)
    let innerPath = CGPath(roundedRect: innerRect, cornerWidth: 182, cornerHeight: 182, transform: nil)
    ctx.addPath(innerPath)
    ctx.setStrokeColor(rgba(165, 210, 255, 0.18))
    ctx.setLineWidth(6.0)
    ctx.strokePath()

    // Back gamepad (Player 2): vibrant teal silhouette
    drawGamepad(
        in: ctx,
        center: CGPoint(x: 568, y: 650),
        scale: 0.94,
        rotationDegrees: 5.5,
        bodyTop: rgba(74, 234, 214, 1.0),
        bodyBottom: rgba(13, 148, 136, 1.0),
        bumperColor: rgba(110, 240, 224, 0.72),
        rimColor: rgba(204, 251, 241, 0.45),
        glyphPrimary: rgba(12, 34, 48, 0.88),
        glyphAccent: rgba(240, 253, 250, 0.95),
        detailLevel: CGFloat(pixels)
    )

    // Front gamepad (Player 1): crisp luminous white silhouette with teal accents
    drawGamepad(
        in: ctx,
        center: CGPoint(x: 452, y: 374),
        scale: 0.98,
        rotationDegrees: -4.5,
        bodyTop: rgba(255, 255, 255, 1.0),
        bodyBottom: rgba(212, 228, 242, 1.0),
        bumperColor: rgba(226, 238, 249, 0.88),
        rimColor: rgba(255, 255, 255, 0.9),
        glyphPrimary: rgba(24, 34, 62, 0.90),
        glyphAccent: rgba(13, 148, 136, 0.98),
        detailLevel: CGFloat(pixels)
    )

    ctx.restoreGState()

    guard let image = ctx.makeImage() else {
        fatalError("Failed to materialize CGImage for \(pixels)px icon")
    }
    return image
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw NSError(domain: "generate_icon", code: 1, userInfo: [NSLocalizedDescriptionKey: "Failed to create PNG destination at \(url.path)"])
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(domain: "generate_icon", code: 2, userInfo: [NSLocalizedDescriptionKey: "Failed to finalize PNG at \(url.path)"])
    }
}

let outputPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : FileManager.default.currentDirectoryPath + "/Icon.icns"
let outputURL = URL(fileURLWithPath: outputPath).standardizedFileURL

let fm = FileManager.default
let tempRoot = fm.temporaryDirectory.appendingPathComponent("twinpad-icon-\(UUID().uuidString)", isDirectory: true)
let iconsetURL = tempRoot.appendingPathComponent("Icon.iconset", isDirectory: true)

defer {
    try? fm.removeItem(at: tempRoot)
}

do {
    try fm.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
    try fm.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)

    for variant in variants {
        let image = renderIcon(pixels: variant.pixels)
        let pngURL = iconsetURL.appendingPathComponent(variant.filename)
        try writePNG(image, to: pngURL)
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]

    let stderrPipe = Pipe()
    process.standardError = stderrPipe
    try process.run()
    process.waitUntilExit()

    guard process.terminationStatus == 0 else {
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
        let errMsg = String(data: errData, encoding: .utf8) ?? "unknown error"
        throw NSError(domain: "generate_icon", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: "iconutil failed: \(errMsg)"])
    }

    print("Generated icon: \(outputURL.path)")
} catch {
    fputs("ERROR: \(error.localizedDescription)\n", stderr)
    exit(1)
}
