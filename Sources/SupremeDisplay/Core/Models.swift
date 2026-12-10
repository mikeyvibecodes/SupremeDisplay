import CoreGraphics
import Foundation

/// Identifies a physical display across reconnects (display IDs can change).
struct DisplayKey: Hashable, Codable, Sendable, CustomStringConvertible {
    var vendor: UInt32
    var model: UInt32
    var serial: UInt32

    var description: String { String(format: "%04X:%04X #%u", vendor, model, serial) }

    /// Same make and model, ignoring the serial number.
    func sameModel(as other: DisplayKey) -> Bool { vendor == other.vendor && model == other.model }
}

/// A plain-value copy of a `CGDisplayMode`, so matching logic is testable.
struct ModeInfo: Hashable, Sendable, Identifiable {
    var width: Int
    var height: Int
    var pixelWidth: Int
    var pixelHeight: Int
    var refreshRate: Double
    var ioModeID: Int32
    var isUsable: Bool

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

    var summary: String {
        "\(width) × \(height)\(hiDPI ? " HiDPI" : "") · \(Int(refreshRate.rounded())) Hz"
    }
}

enum ModeMatcher {
    /// The best available mode for `target`: same size and HiDPI-ness, the
    /// closest refresh rate, then the largest backing store (sharpest).
    static func best(for target: ModeTarget, in modes: [ModeInfo]) -> ModeInfo? {
        modes
            .filter { $0.isUsable && $0.width == target.width && $0.height == target.height && $0.isHiDPI == target.hiDPI }
            .min { rank($0, target) < rank($1, target) }
    }

    /// True when `current` already is (an equivalent of) the best mode, so no
    /// switch is needed. Duplicate modes that differ only in their I/O mode ID
    /// count as equal, which avoids needless flicker.
    static func satisfies(_ current: ModeInfo, target: ModeTarget, in modes: [ModeInfo]) -> Bool {
        guard let best = best(for: target, in: modes) else { return false }
        return current.width == best.width && current.height == best.height &&
            current.pixelWidth == best.pixelWidth && current.pixelHeight == best.pixelHeight &&
            abs(current.refreshRate - best.refreshRate) < 0.5
    }

    /// Distinct sizes for a picker, largest first.
    static func sizes(in modes: [ModeInfo], hiDPIOnly: Bool) -> [ModeInfo] {
        var seen = Set<String>()
        return modes
            .filter { $0.isUsable && (!hiDPIOnly || $0.isHiDPI) }
            .sorted { ($0.width, $0.height, $0.refreshRate) > ($1.width, $1.height, $1.refreshRate) }
            .filter { seen.insert("\($0.width)x\($0.height)x\($0.isHiDPI)").inserted }
    }

    /// Refresh rates available for a given size, highest first.
    static func refreshRates(for target: ModeTarget, in modes: [ModeInfo]) -> [Double] {
        let rates = modes
            .filter { $0.isUsable && $0.width == target.width && $0.height == target.height && $0.isHiDPI == target.hiDPI }
            .map { $0.refreshRate.rounded() }
        return Array(Set(rates)).sorted(by: >)
    }

    private static func rank(_ m: ModeInfo, _ t: ModeTarget) -> (Double, Int) {
        (abs(m.refreshRate - t.refreshRate), -(m.pixelWidth * m.pixelHeight))
    }
}
