import CoreGraphics
import Foundation

/// Identifies a physical display across reconnects (display IDs can change).
struct DisplayKey: Hashable, Codable, Sendable, CustomStringConvertible {
    var vendor: UInt32
    var model: UInt32
    var serial: UInt32

    var description: String { String(format: "%04X:%04X #%u", vendor, model, serial) }

    /// Stable string used to store per-display settings.
    var storageKey: String { String(format: "%04X-%04X-%u", vendor, model, serial) }

    /// Same make and model, ignoring the serial number.
    func sameModel(as other: DisplayKey) -> Bool { vendor == other.vendor && model == other.model }
}

/// A plain-value copy of one display mode, so matching logic is testable.
struct ModeInfo: Hashable, Sendable, Identifiable {
    var width: Int
    var height: Int
    var pixelWidth: Int
    var pixelHeight: Int
    var refreshRate: Double
    var ioModeID: Int32
    var isUsable: Bool
    /// macOS's "Default for display" size.
    var isDefault = false

    var id: Int32 { ioModeID }
    var isHiDPI: Bool { pixelWidth > width }
    var sizeLabel: String { "\(width) × \(height)" }
    var refreshLabel: String { refreshRate > 0 ? "\(Int(refreshRate.rounded())) Hz" : "–" }
    var summary: String { "\(sizeLabel)\(isHiDPI ? " HiDPI" : "") · \(refreshLabel)" }
    var backingLabel: String { "\(pixelWidth) × \(pixelHeight)" }
}

/// What the user wants a display to look like.
struct ModeTarget: Codable, Hashable, Sendable {
    var width: Int
    var height: Int
    var hiDPI: Bool
    var refreshRate: Double

    init(width: Int, height: Int, hiDPI: Bool, refreshRate: Double) {
        self.width = width
        self.height = height
        self.hiDPI = hiDPI
        self.refreshRate = refreshRate
    }

    init(_ mode: ModeInfo) {
        self.init(width: mode.width, height: mode.height, hiDPI: mode.isHiDPI, refreshRate: mode.refreshRate.rounded())
    }

    var sizeLabel: String { "\(width) × \(height)" }
    var summary: String { "\(sizeLabel)\(hiDPI ? " HiDPI" : "") · \(Int(refreshRate.rounded())) Hz" }

    /// Same size and sharpness, any refresh rate.
    func sameSize(as m: ModeInfo) -> Bool { width == m.width && height == m.height && hiDPI == m.isHiDPI }
}

enum ModeMatcher {
    /// The best available mode for `target`: same size and HiDPI-ness, the
    /// closest refresh rate, then the largest backing store (sharpest).
    static func best(for target: ModeTarget, in modes: [ModeInfo]) -> ModeInfo? {
        modes
            .filter { $0.isUsable && target.sameSize(as: $0) }
            .min { rank($0, target) < rank($1, target) }
    }

    /// True when `current` already is (an equivalent of) the best mode, so no
    /// switch is needed. Duplicate modes that differ only in their mode ID
    /// count as equal, which avoids needless flicker.
    static func satisfies(_ current: ModeInfo, target: ModeTarget, in modes: [ModeInfo]) -> Bool {
        guard let best = best(for: target, in: modes) else { return false }
        return current.width == best.width && current.height == best.height &&
            current.pixelWidth == best.pixelWidth && current.pixelHeight == best.pixelHeight &&
            abs(current.refreshRate - best.refreshRate) < 0.5
    }

    /// Distinct sizes for a picker, largest first (one entry per size and sharpness).
    static func sizes(in modes: [ModeInfo], hiDPIOnly: Bool = false) -> [ModeInfo] {
        var seen = Set<String>()
        return modes
            .filter { $0.isUsable && (!hiDPIOnly || $0.isHiDPI) }
            .sorted { ($0.width, $0.height, $0.refreshRate, $0.pixelWidth) > ($1.width, $1.height, $1.refreshRate, $1.pixelWidth) }
            .filter { seen.insert("\($0.width)x\($0.height)x\($0.isHiDPI)").inserted }
    }

    /// Refresh rates available for a size, highest first.
    static func refreshRates(for target: ModeTarget, in modes: [ModeInfo]) -> [Double] {
        let rates = modes.filter { $0.isUsable && target.sameSize(as: $0) }.map { $0.refreshRate.rounded() }
        return Array(Set(rates)).filter { $0 > 0 }.sorted(by: >)
    }

    /// The same size at the highest refresh rate it supports.
    static func fastest(_ size: ModeInfo, in modes: [ModeInfo]) -> ModeTarget {
        var target = ModeTarget(size)
        if let top = refreshRates(for: target, in: modes).first { target.refreshRate = top }
        return target
    }

    private static func rank(_ m: ModeInfo, _ t: ModeTarget) -> (Double, Int) {
        (abs(m.refreshRate - t.refreshRate), -(m.pixelWidth * m.pixelHeight))
    }
}

/// A saved look for one display: resolution, HDR and brightness.
struct Preset: Codable, Hashable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    var mode: ModeTarget?
    var hdr: Bool?
    var brightness: Double?

    var summary: String {
        var parts: [String] = []
        if let mode { parts.append(mode.summary) }
        if let hdr { parts.append(hdr ? "HDR on" : "HDR off") }
        if let brightness { parts.append("\(Int((brightness * 100).rounded()))%") }
        return parts.joined(separator: " · ")
    }
}

/// Everything SupremeDisplay remembers about one display.
struct DisplayConfig: Codable, Equatable, Sendable {
    /// Keep `mode` and `hdr` applied: re-applies after sleep, replugs and macOS changes.
    var lock = false
    var mode: ModeTarget?
    var hdr: Bool?
    /// Brightness level. 1 = normal. Below 1 dims; above 1 uses HDR/XDR headroom.
    var brightness = 1.0
    var presets: [Preset] = []

    init() {}

    // Tolerant decoding: settings written by an older version keep working.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lock = try c.decodeIfPresent(Bool.self, forKey: .lock) ?? false
        mode = try c.decodeIfPresent(ModeTarget.self, forKey: .mode)
        hdr = try c.decodeIfPresent(Bool.self, forKey: .hdr)
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 1
        presets = try c.decodeIfPresent([Preset].self, forKey: .presets) ?? []
    }
}

/// MCCS input source values (VCP 0x60). Monitors differ; these are the common ones.
enum InputSource: UInt16, CaseIterable, Identifiable, Sendable {
    case vga1 = 0x01
    case dvi1 = 0x03
    case dvi2 = 0x04
    case displayPort1 = 0x0F
    case displayPort2 = 0x10
    case hdmi1 = 0x11
    case hdmi2 = 0x12
    case usbC = 0x1B

    var id: UInt16 { rawValue }

    var title: String {
        switch self {
        case .vga1: "VGA"
        case .dvi1: "DVI 1"
        case .dvi2: "DVI 2"
        case .displayPort1: "DisplayPort 1"
        case .displayPort2: "DisplayPort 2"
        case .hdmi1: "HDMI 1"
        case .hdmi2: "HDMI 2"
        case .usbC: "USB-C"
        }
    }

    /// Monitors often report the value with extra bits set in the high byte.
    init?(reported: UInt16) { self.init(rawValue: reported & 0xFF) }
}

/// Brightness arithmetic shared by the UI, keys and tests.
enum BrightnessMath {
    /// One brightness-key press.
    static let step = 1.0 / 16

    /// The next level after a key press: steps of 1/16, snapping to the grid,
    /// limited to 0...maximum.
    static func stepped(_ level: Double, up: Bool, maximum: Double) -> Double {
        let grid = (level / step).rounded()
        let next = (grid + (up ? 1 : -1)) * step
        return min(max(next, 0), max(maximum, 1))
    }

    /// Splits a level into the hardware part (0...1, for DDC or the built-in
    /// panel) and the software gain applied through the gamma table.
    /// Hardware displays keep gain 1 below 100%; software-only displays use the gain for everything.
    static func split(_ level: Double, hasHardware: Bool) -> (hardware: Double, gain: Double) {
        if hasHardware {
            return level > 1 ? (1, level) : (max(level, 0), 1)
        }
        return (1, max(level, 0))
    }
}
