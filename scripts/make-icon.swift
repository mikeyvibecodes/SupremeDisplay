// Renders AppIcon.iconset PNGs: a rounded tile with a wide (21:9) display glyph.
import AppKit

let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func render(_ size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.09
    let tile = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset),
                            xRadius: s * 0.19, yRadius: s * 0.19)
    NSGradient(colors: [NSColor(calibratedRed: 0.10, green: 0.12, blue: 0.20, alpha: 1),
                        NSColor(calibratedRed: 0.16, green: 0.22, blue: 0.42, alpha: 1)])!.draw(in: tile, angle: -90)
    // 21:9 screen
    let w = s * 0.62, h = w * 9 / 21
    let screen = NSRect(x: (s - w) / 2, y: s * 0.44, width: w, height: h)
    let bezel = NSBezierPath(roundedRect: screen, xRadius: s * 0.025, yRadius: s * 0.025)
    NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
    bezel.fill()
    let glass = NSBezierPath(roundedRect: screen.insetBy(dx: s * 0.018, dy: s * 0.018), xRadius: s * 0.012, yRadius: s * 0.012)
    NSGradient(colors: [NSColor(calibratedRed: 0.27, green: 0.55, blue: 1.0, alpha: 1),
                        NSColor(calibratedRed: 0.55, green: 0.35, blue: 1.0, alpha: 1)])!.draw(in: glass, angle: -20)
    // stand
    NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
    NSBezierPath(rect: NSRect(x: s / 2 - s * 0.025, y: s * 0.33, width: s * 0.05, height: s * 0.11)).fill()
    NSBezierPath(roundedRect: NSRect(x: s / 2 - s * 0.14, y: s * 0.30, width: s * 0.28, height: s * 0.04),
                 xRadius: s * 0.02, yRadius: s * 0.02).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! render(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    try! render(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
