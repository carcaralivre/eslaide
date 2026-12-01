// Renders the Eslaide app icon.
//
//   swift Scripts/make_icon.swift
//
// Writes the layers of Icon/AppIcon.icon (Icon Composer format, used on
// macOS 26+ for the Liquid Glass look) and Icon/legacy-1024.png, a flattened
// squircle used for the .icns on older macOS.

import AppKit
import CoreGraphics

let S: CGFloat = 1024
let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Icon")
let iconDir = root.appendingPathComponent("AppIcon.icon")
let assets = iconDir.appendingPathComponent("Assets")
try? FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)

// MARK: Palette

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let bgTop: UInt32 = 0x3A2F9E
let bgBottom: UInt32 = 0x07081A
let warm: [UInt32] = [0xFFD24A, 0xFF6A5C]
let cool: [UInt32] = [0x4FE0FF, 0x7B5CFF]

// MARK: Geometry (1024 canvas, top-left origin)

let slab = CGRect(x: 150, y: 190, width: 724, height: 644)
let slabRadius: CGFloat = 128
let barWidth: CGFloat = 104
let barInset: CGFloat = 58
let barTop = slab.minY + 70
let barBottom = slab.maxY - 70
let leftBar = CGRect(x: slab.minX + barInset, y: barTop, width: barWidth, height: barBottom - barTop)
let rightBar = CGRect(x: slab.maxX - barInset - barWidth, y: barTop, width: barWidth, height: barBottom - barTop)
let leftLevel: CGFloat = 0.74
let rightLevel: CGFloat = 0.46
let knob: CGFloat = 128

func fillRect(_ bar: CGRect, level: CGFloat) -> CGRect {
    let travel = bar.height - bar.width
    let top = bar.maxY - bar.width - travel * level
    return CGRect(x: bar.minX, y: top, width: bar.width, height: bar.maxY - top)
}

func knobCenter(_ bar: CGRect, level: CGFloat) -> CGPoint {
    let f = fillRect(bar, level: level)
    return CGPoint(x: bar.midX, y: f.minY + bar.width / 2)
}

// MARK: Drawing helpers

func render(_ size: CGFloat = S, _ draw: (CGContext) -> Void) -> CGImage {
    let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: 1, y: -1)
    ctx.interpolationQuality = .high
    draw(ctx)
    return ctx.makeImage()!
}

func save(_ image: CGImage, _ url: URL) {
    let rep = NSBitmapImageRep(cgImage: image)
    try! rep.representation(using: .png, properties: [:])!.write(to: url)
}

func capsule(_ r: CGRect) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: min(r.width, r.height) / 2, cornerHeight: min(r.width, r.height) / 2, transform: nil)
}

func linear(_ ctx: CGContext, _ colors: [CGColor], from: CGPoint, to: CGPoint) {
    let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

// MARK: Layers

func drawSlab(_ ctx: CGContext) {
    let path = CGPath(roundedRect: slab, cornerWidth: slabRadius, cornerHeight: slabRadius, transform: nil)
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    linear(ctx, [rgb(0xFFFFFF, 0.20), rgb(0xFFFFFF, 0.05)], from: CGPoint(x: 0, y: slab.minY), to: CGPoint(x: 0, y: slab.maxY))
    ctx.restoreGState()
}

func drawTracks(_ ctx: CGContext) {
    for bar in [leftBar, rightBar] {
        ctx.addPath(capsule(bar))
        ctx.setFillColor(rgb(0x000000, 0.28))
        ctx.fillPath()
    }
}

func drawFills(_ ctx: CGContext) {
    for (bar, level, colors) in [(leftBar, leftLevel, warm), (rightBar, rightLevel, cool)] {
        let f = fillRect(bar, level: level)
        ctx.saveGState()
        ctx.addPath(capsule(f)); ctx.clip()
        linear(ctx, colors.map { rgb($0) }, from: CGPoint(x: 0, y: f.minY), to: CGPoint(x: 0, y: f.maxY))
        ctx.restoreGState()
    }
}

func drawKnobs(_ ctx: CGContext) {
    for (bar, level) in [(leftBar, leftLevel), (rightBar, rightLevel)] {
        let c = knobCenter(bar, level: level)
        let r = CGRect(x: c.x - knob / 2, y: c.y - knob / 2, width: knob, height: knob)
        ctx.saveGState()
        ctx.addEllipse(in: r); ctx.clip()
        linear(ctx, [rgb(0xFFFFFF), rgb(0xE6E8F5)], from: CGPoint(x: 0, y: r.minY), to: CGPoint(x: 0, y: r.maxY))
        ctx.restoreGState()
    }
}

// Separate layers for Icon Composer.
save(render { drawSlab($0) }, assets.appendingPathComponent("slab.png"))
save(render { drawTracks($0) }, assets.appendingPathComponent("tracks.png"))
save(render { drawFills($0) }, assets.appendingPathComponent("fills.png"))
save(render { drawKnobs($0) }, assets.appendingPathComponent("knobs.png"))

// MARK: Icon Composer document

let iconJSON = """
{
  "fill" : {
    "linear-gradient" : [
      "display-p3:0.18039,0.16471,0.47843,1.00000",
      "display-p3:0.03922,0.04314,0.12157,1.00000"
    ],
    "orientation" : {
      "start" : { "x" : 0.5, "y" : 0 },
      "stop" : { "x" : 0.5, "y" : 1 }
    }
  },
  "groups" : [
    {
      "layers" : [
        { "image-name" : "knobs.png", "name" : "knobs", "glass" : true }
      ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.55 },
      "specular" : true,
      "translucency" : { "enabled" : false, "value" : 0.5 }
    },
    {
      "layers" : [
        { "image-name" : "fills.png", "name" : "fills", "glass" : true }
      ],
      "shadow" : { "kind" : "layer-color", "opacity" : 0.6 },
      "specular" : true,
      "translucency" : { "enabled" : true, "value" : 0.2 }
    },
    {
      "layers" : [
        { "image-name" : "tracks.png", "name" : "tracks" },
        { "image-name" : "slab.png", "name" : "slab", "glass" : true }
      ],
      "shadow" : { "kind" : "neutral", "opacity" : 0.4 },
      "specular" : true,
      "translucency" : { "enabled" : true, "value" : 0.5 }
    }
  ],
  "supported-platforms" : {
    "squares" : [ "macOS" ]
  }
}
"""
try! iconJSON.write(to: iconDir.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)

// MARK: Flattened legacy icon (macOS 13–15)

/// Apple-style continuous squircle (superellipse, n = 5).
func squircle(_ r: CGRect) -> CGPath {
    let path = CGMutablePath()
    let n: CGFloat = 4.2
    let a = r.width / 2, b = r.height / 2
    for i in 0...720 {
        let t = CGFloat(i) / 720 * 2 * .pi
        let c = cos(t), s = sin(t)
        let x = pow(abs(c), 2 / n) * a * (c < 0 ? -1 : 1)
        let y = pow(abs(s), 2 / n) * b * (s < 0 ? -1 : 1)
        let p = CGPoint(x: r.midX + x, y: r.midY + y)
        i == 0 ? path.move(to: p) : path.addLine(to: p)
    }
    path.closeSubpath()
    return path
}

let legacy = render { ctx in
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = squircle(body)

    // Drop shadow under the tile.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: rgb(0x000000, 0.45))
    ctx.addPath(shape); ctx.setFillColor(rgb(bgBottom)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    linear(ctx, [rgb(bgTop), rgb(bgBottom)], from: CGPoint(x: 0, y: body.minY), to: CGPoint(x: 0, y: body.maxY))

    // Artwork, scaled from the full-bleed 1024 canvas into the 824 tile.
    ctx.translateBy(x: body.minX, y: body.minY)
    ctx.scaleBy(x: body.width / S, y: body.height / S)

    // Coloured bloom from each slider spilling onto the glass.
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    for (bar, level, hex) in [(leftBar, leftLevel, warm[1]), (rightBar, rightLevel, cool[1])] {
        let c = knobCenter(bar, level: level)
        let g = CGGradient(colorsSpace: space, colors: [rgb(hex, 0.55), rgb(hex, 0)] as CFArray, locations: nil)!
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: c.x, y: c.y + 120), startRadius: 0,
                               endCenter: CGPoint(x: c.x, y: c.y + 120), endRadius: 420, options: [])
    }
    drawSlab(ctx)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: slab, cornerWidth: slabRadius, cornerHeight: slabRadius, transform: nil))
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.35)); ctx.setLineWidth(4); ctx.strokePath()
    ctx.restoreGState()
    drawTracks(ctx)

    for (bar, level, colors) in [(leftBar, leftLevel, warm), (rightBar, rightLevel, cool)] {
        let f = fillRect(bar, level: level)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 50, color: rgb(colors[1], 0.9))
        ctx.addPath(capsule(f)); ctx.setFillColor(rgb(colors[1])); ctx.fillPath()
        ctx.restoreGState()
    }
    drawFills(ctx)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 10), blur: 24, color: rgb(0x000000, 0.45))
    drawKnobs(ctx)
    ctx.restoreGState()
    ctx.restoreGState()

    // Soft top gloss.
    ctx.saveGState()
    ctx.addPath(shape); ctx.clip()
    linear(ctx, [rgb(0xFFFFFF, 0.14), rgb(0xFFFFFF, 0)], from: CGPoint(x: 0, y: body.minY), to: CGPoint(x: 0, y: body.midY))
    ctx.restoreGState()

    ctx.addPath(shape)
    ctx.setStrokeColor(rgb(0xFFFFFF, 0.12)); ctx.setLineWidth(3); ctx.strokePath()
}
save(legacy, root.appendingPathComponent("legacy-1024.png"))
print("Icon written to \(root.path)")
