import AppKit
import CoreGraphics
import Foundation
import ServiceManagement

/// Software brightness through the display's gamma table, for when DDC can't
/// reach the monitor.
///
/// - Below 100 % it dims. Above 100 % it brightens into the HDR (EDR)
///   headroom: with HDR on, table values above 1.0 map past SDR white. This
///   only works with HDR on, and is capped at 200 % and at the headroom macOS
///   reports (2.48× on the LG).
/// - Scaling is done in linear light (decode, multiply, re-encode), so the
///   tone curve keeps its shape. Scaling the encoded values instead would
///   overshoot by gain^2.2 and clip highlights.
/// - At exactly 100 % the table is left alone, so the ColorSync profile and
///   the signal are untouched. Night Shift works in a separate stage and is
///   unaffected either way.
@MainActor
enum SoftwareBrightness {
    static let minimum = 0.15
    static let boostCap = 2.0
    private static let tableSize = 256

    /// The highest level the LG can show right now: above 1 only with HDR on.
    static func maximum(for id: CGDirectDisplayID) -> Double {
        let screen = NSScreen.screens.first {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
        }
        let headroom = Double(screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1)
        return min(max(headroom, 1), boostCap)
    }

    /// Gamma table for `level` (linear-light gain), 2.2 encoding.
    nonisolated static func table(for level: Double, size: Int = 256) -> [CGGammaValue] {
        (0..<size).map { i in
            let encoded = Double(i) / Double(size - 1)
            return CGGammaValue(pow(pow(encoded, 2.2) * level, 1 / 2.2))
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
        guard CGGetDisplayTransferByTable(id, UInt32(tableSize), &r, &g, &b, &count) == .success, count > 0 else { return false }
        let expected = table(for: level, size: Int(count))
        return abs(r[Int(count) - 1] - expected[Int(count) - 1]) < 0.01 && abs(r[Int(count) / 2] - expected[Int(count) / 2]) < 0.01
    }

    static func restore() { CGDisplayRestoreColorSyncSettings() }
}

/// macOS text smoothing ("stem darkening"). Off renders thinner, crisper
/// glyphs on HiDPI; apps pick the change up when they relaunch.
enum FontSmoothing {
    private static var key: CFString { "AppleFontSmoothing" as CFString }

    static var isOff: Bool {
        let value = CFPreferencesCopyValue(key, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        return (value as? Int) == 0
    }

    static func setOff(_ off: Bool) {
        let value: CFPropertyList? = off ? NSNumber(value: 0) : nil
        CFPreferencesSetValue(key, value, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
        CFPreferencesSynchronize(kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesCurrentHost)
    }
}

@MainActor
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    @discardableResult
    static func set(_ enabled: Bool) -> Bool {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return true
        } catch {
            Log.info("login item \(enabled ? "register" : "unregister") failed: \(error.localizedDescription)")
            return false
        }
    }
}

/// Persistent settings. Defaults are the LG-tuned choices.
@MainActor
final class Settings {
    static let shared = Settings()
    private let defaults = UserDefaults.standard

    private enum Key {
        static let preset = "picturePreset"
        static let lock = "lockEnabled"
        static let brightness = "softwareBrightness"
        static let firstRunDone = "firstRunDone"
    }

    var preset: PicturePreset {
        get { defaults.string(forKey: Key.preset).flatMap(PicturePreset.init) ?? .sharp }
        set { defaults.set(newValue.rawValue, forKey: Key.preset) }
    }

    /// When on, the mode and HDR state are re-applied whenever macOS changes them.
    var lockEnabled: Bool {
        get { defaults.object(forKey: Key.lock) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.lock) }
    }

    var softwareBrightness: Double {
        get { defaults.object(forKey: Key.brightness) as? Double ?? 1 }
        set { defaults.set(newValue, forKey: Key.brightness) }
    }

    var firstRunDone: Bool {
        get { defaults.bool(forKey: Key.firstRunDone) }
        set { defaults.set(newValue, forKey: Key.firstRunDone) }
    }
}

enum Log {
    static func info(_ message: String) {
        let line = "[\(ISO8601DateFormatter().string(from: Date()))] \(message)"
        FileHandle.standardError.write(Data((line + "\n").utf8))
    }
}
