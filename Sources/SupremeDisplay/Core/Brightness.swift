import AppKit
import CoreGraphics
import Metal
import QuartzCore

/// Software brightness through a display's gamma table.
///
/// - Below 100 % it dims, all the way to black (for monitors without DDC, or
///   below what the panel itself can do).
/// - Above 100 % it brightens into the HDR/XDR headroom: when the display can
///   show values past SDR white, table values above 1.0 land there.
/// - Scaling happens in linear light (decode, multiply, re-encode), so the
///   tone curve keeps its shape and highlights don't clip.
/// - At exactly 100 % the table is left alone. Night Shift and True Tone run
///   in a separate stage and are unaffected.
@MainActor
enum SoftwareBrightness {
    /// Highest boost offered, whatever the display reports.
    static let boostCap = 2.0
    private static let tableSize = 256

    /// The highest level a display can show now (1 = no headroom).
    static func maximum(for id: CGDirectDisplayID) -> Double {
        min(max(Displays.edrHeadroom(of: id), 1), boostCap)
    }

    /// Gamma table for `level` (linear-light gain), 2.2 encoding.
    nonisolated static func table(for level: Double, size: Int = 256) -> [CGGammaValue] {
        (0..<size).map { i in
            let encoded = Double(i) / Double(size - 1)
            return CGGammaValue(pow(pow(encoded, 2.2) * max(level, 0), 1 / 2.2))
        }
    }

    @discardableResult
    static func apply(_ level: Double, to id: CGDirectDisplayID) -> Bool {
        var table = table(for: level, size: tableSize)
        return CGSetDisplayTransferByTable(id, UInt32(tableSize), &table, &table, &table) == .success
    }

    /// True when the display's current table still matches `level` (macOS can
    /// reset gamma on wake, HDR changes and ColorSync reloads).
    static func isApplied(_ level: Double, to id: CGDirectDisplayID) -> Bool {
        var r = [CGGammaValue](repeating: 0, count: tableSize), g = r, b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, UInt32(tableSize), &r, &g, &b, &count) == .success, count > 1 else { return false }
        let expected = table(for: level, size: Int(count))
        let last = Int(count) - 1, mid = Int(count) / 2
        return abs(r[last] - expected[last]) < 0.01 && abs(r[mid] - expected[mid]) < 0.01
    }

    /// The brightest output the current gamma table allows (1 = normal), in linear light.
    static func peak(of id: CGDirectDisplayID) -> Double {
        var r = [CGGammaValue](repeating: 0, count: tableSize), g = r, b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, UInt32(tableSize), &r, &g, &b, &count) == .success, count > 1 else { return 1 }
        return pow(Double(r[Int(count) - 1]), 2.2)
    }

    /// Restores every display's ColorSync table (macOS has no per-display call).
    static func restoreAll() { CGDisplayRestoreColorSyncSettings() }
}

/// Experimental: unlocks XDR headroom on MacBook Pro panels.
///
/// macOS only raises an XDR panel past SDR white while HDR content is on
/// screen. This keeps a single EDR pixel on screen, which makes the headroom
/// available to the gamma-table boost above.
@MainActor
final class EDRBooster {
    private var windows: [CGDirectDisplayID: NSWindow] = [:]

    func isActive(on id: CGDirectDisplayID) -> Bool { windows[id] != nil }
    var activeCount: Int { windows.count }

    func enable(on id: CGDirectDisplayID) {
        guard windows[id] == nil, let screen = Displays.screen(for: id), let device = MTLCreateSystemDefaultDevice() else { return }
        let frame = NSRect(x: screen.frame.minX, y: screen.frame.minY, width: 1, height: 1)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.ignoresMouseEvents = true
        window.hasShadow = false
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]

        let layer = CAMetalLayer()
        layer.device = device
        layer.pixelFormat = .rgba16Float
        layer.wantsExtendedDynamicRangeContent = true
        layer.colorspace = CGColorSpace(name: CGColorSpace.extendedLinearDisplayP3)
        layer.drawableSize = CGSize(width: 1, height: 1)
        let view = NSView(frame: NSRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        view.layer = layer
        window.contentView = view
        window.orderFrontRegardless()
        windows[id] = window

        // Draw one EDR-white pixel.
        let headroom = Double(screen.maximumPotentialExtendedDynamicRangeColorComponentValue)
        guard let drawable = layer.nextDrawable(), let queue = device.makeCommandQueue(),
              let buffer = queue.makeCommandBuffer() else { return }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = drawable.texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        pass.colorAttachments[0].clearColor = MTLClearColor(red: headroom, green: headroom, blue: headroom, alpha: 1)
        buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
        buffer.present(drawable)
        buffer.commit()
    }

    func disable(on id: CGDirectDisplayID) {
        windows.removeValue(forKey: id)?.orderOut(nil)
    }

    func disableAll() {
        windows.values.forEach { $0.orderOut(nil) }
        windows.removeAll()
    }
}
