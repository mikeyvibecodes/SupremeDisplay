import AppKit
import CDisplayPrivate
import CoreGraphics

/// Thin, synchronous wrappers over CoreGraphics display configuration.
@MainActor
enum Displays {
    /// Every connected, enabled display (a disabled MacBook screen is not listed).
    static func online() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        // Hardware-mirrored secondaries can't be configured on their own, and
        // placeholders aren't real screens.
        return ids.prefix(Int(count)).filter {
            CGDisplayMirrorsDisplay($0) == kCGNullDirectDisplay
                && !isPlaceholder(vendor: CGDisplayVendorNumber($0), model: CGDisplayModelNumber($0))
        }
    }

    /// macOS adds a stand-in display ("unkn"/"virt") when the last real screen
    /// goes away, e.g. unplugging the monitor while the MacBook screen is off.
    /// Counting it as a monitor would keep the MacBook screen off with nothing to see.
    nonisolated static func isPlaceholder(vendor: UInt32, model: UInt32) -> Bool {
        vendor == 0x756E_6B6E  // 'unkn'
    }

    static func key(of id: CGDirectDisplayID) -> DisplayKey {
        DisplayKey(vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id), serial: CGDisplaySerialNumber(id))
    }

    static func isBuiltin(_ id: CGDirectDisplayID) -> Bool { CGDisplayIsBuiltin(id) != 0 }

    static func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }
    }

    static func id(of screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    static func name(of id: CGDirectDisplayID) -> String {
        if let name = screen(for: id)?.localizedName, !name.isEmpty { return name }
        return isBuiltin(id) ? "MacBook Screen" : "Display \(id)"
    }

    /// The display under the mouse pointer.
    static func underMouse() -> CGDirectDisplayID? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) }.flatMap(id(of:))
    }

    /// Headroom above SDR white the display can show (1 = none). >1 for HDR
    /// mode on external displays and for XDR panels.
    static func edrHeadroom(of id: CGDirectDisplayID) -> Double {
        Double(screen(for: id)?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1)
    }

    // MARK: Modes

    /// CGS mode flag bit 0: the mode can drive the desktop.
    private static let usableFlag: UInt32 = 0x1
    private static let defaultFlag: UInt32 = 0x4  // kDisplayModeDefaultFlag

    static func info(_ d: SDModeDescription, index: Int32) -> ModeInfo {
        let density = max(Double(d.density), 1)
        return ModeInfo(
            width: Int(d.width), height: Int(d.height),
            pixelWidth: Int((Double(d.width) * density).rounded()),
            pixelHeight: Int((Double(d.height) * density).rounded()),
            refreshRate: Double(d.refreshRate), ioModeID: index,
            isUsable: d.flags & usableFlag != 0,
            isDefault: d.flags & defaultFlag != 0
        )
    }

    /// Every mode macOS generated for the display, including the scaled HiDPI
    /// modes the public API hides. Each mode's `ioModeID` is its CGS index.
    static func modes(of id: CGDirectDisplayID) -> [ModeInfo] {
        let count = SDModeCount(id)
        guard count > 0 else { return [] }
        var result: [ModeInfo] = []
        result.reserveCapacity(Int(count))
        var description = SDModeDescription()
        for index in 0..<count where SDModeAt(id, index, &description) {
            result.append(info(description, index: index))
        }
        return result
    }

    static func current(of id: CGDirectDisplayID) -> ModeInfo? {
        let index = SDCurrentModeIndex(id)
        var description = SDModeDescription()
        guard index >= 0, SDModeAt(id, index, &description) else { return nil }
        return info(description, index: index)
    }

    /// Switches one display to a CGS mode, permanently (survives logout).
    static func apply(modeIndex: Int32, to id: CGDirectDisplayID) -> CGError {
        CGError(rawValue: SDApplyModeIndex(id, modeIndex, true)) ?? .failure
    }
}

/// HDR on/off through SkyLight (what System Settings' HDR switch does).
@MainActor
enum HDR {
    static func isSupported(_ id: CGDirectDisplayID) -> Bool { SDHDRAvailable() && SDDisplaySupportsHDR(id) }
    static func isEnabled(_ id: CGDirectDisplayID) -> Bool { SDDisplayIsHDREnabled(id) }

    @discardableResult
    static func set(_ enabled: Bool, on id: CGDirectDisplayID) -> Bool {
        SDDisplaySetHDREnabled(id, enabled) == 0
    }
}

/// The built-in panel's own brightness (what the keyboard keys change).
@MainActor
enum NativeBrightness {
    static func isAvailable(_ id: CGDirectDisplayID) -> Bool { SDNativeBrightnessAvailable(id) }

    static func get(_ id: CGDirectDisplayID) -> Double? {
        let value = SDNativeBrightness(id)
        return value >= 0 ? Double(value) : nil
    }

    @discardableResult
    static func set(_ value: Double, on id: CGDirectDisplayID) -> Bool {
        SDSetNativeBrightness(id, Float(min(max(value, 0), 1)))
    }
}

/// Turning the MacBook screen off and back on without closing the lid. macOS
/// then treats it as unplugged: windows move to the other displays.
@MainActor
enum BuiltInScreen {
    /// Scope for the change: `.forSession` keeps it while SupremeDisplay
    /// restarts; SupremeDisplay always turns the screen back on when it quits
    /// or when no other display is left.
    static let scope = CGConfigureOption.forSession

    static var isAvailable: Bool { SDDisplayEnableAvailable() }

    @discardableResult
    static func set(_ enabled: Bool, id: CGDirectDisplayID) -> CGError {
        CGError(rawValue: SDSetDisplayEnabled(id, enabled, Int32(scope.rawValue))) ?? .failure
    }
}

/// The MacBook lid.
enum Lid {
    static var isClosed: Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        return (value as? Bool) ?? false
    }
}

/// Reads the DisplayPort link the Mac negotiated for an external display.
enum LinkInfo {
    struct Link: Sendable, Equatable {
        var lanes: Int
        var rateDescription: String
        var summary: String { "DisplayPort \(lanes) lane\(lanes == 1 ? "" : "s") · \(rateDescription)" }
    }

    /// Links of every USB-C port that's driving a display.
    static func all() -> [Link] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOPortTransportStateDisplayPort"), &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }
        var links: [Link] = []
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard let lanes = IORegistryEntryCreateCFProperty(service, "LaneCount" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int, lanes > 0,
                let rate = IORegistryEntryCreateCFProperty(service, "LinkRateDescription" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            else { continue }
            links.append(Link(lanes: lanes, rateDescription: rate))
        }
        return links
    }
}
