import AppKit
import CoreGraphics
import Observation

/// Watches every display, keeps each one as the user set it, and owns the
/// app-wide features (MacBook screen off, brightness keys, text rendering).
@MainActor
@Observable
final class DisplayManager {
    private(set) var displays: [DisplayState] = []
    /// The display shown in the panel.
    var selectedID: CGDirectDisplayID?

    /// The user wants the MacBook screen off while another display is connected.
    private(set) var builtInOff: Bool
    /// The MacBook screen is switched off right now (by SupremeDisplay).
    private(set) var builtInIsOff = false
    private(set) var brightnessKeys: Bool
    private(set) var fontSmoothingOff = FontSmoothing.isOff
    private(set) var launchAtLogin = LoginItem.isEnabled
    private(set) var lastAction: String?

    let booster = EDRBooster()
    let settings: Settings
    private var observers: [NSObjectProtocol] = []
    private var watchdog: Task<Void, Never>?
    private var pending: Task<Void, Never>?
    private var lastSyncSummary: String?

    init(settings: Settings = .shared) {
        self.settings = settings
        builtInOff = settings.builtInOff
        brightnessKeys = settings.brightnessKeys
    }

    var selected: DisplayState? {
        displays.first { $0.id == selectedID } ?? displays.first
    }

    var externals: [DisplayState] { displays.filter { !$0.isBuiltin } }
    var builtIn: DisplayState? { displays.first(where: \.isBuiltin) }

    /// The MacBook screen exists on this Mac (on, or switched off by us).
    var hasBuiltIn: Bool { builtIn != nil || builtInIsOff || settings.builtInID != nil }
    var canTurnOffBuiltIn: Bool { BuiltInScreen.isAvailable && !externals.isEmpty }

    // MARK: Lifecycle

    func start() {
        CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
            guard !flags.contains(.beginConfigurationFlag) else { return }
            NotificationCenter.default.post(name: .supremeDisplaysChanged, object: nil)
        }, nil)

        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        let sources: [(NotificationCenter, Notification.Name, String)] = [
            (center, .supremeDisplaysChanged, "displays changed"),
            (center, NSApplication.didChangeScreenParametersNotification, "screen parameters changed"),
            (workspace, NSWorkspace.didWakeNotification, "Mac woke"),
            (workspace, NSWorkspace.screensDidWakeNotification, "screens woke"),
            (workspace, NSWorkspace.sessionDidBecomeActiveNotification, "session active"),
        ]
        for (nc, name, reason) in sources {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.watchGammaClosely()
                    self?.schedule(reason)
                }
            })
        }
        sync("launch")

        // macOS resets gamma tables on its own (ColorSync reloads, HDR
        // switches); keep dimming and boosts from silently vanishing.
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                self?.displays.forEach { $0.maintain() }
            }
        }
    }

    /// Puts everything back to normal: gamma tables and the MacBook screen.
    func stop() {
        pending?.cancel()
        watchdog?.cancel()
        closeWatch?.cancel()
        booster.disableAll()
        displays.forEach { $0.forgetGamma() }
        SoftwareBrightness.restoreAll()
        if builtInIsOff {
            lastBuiltInAttempt = nil
            turnBuiltIn(on: true, reason: "quitting")
        }
    }

    func schedule(_ reason: String, after delay: Duration = .milliseconds(900)) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.sync(reason)
        }
    }

    /// Reads what's connected without changing anything (for the command line).
    func load() {
        let ids = Displays.online()
        displays = ids.map { DisplayState(id: $0, settings: settings, manager: self) }
        displays.forEach { $0.assess() }
        displays = displays.sorted { ($0.isBuiltin ? 1 : 0, $0.id) < ($1.isBuiltin ? 1 : 0, $1.id) }
        selectedID = externals.first?.id ?? displays.first?.id
        builtInIsOff = !ids.contains(where: Displays.isBuiltin) && !Lid.isClosed && settings.builtInID != nil
    }

    /// Matches `displays` to what's connected, then applies each display's settings.
    func sync(_ reason: String) {
        let ids = Displays.online()
        if let builtInID = ids.first(where: Displays.isBuiltin) { settings.builtInID = builtInID }
        let summary = ids.map { "\(Displays.name(of: $0)) (\($0))" }.joined(separator: ", ")
        if summary != lastSyncSummary {
            Log.info("\(reason): displays now \(summary.isEmpty ? "none" : summary)\(Lid.isClosed ? ", lid closed" : "")")
            lastSyncSummary = summary
        }

        var next: [DisplayState] = []
        for id in ids {
            let key = Displays.key(of: id)
            next.append(displays.first { $0.id == id && $0.key == key } ?? DisplayState(id: id, settings: settings, manager: self))
        }
        for gone in displays where !next.contains(where: { $0 === gone }) {
            booster.disable(on: gone.id)
        }
        // External displays first (they're why this app exists), then by ID.
        displays = next.sorted { ($0.isBuiltin ? 1 : 0, $0.id) < ($1.isBuiltin ? 1 : 0, $1.id) }
        if selectedID.map({ id in !displays.contains { $0.id == id } }) ?? true {
            selectedID = externals.first?.id ?? displays.first?.id
        }
        displays.forEach { $0.enforce(reason) }
        updateBuiltIn(reason)
        watchGammaClosely()
    }

    /// macOS resets gamma tables a moment after a display change. Check often
    /// for a few seconds so dimming doesn't flash back to full brightness.
    private var closeWatch: Task<Void, Never>?
    private func watchGammaClosely() {
        closeWatch?.cancel()
        closeWatch = Task { [weak self] in
            for _ in 0..<30 {
                try? await Task.sleep(for: .milliseconds(100))
                guard !Task.isCancelled else { return }
                self?.displays.forEach { $0.maintain() }
            }
        }
    }

    // MARK: MacBook screen

    func setBuiltInOff(_ off: Bool) {
        builtInOff = off
        settings.builtInOff = off
        lastBuiltInAttempt = nil
        Log.info("MacBook screen setting: \(off ? "turn off" : "keep on")\(Lid.isClosed ? " (lid closed, nothing to do yet)" : "")")
        updateBuiltIn(off ? "turned off by you" : "turned on by you")
    }

    /// Decides from what's connected right now, so it also recovers after a
    /// crash or restart. Safety rules:
    /// - the MacBook screen is only ever off while another display is connected;
    /// - it comes back the moment the last other display goes away;
    /// - a closed lid is left alone (macOS already turns that screen off).
    private func updateBuiltIn(_ reason: String) {
        let online = Displays.online()
        let hasExternal = online.contains { !Displays.isBuiltin($0) }
        let listed = online.contains(where: Displays.isBuiltin)
        let lidClosed = Lid.isClosed
        // Known, lid open, but not listed: it's switched off.
        builtInIsOff = !listed && !lidClosed && settings.builtInID != nil
        if !hasExternal || !builtInOff {
            if builtInIsOff { turnBuiltIn(on: true, reason: hasExternal ? reason : "no other display connected") }
        } else if listed, let id = online.first(where: Displays.isBuiltin) {
            turnBuiltIn(on: false, reason: reason, id: id)
        }
    }

    private var lastBuiltInAttempt: (on: Bool, at: Date)?

    private func turnBuiltIn(on: Bool, reason: String, id: CGDirectDisplayID? = nil) {
        guard let id = id ?? settings.builtInID else { return }
        // Don't hammer the call if macOS refuses it.
        if let last = lastBuiltInAttempt, last.on == on, Date().timeIntervalSince(last.at) < 10 { return }
        lastBuiltInAttempt = (on, Date())
        let error = BuiltInScreen.set(on, id: id)
        if error == .success {
            builtInIsOff = !on
            note("MacBook screen \(on ? "on" : "off") (\(reason))")
        } else {
            note("Couldn't turn the MacBook screen \(on ? "on" : "off") (error \(error.rawValue))")
        }
        schedule("MacBook screen \(on ? "on" : "off")", after: .milliseconds(1200))
    }

    /// ⌃⌥⌘B: MacBook screen off ↔ on. Turning it off needs another display
    /// connected; turning it back on always works.
    func toggleBuiltIn() {
        if builtInIsOff || !canTurnOffBuiltIn || Lid.isClosed {
            bringBackBuiltIn()
        } else {
            Log.info("shortcut: turn off MacBook screen")
            setBuiltInOff(true)
        }
    }

    /// Turns the MacBook screen back on right away.
    func bringBackBuiltIn() {
        builtInOff = false
        settings.builtInOff = false
        lastBuiltInAttempt = nil
        updateBuiltIn("shortcut")  // turns it on only if it's actually off
    }

    // MARK: Brightness keys and shortcuts

    /// macOS lets SupremeDisplay read the brightness keys (Accessibility).
    private(set) var keysAllowed = BrightnessKeys.isTrusted

    func setBrightnessKeys(_ on: Bool) {
        brightnessKeys = on
        settings.brightnessKeys = on
        Log.info("brightness keys \(on ? "on" : "off")")
        if on, !BrightnessKeys.isTrusted { BrightnessKeys.askForPermission() }
        onKeysChanged?()
    }

    /// Lets the app delegate start or stop the key listener.
    var onKeysChanged: (() -> Void)?

    func updateKeysAllowed() { keysAllowed = BrightnessKeys.isTrusted }

    /// A brightness key. Over an external display SupremeDisplay handles it;
    /// over the MacBook screen macOS does (its own backlight and overlay).
    func handleBrightnessKey(up: Bool, isDown: Bool) -> Bool {
        guard brightnessKeys, let display = displayUnderMouse(), !display.isBuiltin else { return false }
        if isDown { change(display, up: up) }
        return true
    }

    /// The ⌃⌥⌘↑/↓ shortcuts: work on every display, including the MacBook screen.
    func shortcut(_ action: HotKeys.Action) {
        switch action {
        case .brightnessUp, .brightnessDown:
            if let display = displayUnderMouse() { change(display, up: action == .brightnessUp, source: "shortcut") }
        case .toggleBuiltIn:
            toggleBuiltIn()
        }
    }

    private func change(_ display: DisplayState, up: Bool, source: String = "key") {
        let level = display.step(up: up)
        Log.info("\(display.name): brightness \(up ? "up" : "down") (\(source)) → \(Int((level * 100).rounded()))%")
        BrightnessHUD.shared.show(name: display.name, level: level, maxLevel: display.maxLevel, on: display.id)
    }

    /// The display a brightness key or shortcut should change: the one under the mouse.
    func displayUnderMouse() -> DisplayState? {
        guard let id = Displays.underMouse() else { return selected }
        return displays.first { $0.id == id }
    }

    /// Re-applies one display's gamma after another restored all tables
    /// (macOS can only restore every display at once).
    func restoreGamma(except: DisplayState) {
        SoftwareBrightness.restoreAll()
        displays.filter { $0 !== except }.forEach { $0.reapplyGamma() }
    }

    // MARK: Other settings

    func setFontSmoothingOff(_ off: Bool) {
        FontSmoothing.setOff(off)
        fontSmoothingOff = FontSmoothing.isOff
        Log.info("crisp text \(fontSmoothingOff ? "on" : "off")")
    }

    func setLaunchAtLogin(_ on: Bool) {
        LoginItem.set(on)
        launchAtLogin = LoginItem.isEnabled
    }

    func refreshAll() {
        displays.forEach { $0.refresh() }
        updateKeysAllowed()
        fontSmoothingOff = FontSmoothing.isOff
        launchAtLogin = LoginItem.isEnabled
    }

    private func note(_ message: String) {
        lastAction = message
        Log.info(message)
    }
}

extension Notification.Name {
    static let supremeDisplaysChanged = Notification.Name("SupremeDisplay.displaysChanged")
}
