// make-icon.swift — generates the macOS AppIcon set for the Goals app.
// Usage: swift scripts/make-icon.swift <output-appiconset-dir>
// Draws, with CoreGraphics only (no network, no AppKit views): a rounded
// square (~80% of the canvas, continuous-looking corner) filled with a calm
// indigo-to-blue diagonal gradient, plus a white checklist glyph (a check
// mark in the top row, a dot in the second row, and two short lines beside
// them) whose strokes scale with the icon size so it stays crisp at 16 px.
// Deterministic and re-runnable: rendering each size directly from the same
// vector paths produces identical pixels on every run.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

// One entry of a macOS .appiconset: logical size, scale, pixel size, file name.
struct IconSpec {
    let size: String   // logical points, e.g. "512x512"
    let scale: String  // "1x" or "2x"
    let pixels: Int    // rendered pixel edge
    let file: String
}

let outputArg = CommandLine.arguments.dropFirst().first ?? "App/Resources/Assets.xcassets/AppIcon.appiconset"
let outputDir = URL(fileURLWithPath: outputArg, isDirectory: true)

let specs: [IconSpec] = [
    IconSpec(size: "16x16",   scale: "1x", pixels: 16,   file: "icon_16x16.png"),
    IconSpec(size: "16x16",   scale: "2x", pixels: 32,   file: "icon_16x16@2x.png"),
    IconSpec(size: "32x32",   scale: "1x", pixels: 32,   file: "icon_32x32.png"),
    IconSpec(size: "32x32",   scale: "2x", pixels: 64,   file: "icon_32x32@2x.png"),
    IconSpec(size: "128x128", scale: "1x", pixels: 128,  file: "icon_128x128.png"),
    IconSpec(size: "128x128", scale: "2x", pixels: 256,  file: "icon_128x128@2x.png"),
    IconSpec(size: "256x256", scale: "1x", pixels: 256,  file: "icon_256x256.png"),
    IconSpec(size: "256x256", scale: "2x", pixels: 512,  file: "icon_256x256@2x.png"),
    IconSpec(size: "512x512", scale: "1x", pixels: 512,  file: "icon_512x512.png"),
    IconSpec(size: "512x512", scale: "2x", pixels: 1024, file: "icon_512x512@2x.png")
]

func color(_ r: Double, _ g: Double, _ b: Double) -> CGColor {
    CGColor(red: r, green: g, blue: b, alpha: 1.0)
}

// Renders one icon at the given pixel size and writes it as PNG.
func render(size px: Int, to url: URL) -> Bool {
    let s = CGFloat(px)
    let space = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil, width: px, height: px,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return false }
    ctx.interpolationQuality = .high
    ctx.setAllowsAntialiasing(true)

    // Icon body: rounded square inset 10% on every side (80% of canvas).
    let inset = s * 0.10
    let body = CGRect(x: inset, y: inset, width: s * 0.80, height: s * 0.80)
    let corner = s * 0.185
    let bodyPath = CGPath(roundedRect: body, cornerWidth: corner, cornerHeight: corner, transform: nil)

    // Calm indigo (top-left) to blue (bottom-right) gradient, clipped to the body.
    let indigo = color(0.314, 0.275, 0.898)  // #5046E5
    let blue = color(0.180, 0.510, 0.961)    // #2E82F5
    guard let gradient = CGGradient(colorsSpace: space, colors: [indigo, blue] as CFArray, locations: [0, 1]) else { return false }
    ctx.saveGState()
    ctx.addPath(bodyPath)
    ctx.clip()
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: inset, y: s - inset),
        end: CGPoint(x: s - inset, y: inset),
        options: []
    )
    ctx.restoreGState()

    // White checklist glyph. Coordinates are fractions of the canvas;
    // stroke width scales with size so the glyph reads at 16 px.
    let white = color(1, 1, 1)
    func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: s * x, y: s * y) }
    ctx.setStrokeColor(white)
    ctx.setFillColor(white)
    ctx.setLineWidth(s * 0.075)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)

    // Top row: check mark.
    let check = CGMutablePath()
    check.move(to: pt(0.31, 0.565))
    check.addLine(to: pt(0.375, 0.505))
    check.addLine(to: pt(0.465, 0.620))
    ctx.addPath(check)
    ctx.strokePath()

    // Top row: short line beside the check.
    let line1 = CGMutablePath()
    line1.move(to: pt(0.535, 0.570))
    line1.addLine(to: pt(0.700, 0.570))
    ctx.addPath(line1)
    ctx.strokePath()

    // Second row: a dot (filled circle) beside the second line.
    let dotCenter = pt(0.380, 0.350)
    let dotRadius = s * 0.038
    ctx.fillEllipse(in: CGRect(x: dotCenter.x - dotRadius, y: dotCenter.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2))

    // Second row: shorter line beside the dot.
    let line2 = CGMutablePath()
    line2.move(to: pt(0.535, 0.350))
    line2.addLine(to: pt(0.645, 0.350))
    ctx.addPath(line2)
    ctx.strokePath()

    guard let image = ctx.makeImage() else { return false }
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
    CGImageDestinationAddImage(dest, image, nil)
    return CGImageDestinationFinalize(dest)
}

let fm = FileManager.default
do {
    try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
} catch {
    FileHandle.standardError.write(Data("cannot create output dir: \(error)\n".utf8))
    exit(1)
}

var failed = false
for spec in specs {
    let url = outputDir.appendingPathComponent(spec.file)
    if render(size: spec.pixels, to: url) {
        print("wrote \(spec.file) (\(spec.pixels)x\(spec.pixels))")
    } else {
        FileHandle.standardError.write(Data("FAILED to render \(spec.file)\n".utf8))
        failed = true
    }
}
if failed { exit(1) }

// Contents.json describing the set.
var imagesJSON = "[\n"
for (i, spec) in specs.enumerated() {
    let comma = i == specs.count - 1 ? "" : ","
    imagesJSON += "    {\n"
    imagesJSON += "      \"filename\" : \"\(spec.file)\",\n"
    imagesJSON += "      \"idiom\" : \"mac\",\n"
    imagesJSON += "      \"scale\" : \"\(spec.scale)\",\n"
    imagesJSON += "      \"size\" : \"\(spec.size)\"\n"
    imagesJSON += "    }\(comma)\n"
}
imagesJSON += "  ]"
let contents = "{\n  \"images\" : \(imagesJSON),\n  \"info\" : {\n    \"author\" : \"xcode\",\n    \"version\" : 1\n  }\n}\n"
do {
    try contents.write(to: outputDir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
    print("wrote Contents.json")
} catch {
    FileHandle.standardError.write(Data("cannot write Contents.json: \(error)\n".utf8))
    exit(1)
}