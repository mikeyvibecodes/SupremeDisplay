// Draws the SupremeDisplay app icon.
// Usage: swift scripts/make-icon.swift <AppIcon.iconset dir> [logo.png]
//
// Idea: a crisp monitor whose screen goes from a soft, blurry half to a sharp
// pixel grid, with a bright four-point sparkle: "sharper display".

import AppKit

let out = CommandLine.arguments[1]
let logoPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : nil
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}
func rr(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }

/// Draws at 1024×1024 (top-left origin); callers scale.
func draw(_ ctx: CGContext) {
    // Background squircle (Apple grid: 824 body, 100 margin)
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let bg = rr(body, 185)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 12), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
    color(0x1E1B4B).setFill(); bg.fill()
    ctx.restoreGState()
    ctx.saveGState(); bg.addClip()
    NSGradient(colors: [color(0x4C1D95), color(0x1E1B4B), color(0x0B0A24)])!.draw(in: body, angle: 90)
    NSGradient(colors: [color(0xA78BFA, 0.45), color(0xA78BFA, 0)])!
        .draw(fromCenter: NSPoint(x: 512, y: 440), radius: 0, toCenter: NSPoint(x: 512, y: 440), radius: 440, options: [])
    ctx.restoreGState()

    ctx.translateBy(x: 0, y: 36)

    // Monitor (wide)
    let mon = NSRect(x: 190, y: 270, width: 644, height: 380)
    color(0xF3F4F6).setFill(); rr(mon, 38).fill()
    let screen = mon.insetBy(dx: 22, dy: 22)
    ctx.saveGState(); rr(screen, 20).addClip()
    NSGradient(colors: [color(0x6366F1), color(0xA855F7), color(0xEC4899)])!.draw(in: screen, angle: -25)
    // Left half: soft blobs (blurry). Right half: crisp pixel grid (sharp).
    let half = screen.midX
    for (i, c) in [0xC4B5FD, 0xF9A8D4, 0x93C5FD].enumerated() {
        let r = NSRect(x: screen.minX + 30 + CGFloat(i) * 70, y: screen.minY + 70 + CGFloat(i % 2) * 90, width: 150, height: 150)
        NSGradient(colors: [color(UInt32(c), 0.55), color(UInt32(c), 0)])!
            .draw(fromCenter: NSPoint(x: r.midX, y: r.midY), radius: 0, toCenter: NSPoint(x: r.midX, y: r.midY), radius: 85, options: [])
    }
    color(0x0B0A24, 0.22).setFill()
    NSRect(x: half, y: screen.minY, width: screen.maxX - half, height: screen.height).fill()
    let cell: CGFloat = 26
    var y = screen.minY + 12
    var row = 0
    while y + cell < screen.maxY - 6 {
        var x = half + 14
        var col = 0
        while x + cell < screen.maxX - 8 {
            let lit = (row + col) % 3 != 0
            color(0xFFFFFF, lit ? 0.85 : 0.25).setFill()
            rr(NSRect(x: x, y: y, width: cell - 7, height: cell - 7), 4).fill()
            x += cell; col += 1
        }
        y += cell; row += 1
    }
    // divider
    color(0xFFFFFF, 0.9).setFill()
    NSRect(x: half - 2, y: screen.minY, width: 4, height: screen.height).fill()
    ctx.restoreGState()

    // Stand
    color(0xD1D5DB).setFill()
    NSRect(x: mon.midX - 34, y: mon.maxY, width: 68, height: 78).fill()
    rr(NSRect(x: mon.midX - 130, y: mon.maxY + 72, width: 260, height: 24), 12).fill()

    // Sparkle, top right of the monitor
    let c = NSPoint(x: 790, y: 270), r: CGFloat = 92, w: CGFloat = 22
    let star = NSBezierPath()
    star.move(to: NSPoint(x: c.x, y: c.y - r))
    star.curve(to: NSPoint(x: c.x + r, y: c.y), controlPoint1: NSPoint(x: c.x + w * 0.4, y: c.y - w), controlPoint2: NSPoint(x: c.x + w, y: c.y - w * 0.4))
    star.curve(to: NSPoint(x: c.x, y: c.y + r), controlPoint1: NSPoint(x: c.x + w, y: c.y + w * 0.4), controlPoint2: NSPoint(x: c.x + w * 0.4, y: c.y + w))
    star.curve(to: NSPoint(x: c.x - r, y: c.y), controlPoint1: NSPoint(x: c.x - w * 0.4, y: c.y + w), controlPoint2: NSPoint(x: c.x - w, y: c.y + w * 0.4))
    star.curve(to: NSPoint(x: c.x, y: c.y - r), controlPoint1: NSPoint(x: c.x - w, y: c.y - w * 0.4), controlPoint2: NSPoint(x: c.x - w * 0.4, y: c.y - w))
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 30, color: color(0xFDE68A, 0.9).cgColor)
    color(0xFEF3C7).setFill(); star.fill()
    ctx.restoreGState()
}

func render(_ size: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let g = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: g.cgContext, flipped: true)
    let ctx = g.cgContext
    let scale = CGFloat(size) / 1024
    ctx.translateBy(x: 0, y: CGFloat(size))
    ctx.scaleBy(x: scale, y: -scale)
    draw(ctx)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
if let logoPath { try! render(1024).write(to: URL(fileURLWithPath: logoPath)) }
