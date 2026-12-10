import AppKit
import CoreGraphics
import Observation

/// One connected display: live state, its saved config, and the logic that
/// keeps it looking the way the user chose.
@MainActor
@Observable
final class DisplayState: Identifiable {
    enum Status: Equatable {
        case free
        case locked
        case applying
        case unavailable(String)
        case failed(String)

        var label: String {
            switch self {
            case .free: "Not locked"
            case .locked: "Locked"
            case .applying: "Applying…"
            case let .unavailable(why), let .failed(why): why
            }
        }
    }

    /// How brightness reaches this display.
    enum Control: Equatable {
        case probing
        /// The MacBook panel's own backlight.
        case native
        /// The monitor's own settings over DDC/CI.
        case ddc
        /// Gamma table only (monitor doesn't answer DDC, e.g. behind some hubs).
        case software

        var label: String {
            switch self {
            case .probing: "Checking…"
            case .native: "Built-in backlight"
            case .ddc: "Monitor hardware (DDC)"
            case .software: "Software dimming"
            }
        }
    }

    struct DDCValues: Equatable {
        var contrast: Double?
        var volume: Double?
        var muted: Bool?
        var input: UInt16?
        var brightnessMax: UInt16 = 100
    }

    let id: CGDirectDisplayID
    let key: DisplayKey
    let isBuiltin: Bool

    private(set) var name: String
    private(set) var modes: [ModeInfo] = []
    private(set) var current: ModeInfo?
    private(set) var hdrSupported = false
    private(set) var hdrEnabled = false
    /// Highest brightness level available now: above 1 only with HDR/XDR headroom.
    private(set) var maxLevel = 1.0
    private(set) var control: Control = .probing
    private(set) var ddcValues = DDCValues()
    private(set) var config: DisplayConfig
    private(set) var status: Status = .free
    private(set) var lastAction: String?
    /// The hardware brightness read from the panel or monitor (0...1).
    private(set) var hardwareLevel: Double?

    private let settings: Settings
    private weak var manager: DisplayManager?
    private var ddc: DDCChannel?
    private var ddcWanted: [VCP: UInt16] = [:]
    private var ddcWriting = false
    private var gammaGain: Double?
    private var recentChanges: [Date] = []
    private var pending: Task<Void, Never>?

    /// At most this many automatic changes per minute, so a display that keeps
    /// rejecting a mode can't cause a flicker loop.
    private static let changeBudget = 4

    init(id: CGDirectDisplayID, settings: Settings, manager: DisplayManager?) {
        self.id = id
        key = Displays.key(of: id)
        isBuiltin = Displays.isBuiltin(id)
        name = Displays.name(of: id)
        self.settings = settings
        self.manager = manager
        let saved = settings.config(for: key)
        config = saved ?? DisplayConfig()
        refresh()
        if saved == nil, !isBuiltin, let legacy = settings.legacyConfig(currentMode: current) {
            config = legacy
            save()
            note("Imported settings from the previous SupremeDisplay")
        }
    }

    // MARK: Derived

    /// The brightness level shown and applied (0...maxLevel).
    var level: Double {
        let saved = min(config.brightness, maxLevel)
        if saved <= 1, control == .native || control == .ddc, let hardwareLevel { return hardwareLevel }
        return saved
    }

    var canBoost: Bool { maxLevel > 1.01 }
    var currentTarget: ModeTarget? { current.map(ModeTarget.init) }
    var sizes: [ModeInfo] { ModeMatcher.sizes(in: modes) }
    /// macOS's "Default for display" size.
    var defaultSize: ModeInfo? { modes.first { $0.isDefault && $0.isUsable } }
    func isDefault(_ size: ModeInfo) -> Bool { defaultSize.map { ModeTarget($0).sameSize(as: size) } ?? false }
    var isAtDefaultSize: Bool { current.map(isDefault) ?? false }
    var refreshRates: [Double] { currentTarget.map { ModeMatcher.refreshRates(for: $0, in: modes) } ?? [] }

    /// True when this size is the sharpest way to show it (rendered at 2× and scaled down).
    func isSharp(_ mode: ModeInfo) -> Bool { mode.isHiDPI }

    // MARK: Reading

    func refresh() {
        name = Displays.name(of: id)
        current = Displays.current(of: id)
        modes = Displays.modes(of: id)
        hdrSupported = HDR.isSupported(id)
        hdrEnabled = hdrSupported && HDR.isEnabled(id)
        maxLevel = SoftwareBrightness.maximum(for: id)
        if control == .native { hardwareLevel = NativeBrightness.get(id) }
    }

    /// Works out how brightness reaches the display. DDC is probed once, off
    /// the main thread. `apply: false` only reads (command line, snapshots).
    func probeControls(apply: Bool = true) {
        guard control == .probing else { return }
        if isBuiltin {
            control = NativeBrightness.isAvailable(id) ? .native : .software
            hardwareLevel = control == .native ? NativeBrightness.get(id) : nil
            Log.info("\(name): brightness via \(control.label)")
            if apply { applyBrightness() }
            return
        }
        let key = key
        Task { [weak self] in
            let channel = DDCChannel.forDisplay(key)
            guard let channel, let brightness = await channel.read(.brightness) else {
                self?.control = .software
                if apply { self?.applyBrightness() }
                Log.info("\(key): no DDC reply, using software dimming")
                return
            }
            var values = DDCValues()
            values.brightnessMax = max(brightness.maximum, 1)
            func fraction(_ v: (current: UInt16, maximum: UInt16)?) -> Double? {
                v.map { Double($0.current) / Double(max($0.maximum, 1)) }
            }
            values.contrast = fraction(await channel.read(.contrast))
            values.volume = fraction(await channel.read(.volume))
            values.muted = await channel.read(.mute).map { $0.current == 1 }
            values.input = await channel.read(.inputSource)?.current
            guard let self else { return }
            ddc = channel
            ddcValues = values
            hardwareLevel = Double(brightness.current) / Double(values.brightnessMax)
            control = .ddc
            if apply { applyBrightness() }
            Log.info("\(key): DDC answered, hardware controls on")
        }
    }

    // MARK: Keeping it locked

    /// Reads the display's state and, if locked, corrects it.
    func enforce(_ reason: String, force: Bool = false) {
        refresh()
        probeControls()
        applyBrightness()
        guard config.lock else {
            if oneShot == nil { status = .free }  // a one-off change finishes on its own
            return
        }
        applyTargets(reason, force: force)
    }

    /// Works out the status without changing anything (command line, snapshots).
    func assess() {
        guard config.lock else {
            status = .free
            return
        }
        if hdrSupported, let want = config.hdr, want != hdrEnabled {
            status = .unavailable("HDR differs")
        } else if let target = config.mode, let current, !ModeMatcher.satisfies(current, target: target, in: modes) {
            status = .unavailable("Size differs")
        } else {
            status = .locked
        }
    }

    /// Applies the saved mode and HDR state (what the lock keeps).
    private func applyTargets(_ reason: String, force: Bool) {
        apply(mode: config.mode, hdr: config.hdr, reason: reason, force: force)
    }

    /// A change the user asked for while not locked, still being worked
    /// through (HDR first, then the mode after the display settles).
    private var oneShot: (mode: ModeTarget?, hdr: Bool?)?

    /// Starts a change the user asked for. Locked: the lock's targets (already
    /// updated by the caller). Not locked: exactly what was asked, nothing else.
    private func run(mode: ModeTarget?, hdr: Bool?, reason: String) {
        recentChanges.removeAll()
        if config.lock {
            oneShot = nil
            applyTargets(reason, force: true)
        } else {
            oneShot = (mode, hdr)
            apply(mode: mode, hdr: hdr, reason: reason, force: true)
        }
    }

    /// HDR goes first because it changes which colour formats each mode can use.
    private func apply(mode target: ModeTarget?, hdr: Bool?, reason: String, force: Bool) {
        if hdrSupported, let want = hdr, hdrEnabled != want {
            guard takeBudget(force: force) else { return }
            let ok = HDR.set(want, on: id)
            note("\(reason): HDR \(want ? "on" : "off")\(ok ? "" : " (failed)")")
            status = .applying
            schedule("check after HDR change", after: .milliseconds(1500))
            return
        }
        guard let target else { return settle() }
        if let current, ModeMatcher.satisfies(current, target: target, in: modes) { return settle() }
        guard let best = ModeMatcher.best(for: target, in: modes) else {
            oneShot = nil
            status = .unavailable("\(target.summary) not offered")
            note("\(reason): \(target.summary) is not offered by macOS")
            return
        }
        guard takeBudget(force: force) else { return }
        let error = Displays.apply(modeIndex: best.ioModeID, to: id)
        note("\(reason): set \(best.summary)\(error == .success ? "" : " failed (\(error.rawValue))")")
        if error == .success {
            status = .applying
            schedule("check after mode change", after: .milliseconds(1500))
        } else {
            oneShot = nil
            status = .failed("Mode change failed (\(error.rawValue))")
        }
    }

    /// Everything asked for is on screen.
    private func settle() {
        oneShot = nil
        status = config.lock ? .locked : .free
    }

    func schedule(_ reason: String, after delay: Duration = .milliseconds(900)) {
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            if config.lock {
                enforce(reason)
            } else if let shot = oneShot {
                refresh()
                apply(mode: shot.mode, hdr: shot.hdr, reason: reason, force: false)
            } else {
                refresh()
                status = .free
            }
        }
    }

    private func takeBudget(force: Bool) -> Bool {
        let now = Date()
        recentChanges.removeAll { now.timeIntervalSince($0) > 60 }
        if !force && recentChanges.count >= Self.changeBudget {
            oneShot = nil
            status = .failed("macOS keeps changing it back; paused for a minute")
            note("paused: the display rejected the change \(Self.changeBudget) times in a minute")
            // Try again once the oldest change leaves the one-minute window.
            let wait = 61 - now.timeIntervalSince(recentChanges.min() ?? now)
            schedule("pause over", after: .seconds(max(wait, 1)))
            return false
        }
        recentChanges.append(now)
        return true
    }

    // MARK: User actions

    func select(_ target: ModeTarget) {
        config.mode = target
        save()
        run(mode: target, hdr: nil, reason: "picked \(target.summary)")
    }

    func selectSize(_ size: ModeInfo) {
        // Keep the current refresh rate when the new size offers it, otherwise the fastest.
        var target = ModeMatcher.fastest(size, in: modes)
        if let rate = current?.refreshRate.rounded(), ModeMatcher.refreshRates(for: target, in: modes).contains(rate) {
            target.refreshRate = rate
        }
        select(target)
    }

    func selectRefresh(_ rate: Double) {
        guard var target = currentTarget ?? config.mode else { return }
        target.refreshRate = rate
        select(target)
    }

    func setHDR(_ on: Bool) {
        guard hdrSupported else { return }
        config.hdr = on
        save()
        run(mode: nil, hdr: on, reason: "HDR switched \(on ? "on" : "off")")
    }

    func setLock(_ on: Bool) {
        config.lock = on
        if on {
            // Lock in exactly what's on screen now unless a target was already chosen.
            if config.mode == nil { config.mode = currentTarget }
            if hdrSupported, config.hdr == nil { config.hdr = hdrEnabled }
        }
        save()
        recentChanges.removeAll()
        oneShot = nil
        note(on ? "locked to \(config.mode?.summary ?? "current mode")\(config.hdr.map { $0 ? ", HDR on" : ", HDR off" } ?? "")" : "unlocked")
        enforce(on ? "locked" : "unlocked", force: true)
    }

    func reapply() {
        refresh()
        run(mode: config.mode, hdr: config.hdr, reason: "re-apply")
        applyBrightness(forceGamma: true)
    }

    // MARK: Brightness

    func setLevel(_ value: Double) {
        let clamped = min(max(value, 0), maxLevel)
        config.brightness = clamped
        save()
        applyBrightness(writeHardware: true)
    }

    /// One brightness-key step. Returns the new level.
    @discardableResult
    func step(up: Bool) -> Double {
        let next = BrightnessMath.stepped(level, up: up, maximum: maxLevel)
        setLevel(next)
        return next
    }

    /// Pushes the level to the hardware (when asked) and the gamma table.
    func applyBrightness(writeHardware: Bool = false, forceGamma: Bool = false) {
        guard control != .probing else { return }
        let target = min(config.brightness, maxLevel)
        let hasHardware = control == .native || control == .ddc
        let (hardware, gain) = BrightnessMath.split(target, hasHardware: hasHardware)
        // Hardware is only written when the user changes brightness, or to
        // hold it at 100 % under a boost. Otherwise the panel's own level
        // (changed with its keys or menu) is respected.
        let needsFull = target > 1 && (hardwareLevel ?? 0) < 0.999
        if hasHardware, writeHardware || needsFull {
            switch control {
            case .native: NativeBrightness.set(hardware, on: id)
            case .ddc: ddcWrite(.brightness, UInt16((hardware * Double(ddcValues.brightnessMax)).rounded()))
            default: break
            }
            hardwareLevel = hardware
        }
        applyGain(gain, force: forceGamma)
    }

    /// Keeps the gamma table right; macOS resets it on wake, HDR changes and ColorSync reloads.
    func maintain() {
        if control == .native, config.brightness <= 1 { hardwareLevel = NativeBrightness.get(id) }
        let newMax = SoftwareBrightness.maximum(for: id)
        if abs(newMax - maxLevel) > 0.01 {
            // Headroom came or went (HDR switched): a boost must follow it.
            Log.info("\(name): brightness headroom \(Int(maxLevel * 100))% → \(Int(newMax * 100))%")
            maxLevel = newMax
            applyBrightness()
            return
        }
        if let gammaGain, !SoftwareBrightness.isApplied(gammaGain, to: id) {
            Log.info("\(name): macOS reset the gamma table, re-applied \(Int(gammaGain * 100))%")
            SoftwareBrightness.apply(gammaGain, to: id)
        }
    }

    private func applyGain(_ gain: Double, force: Bool) {
        let booster = manager?.booster
        if abs(gain - 1) > 0.005 {
            if force || gammaGain != gain || !SoftwareBrightness.isApplied(gain, to: id) {
                SoftwareBrightness.apply(gain, to: id)
            }
            gammaGain = gain
            if isBuiltin, gain > 1 { booster?.enable(on: id) } else { booster?.disable(on: id) }
        } else if gammaGain != nil {
            gammaGain = nil
            booster?.disable(on: id)
            manager?.restoreGamma(except: self)
        }
    }

    /// Re-applies this display's gamma after another display restored all tables.
    func reapplyGamma() {
        if let gammaGain { SoftwareBrightness.apply(gammaGain, to: id) }
    }

    /// Puts the gamma table back to normal (on quit).
    func forgetGamma() { gammaGain = nil }

    // MARK: DDC

    func setContrast(_ value: Double) {
        ddcValues.contrast = value
        ddcWrite(.contrast, UInt16((value * 100).rounded()))
    }

    func setVolume(_ value: Double) {
        ddcValues.volume = value
        ddcWrite(.volume, UInt16((value * 100).rounded()))
    }

    func setMuted(_ muted: Bool) {
        ddcValues.muted = muted
        ddcWrite(.mute, muted ? 1 : 2)
    }

    func setInput(_ input: InputSource) {
        ddcValues.input = input.rawValue
        ddcWrite(.inputSource, input.rawValue)
        note("Switched input to \(input.title)")
    }

    /// Coalesces writes: a dragged slider sends only the latest value per control.
    private func ddcWrite(_ code: VCP, _ value: UInt16) {
        guard let ddc else { return }
        ddcWanted[code] = value
        guard !ddcWriting else { return }
        ddcWriting = true
        Task { [weak self] in
            while let self, let (code, value) = self.ddcWanted.popFirst() {
                _ = await ddc.write(code, value)
            }
            self?.ddcWriting = false
        }
    }

    // MARK: Presets

    func savePreset(named name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        let preset = Preset(
            name: trimmed.isEmpty ? "Preset \(config.presets.count + 1)" : trimmed,
            mode: currentTarget,
            hdr: hdrSupported ? hdrEnabled : nil,
            brightness: level
        )
        config.presets.append(preset)
        save()
        note("Saved preset “\(preset.name)”")
    }

    func applyPreset(_ preset: Preset) {
        if let mode = preset.mode { config.mode = mode }
        if let hdr = preset.hdr, hdrSupported { config.hdr = hdr }
        save()
        if let brightness = preset.brightness { setLevel(brightness) }
        run(mode: preset.mode, hdr: preset.hdr, reason: "preset “\(preset.name)”")
    }

    func deletePreset(_ preset: Preset) {
        config.presets.removeAll { $0.id == preset.id }
        save()
        note("Deleted preset “\(preset.name)”")
    }

    /// True when the display currently looks like this preset.
    func matches(_ preset: Preset) -> Bool {
        if let mode = preset.mode, let current, !ModeMatcher.satisfies(current, target: mode, in: modes) { return false }
        if let hdr = preset.hdr, hdrSupported, hdr != hdrEnabled { return false }
        if let brightness = preset.brightness, abs(brightness - level) > 0.02 { return false }
        return true
    }

    // MARK: Helpers

    private func save() { settings.setConfig(config, for: key) }

    private func note(_ message: String) {
        lastAction = message
        Log.info("\(name): \(message)")
    }
}
