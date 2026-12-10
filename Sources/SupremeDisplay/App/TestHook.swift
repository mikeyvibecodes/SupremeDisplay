import AppKit

/// Lets scripts drive the running app's real actions for end-to-end tests.
/// Off unless `defaults write com.mikeyvibecodes.supremedisplay testCommands -bool true`.
///
/// Send: a distributed notification named `com.mikeyvibecodes.supremedisplay.test`
/// whose object is a command, e.g. `level 0.7`. Results go to the log.
@MainActor
enum TestHook {
    static let name = Notification.Name("com.mikeyvibecodes.supremedisplay.test")
    nonisolated(unsafe) private static var observer: NSObjectProtocol?

    static func install(manager: DisplayManager) {
        guard UserDefaults.standard.bool(forKey: "testCommands") else { return }
        Log.info("test commands on")
        observer = DistributedNotificationCenter.default().addObserver(forName: name, object: nil, queue: .main) { note in
            guard let command = note.object as? String else { return }
            MainActor.assumeIsolated { run(command, manager) }
        }
    }

    static func run(_ command: String, _ manager: DisplayManager) {
        var words = command.split(separator: " ").map(String.init)
        // Optional trailing "@<displayID>" picks the display; default: the panel's display.
        var display = manager.selected
        if let last = words.last, last.hasPrefix("@"), let id = UInt32(last.dropFirst()) {
            display = manager.displays.first { $0.id == id }
            words.removeLast()
        }
        Log.info("test> \(command)")
        guard let verb = words.first else { return }
        let arg = words.dropFirst().first ?? ""
        let on = arg == "on"
        let number = Double(arg)

        switch verb {
        case "dump":
            dump(manager)
            return
        case "macbook": manager.setBuiltInOff(!on)
        case "bringback": manager.shortcut(.bringBackBuiltIn)
        case "shortcut": manager.shortcut(arg == "up" ? .brightnessUp : .brightnessDown)
        case "key":
            // A brightness key press + release, as the event tap delivers it.
            let swallowed = manager.handleBrightnessKey(up: arg == "up", isDown: true)
            _ = manager.handleBrightnessKey(up: arg == "up", isDown: false)
            Log.info("test: key \(swallowed ? "handled by SupremeDisplay" : "passed to macOS")")
        case "keys": manager.setBrightnessKeys(on)
        case "crisp": manager.setFontSmoothingOff(on)
        case "select":
            if let id = UInt32(arg) { manager.selectedID = id }
        default:
            guard let d = display else {
                Log.info("test: no display")
                return
            }
            switch verb {
            case "size":
                guard let target = CLI.parseMode(arg, hiDPI: !words.contains("standard")),
                      let size = d.sizes.first(where: { target.sameSize(as: $0) && $0.isHiDPI == target.hiDPI })
                else {
                    Log.info("test: size \(arg) not in list")
                    return
                }
                d.selectSize(size)
            case "refresh": if let number { d.selectRefresh(number) }
            case "hdr": d.setHDR(on)
            case "lock": d.setLock(on)
            case "level": if let number { d.setLevel(number) }
            case "step": d.step(up: arg == "up")
            case "reapply": d.reapply()
            case "contrast": if let number { d.setContrast(number) }
            case "volume": if let number { d.setVolume(number) }
            case "mute": d.setMuted(on)
            case "preset":
                let name = words.dropFirst(2).joined(separator: " ")
                switch arg {
                case "save": d.savePreset(named: name)
                case "apply", "delete":
                    guard let p = d.config.presets.first(where: { $0.name == name }) else {
                        Log.info("test: no preset named \(name)")
                        return
                    }
                    arg == "apply" ? d.applyPreset(p) : d.deletePreset(p)
                default: break
                }
            default:
                Log.info("test: unknown command")
                return
            }
        }
    }

    static func dump(_ manager: DisplayManager) {
        for d in manager.displays {
            let presets = d.config.presets.map { p in "\(p.name)\(d.matches(p) ? "*" : "")" }.joined(separator: ",")
            let line = [
                "\(d.name) (\(d.id))",
                d.current?.summary ?? "?",
                "HDR \(d.hdrSupported ? (d.hdrEnabled ? "on" : "off") : "n/a")",
                "level \(Int((d.level * 100).rounded()))%/\(Int(d.maxLevel * 100))% via \(d.control.label)",
                "gamma peak \(Int((SoftwareBrightness.peak(of: d.id) * 100).rounded()))%",
                "status \(d.status.label)",
                "lock \(d.config.lock ? (d.config.mode?.summary ?? "on") : "off")",
                "presets [\(presets)]",
            ].joined(separator: " | ")
            Log.info("dump: \(line)")
        }
        Log.info("dump: macbook want-off=\(manager.builtInOff) is-off=\(manager.builtInIsOff) canTurnOff=\(manager.canTurnOffBuiltIn) lidClosed=\(Lid.isClosed) | keys=\(manager.brightnessKeys) allowed=\(manager.keysAllowed) | crisp=\(manager.fontSmoothingOff) | boosting=\(manager.booster.activeCount)")
    }
}
