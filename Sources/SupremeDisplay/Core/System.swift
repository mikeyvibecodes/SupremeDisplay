import AppKit
import Foundation
import ServiceManagement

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

/// Persistent settings: app-wide switches plus one `DisplayConfig` per display.
@MainActor
final class Settings {
    static let shared = Settings()
    private let defaults: UserDefaults
    private let legacySuite: String

    /// `legacySuite`: where the earlier LG-only build kept its settings.
    init(defaults: UserDefaults = .standard, legacySuite: String = "com.supremedisplay.app") {
        self.defaults = defaults
        self.legacySuite = legacySuite
    }

    private enum Key {
        static let displays = "displayConfigs"
        static let brightnessKeys = "brightnessKeys"
        static let builtInOff = "builtInOff"
        static let builtInID = "builtInDisplayID"
        static let firstRunDone = "firstRunDone"
        static let migrated = "migratedFromLGBuild"
    }

    // MARK: Per display

    private var configs: [String: DisplayConfig] {
        get {
            guard let data = defaults.data(forKey: Key.displays) else { return [:] }
            return (try? JSONDecoder().decode([String: DisplayConfig].self, from: data)) ?? [:]
        }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.displays) }
    }

    /// Settings for a display: exact match first, then the same model (e.g.
    /// after a replacement or an EDID that hides the serial).
    func config(for key: DisplayKey) -> DisplayConfig? {
        let all = configs
        if let exact = all[key.storageKey] { return exact }
        let prefix = String(format: "%04X-%04X-", key.vendor, key.model)
        return all.first { $0.key.hasPrefix(prefix) }?.value
    }

    func setConfig(_ config: DisplayConfig, for key: DisplayKey) {
        var all = configs
        all[key.storageKey] = config
        configs = all
    }

    // MARK: App-wide

    /// Brightness keys control the display under the mouse.
    var brightnessKeys: Bool {
        get { defaults.object(forKey: Key.brightnessKeys) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Key.brightnessKeys) }
    }

    /// Keep the MacBook screen off while another display is connected.
    var builtInOff: Bool {
        get { defaults.bool(forKey: Key.builtInOff) }
        set { defaults.set(newValue, forKey: Key.builtInOff) }
    }

    /// The MacBook screen's display ID, remembered so it can be turned back on
    /// while it's switched off (it's not listed then).
    var builtInID: CGDirectDisplayID? {
        get { (defaults.object(forKey: Key.builtInID) as? NSNumber)?.uint32Value }
        set { defaults.set(newValue.map { NSNumber(value: $0) }, forKey: Key.builtInID) }
    }

    var firstRunDone: Bool {
        get { defaults.bool(forKey: Key.firstRunDone) }
        set { defaults.set(newValue, forKey: Key.firstRunDone) }
    }

    // MARK: Migration from the single-display build

    /// Settings from the earlier LG-only build (bundle `com.supremedisplay.app`),
    /// turned into a config for the display it was tuned for. Returns nil once
    /// migrated, or when there's nothing to migrate.
    func legacyConfig(currentMode: ModeInfo?) -> DisplayConfig? {
        guard !defaults.bool(forKey: Key.migrated) else { return nil }
        defaults.set(true, forKey: Key.migrated)
        guard let old = UserDefaults(suiteName: legacySuite),
              let preset = old.string(forKey: "picturePreset") else { return nil }
        var config = DisplayConfig()
        config.lock = old.object(forKey: "lockEnabled") as? Bool ?? true
        // The old build kept 2048×864 HiDPI at 100 Hz, or 75 Hz for "HDR, full colour".
        if let currentMode {
            config.mode = ModeTarget(currentMode)
        }
        if preset == "hdrFullColour" { config.mode?.refreshRate = 75 }
        config.hdr = preset != "sharp"
        config.brightness = old.object(forKey: "softwareBrightness") as? Double ?? 1
        return config
    }
}

/// Writes to stderr and, for the app, to ~/Library/Logs/SupremeDisplay.log
/// (kept under 1 MB; the previous log is kept as SupremeDisplay.old.log).
enum Log {
    /// Off for command-line runs, so `status` and friends don't fill the app's log.
    nonisolated(unsafe) static var toFile = false
    private static let lock = NSLock()
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/SupremeDisplay.log")

    static func info(_ message: String) {
        let line = "[\(stamp.string(from: Date()))] \(message)\n"
        FileHandle.standardError.write(Data(line.utf8))
        guard toFile else { return }
        lock.lock()
        defer { lock.unlock() }
        let fm = FileManager.default
        if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 1_000_000 {
            let old = url.deletingLastPathComponent().appendingPathComponent("SupremeDisplay.old.log")
            try? fm.removeItem(at: old)
            try? fm.moveItem(at: url, to: old)
        }
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        guard let handle = try? FileHandle(forWritingTo: url) else { return }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: Data(line.utf8))
    }
}
