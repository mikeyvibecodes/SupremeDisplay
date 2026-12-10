import AppKit
import CoreGraphics
import Observation

/// Owns the LG: keeps its mode and HDR state locked to the chosen preset,
/// and exposes live state to the menu bar panel.
@MainActor
@Observable
final class DisplayController {
    enum Status: Equatable {
        case disconnected
        case locked
        case applying
        case paused
        case unavailable(String)
        case failed(String)

        var label: String {
            switch self {
            case .disconnected: "LG not connected"
            case .locked: "Locked"
            case .applying: "Applying…"
            case .paused: "Lock paused"
            case let .unavailable(why): why
            case let .failed(why): why
            }
        }
    }

    enum Hardware: Equatable {
        case probing
        /// DDC reached the monitor.
        case ddc(brightness: Double, contrast: Double?, volume: Double?, muted: Bool?)
        /// DDC blocked (hub/converter, or DDC/CI off in the LG menu): software dimming.
        case softwareOnly
    }

    // Live state
    private(set) var displayID: CGDirectDisplayID?
    private(set) var current: ModeInfo?
    private(set) var modes: [ModeInfo] = []
    private(set) var hdrSupported = false
    private(set) var hdrEnabled = false
    private(set) var link: LinkInfo.Link?
    private(set) var status: Status = .disconnected
    private(set) var hardware: Hardware = .probing
    private(set) var builtInSummary: String?
    private(set) var lastAction: String?

    // Settings mirrors (observable)
    private(set) var preset: PicturePreset
    private(set) var lockEnabled: Bool
    private(set) var softwareBrightness: Double
    /// Highest software brightness available now: >1 only with HDR on.
    private(set) var maxBrightness: Double = 1
    private(set) var fontSmoothingOff = FontSmoothing.isOff
    private(set) var launchAtLogin = LoginItem.isEnabled

    private let settings = Settings.shared
    private var ddc: DDCChannel?
    private var ddcProbedFor: CGDirectDisplayID?
    private var pending: Task<Void, Never>?
    private var recentChanges: [Date] = []
    private var gammaActive = false
    private var observers: [NSObjectProtocol] = []
    private var watchdog: Task<Void, Never>?

    /// At most this many automatic changes per minute, so a display that keeps
    /// rejecting a mode can't cause a flicker loop.
    private static let changeBudget = 4

    init() {
        preset = settings.preset
        lockEnabled = settings.lockEnabled
        softwareBrightness = settings.softwareBrightness
    }

    var target: ModeTarget { preset.mode }

    // MARK: - Lifecycle

    func start() {
        CGDisplayRegisterReconfigurationCallback({ _, flags, _ in
            guard !flags.contains(.beginConfigurationFlag) else { return }
            NotificationCenter.default.post(name: .supremeDisplaysChanged, object: nil)
        }, nil)

        let center = NotificationCenter.default
        let workspace = NSWorkspace.shared.notificationCenter
        let sources: [(NotificationCenter, Notification.Name, String)] = [
            (center, .supremeDisplaysChanged, "display reconfigured"),
            (center, NSApplication.didChangeScreenParametersNotification, "screen parameters changed"),
            (workspace, NSWorkspace.didWakeNotification, "Mac woke"),
            (workspace, NSWorkspace.screensDidWakeNotification, "screens woke"),
            (workspace, NSWorkspace.sessionDidBecomeActiveNotification, "session active"),
        ]
        for (nc, name, reason) in sources {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.schedule(reason) }
            })
        }
        enforce("launch")

        // macOS resets gamma tables on its own (ColorSync reloads, HDR
        // switches); keep a brightness boost or dim from silently vanishing.
        watchdog = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                self?.applySoftwareBrightness()
            }
        }
    }

    func stop() {
        pending?.cancel()
        watchdog?.cancel()
        if gammaActive { SoftwareBrightness.restore() }
    }

    func schedule(_ reason: String, after delay: Duration = .milliseconds(900)) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.enforce(reason)
        }
    }

    // MARK: - User actions

    func setPreset(_ preset: PicturePreset) {
        guard preset != self.preset else { return }
        self.preset = preset
        settings.preset = preset
        recentChanges.removeAll()
        enforce("preset → \(preset.title)", force: true)
    }

    func setLock(_ on: Bool) {
        lockEnabled = on
        settings.lockEnabled = on
        recentChanges.removeAll()
        enforce(on ? "lock enabled" : "lock paused", force: on)
    }

    func reapply() {
        recentChanges.removeAll()
        enforce("manual re-apply", force: true)
    }

    func setFontSmoothingOff(_ off: Bool) {
        FontSmoothing.setOff(off)
        fontSmoothingOff = FontSmoothing.isOff
    }

    func setLaunchAtLogin(_ on: Bool) {
        LoginItem.set(on)
        launchAtLogin = LoginItem.isEnabled
    }

    func setSoftwareBrightness(_ value: Double) {
        softwareBrightness = value
        settings.softwareBrightness = value
        applySoftwareBrightness()
    }

    func setDDC(_ code: VCP, _ value: Double) {
        guard let ddc, case let .ddc(b, c, v, m) = hardware else { return }
        switch code {
        case .brightness: hardware = .ddc(brightness: value, contrast: c, volume: v, muted: m)
        case .contrast: hardware = .ddc(brightness: b, contrast: value, volume: v, muted: m)
        case .volume: hardware = .ddc(brightness: b, contrast: c, volume: value, muted: m)
        case .mute: hardware = .ddc(brightness: b, contrast: c, volume: v, muted: value > 0)
        }
        let raw: UInt16 = code == .mute ? (value > 0 ? 1 : 2) : UInt16((value * 100).rounded())
        Task { _ = await ddc.write(code, raw) }
    }

    // MARK: - Enforcement

    /// Reads the LG's state and, if the lock is on, corrects it. HDR goes
    /// first because switching it changes which colour formats each mode can use.
    func enforce(_ reason: String, force: Bool = false) {
        refresh()
        guard let id = displayID else {
            status = .disconnected
            return
        }
        probeHardwareIfNeeded(id)
        applySoftwareBrightness()

        guard lockEnabled else {
            status = .paused
            return
        }

        if hdrSupported, hdrEnabled != preset.hdr {
            guard takeBudget(force: force) else { return }
            let ok = HDR.set(preset.hdr, on: id)
            note("\(reason): HDR \(preset.hdr ? "on" : "off")\(ok ? "" : " (failed)")")
            status = .applying
            schedule("verify after HDR change", after: .milliseconds(1500))
            return
        }

        if let current, ModeMatcher.satisfies(current, target: target, in: modes) {
            status = .locked
            return
        }
        guard let best = ModeMatcher.best(for: target, in: modes) else {
            status = .unavailable("\(target.summary) not offered")
            note("\(reason): \(target.summary) not offered by macOS")
            return
        }
        guard takeBudget(force: force) else { return }
        let error = Displays.apply(modeIndex: best.ioModeID, to: id)
        note("\(reason): set \(best.summary) (\(best.backingLabel))\(error == .success ? "" : " failed: \(error.rawValue)")")
        status = error == .success ? .applying : .failed("Mode change failed (\(error.rawValue))")
        schedule("verify after mode change", after: .milliseconds(1500))
    }

    /// Works out the lock status without changing anything.
    func assess() {
        refresh()
        guard displayID != nil else {
            status = .disconnected
            return
        }
        guard lockEnabled else {
            status = .paused
            return
        }
        if hdrSupported, hdrEnabled != preset.hdr {
            status = .unavailable("Needs apply: HDR is \(hdrEnabled ? "on" : "off")")
        } else if let current, ModeMatcher.satisfies(current, target: target, in: modes) {
            status = .locked
        } else {
            status = .unavailable("Needs apply: mode differs")
        }
    }

    func refresh() {
        let id = Displays.find(LGProfile.key)
        if id != displayID {
            ddc = nil
            ddcProbedFor = nil
            hardware = .probing
            gammaActive = false
        }
        displayID = id
        builtInSummary = Displays.online()
            .first { CGDisplayIsBuiltin($0) != 0 }
            .flatMap(Displays.current(of:))?.summary
        guard let id else {
            current = nil
            modes = []
            link = nil
            maxBrightness = 1
            return
        }
        current = Displays.current(of: id)
        modes = Displays.modes(of: id)
        hdrSupported = HDR.isSupported(id)
        hdrEnabled = hdrSupported && HDR.isEnabled(id)
        maxBrightness = SoftwareBrightness.maximum(for: id)
        link = LinkInfo.external()
    }

    private func takeBudget(force: Bool) -> Bool {
        let now = Date()
        recentChanges.removeAll { now.timeIntervalSince($0) > 60 }
        if !force && recentChanges.count >= Self.changeBudget {
            status = .failed("macOS keeps reverting; lock backed off")
            return false
        }
        recentChanges.append(now)
        return true
    }

    private func note(_ message: String) {
        lastAction = message
        Log.info(message)
    }

    // MARK: - Brightness

    private func probeHardwareIfNeeded(_ id: CGDirectDisplayID) {
        guard ddcProbedFor != id else { return }
        ddcProbedFor = id
        hardware = .probing
        Task { [weak self] in
            let channel = DDCChannel.forDisplay(LGProfile.key)
            guard let channel, let brightness = await channel.read(.brightness) else {
                self?.hardware = .softwareOnly
                self?.applySoftwareBrightness()
                Log.info("DDC: no reply from the LG, using software dimming")
                return
            }
            let contrast = await channel.read(.contrast)
            let volume = await channel.read(.volume)
            let mute = await channel.read(.mute)
            func fraction(_ v: (current: UInt16, maximum: UInt16)?) -> Double? {
                v.map { Double($0.current) / Double(max($0.maximum, 1)) }
            }
            self?.ddc = channel
            self?.hardware = .ddc(
                brightness: Double(brightness.current) / Double(max(brightness.maximum, 1)),
                contrast: fraction(contrast), volume: fraction(volume), muted: mute.map { $0.current == 1 }
            )
            self?.applySoftwareBrightness()
            Log.info("DDC: LG answered, hardware controls enabled")
        }
    }

    /// The level actually shown: the saved level, limited to what the
    /// display can show now (100 % with HDR off).
    var effectiveBrightness: Double { min(softwareBrightness, maxBrightness) }

    /// Software brightness only runs when DDC is unavailable, never touches
    /// the gamma table at exactly 100 %, and only rewrites the table when it
    /// differs (so the watchdog never causes flicker).
    private func applySoftwareBrightness() {
        guard let id = displayID else { return }
        if hardware == .softwareOnly, displayID != nil {
            maxBrightness = SoftwareBrightness.maximum(for: id)
        }
        let level = effectiveBrightness
        let wanted = hardware == .softwareOnly && abs(level - 1) > 0.005
        if wanted {
            if !gammaActive || !SoftwareBrightness.isApplied(level, to: id) {
                SoftwareBrightness.apply(level, to: id)
            }
            gammaActive = true
        } else if gammaActive {
            SoftwareBrightness.restore()
            gammaActive = false
        }
    }
}

extension Notification.Name {
    static let supremeDisplaysChanged = Notification.Name("SupremeDisplay.displaysChanged")
}
