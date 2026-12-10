import AppKit
import CDisplayPrivate
import CoreGraphics

/// Thin, synchronous wrappers over CoreGraphics display configuration.
@MainActor
enum Displays {
    static func online() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    static func key(of id: CGDirectDisplayID) -> DisplayKey {
        DisplayKey(vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id), serial: CGDisplaySerialNumber(id))
    }

    /// Finds the LG: exact serial first, then the same model (e.g. after a
    /// replacement panel or an EDID that hides the serial).
    static func find(_ key: DisplayKey) -> CGDirectDisplayID? {
        let ids = online()
        return ids.first { self.key(of: $0) == key } ?? ids.first { self.key(of: $0).sameModel(as: key) }
    }

    static func name(of id: CGDirectDisplayID) -> String {
        for screen in NSScreen.screens {
            if let n = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber, n.uint32Value == id {
                return screen.localizedName
            }
        }
        return CGDisplayIsBuiltin(id) != 0 ? "Built-in Display" : "Display \(id)"
    }

    /// CGS mode flag bit 0: the mode can drive the desktop.
    private static let usableFlag: UInt32 = 0x1

    static func info(_ d: SDModeDescription) -> ModeInfo {
        let density = max(Double(d.density), 1)
        return ModeInfo(
            width: Int(d.width), height: Int(d.height),
            pixelWidth: Int((Double(d.width) * density).rounded()),
            pixelHeight: Int((Double(d.height) * density).rounded()),
            refreshRate: Double(d.refreshRate), ioModeID: Int32(bitPattern: d.modeNumber),
            isUsable: d.flags & usableFlag != 0
        )
    }

    /// Every mode macOS generated for the display, including the scaled
    /// HiDPI modes the public API hides (2048×864 HiDPI on the LG). Each
    /// mode's `ioModeID` is its CGS index, used by `apply(modeIndex:to:)`.
    static func modes(of id: CGDirectDisplayID) -> [ModeInfo] {
        let count = SDModeCount(id)
        guard count > 0 else { return [] }
        var result: [ModeInfo] = []
        result.reserveCapacity(Int(count))
        var description = SDModeDescription()
        for index in 0..<count where SDModeAt(id, index, &description) {
            var mode = info(description)
            mode.ioModeID = index
            result.append(mode)
        }
        return result
    }

    static func current(of id: CGDirectDisplayID) -> ModeInfo? {
        let index = SDCurrentModeIndex(id)
        var description = SDModeDescription()
        guard index >= 0, SDModeAt(id, index, &description) else { return nil }
        var mode = info(description)
        mode.ioModeID = index
        return mode
    }

    /// Switches one display to a CGS mode, permanently (survives logout),
    /// without touching any other display.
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

/// Reads the DisplayPort link the Mac negotiated for the external display.
enum LinkInfo {
    struct Link: Sendable, Equatable {
        var lanes: Int
        var rateDescription: String
        var summary: String { "DisplayPort \(lanes) lane\(lanes == 1 ? "" : "s") · \(rateDescription)" }
    }

    static func external() -> Link? {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("IOPortTransportStateDisplayPort")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }
        // One entry per USB-C port; only the port driving a display has a link.
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard let lanes = IORegistryEntryCreateCFProperty(service, "LaneCount" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Int,
                let rate = IORegistryEntryCreateCFProperty(service, "LinkRateDescription" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
            else { continue }
            return Link(lanes: lanes, rateDescription: rate)
        }
        return nil
    }
}
