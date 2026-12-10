import AppKit
import CoreGraphics
import SwiftUI

/// `SupremeDisplay <command>` for scripting and diagnostics.
@MainActor
enum CLI {
    static let commands = ["list", "status", "modes", "set", "hdr", "ddc", "macbook", "snapshot", "login", "help"]

    static func handles(_ arg: String) -> Bool { commands.contains(arg) || arg == "--help" || arg == "-h" }

    static func run(_ args: [String]) -> Int32 {
        let manager = DisplayManager()
        manager.load()
        let rest = Array(args.dropFirst())

        switch args.first {
        case "list":
            for d in manager.displays {
                print("\(d.id)\t\(d.isBuiltin ? "built-in" : "external")\t\(d.name)\t\(d.key)\t\(d.current?.summary ?? "–")")
            }
            if manager.builtInIsOff { print("MacBook screen: off") }

        case "status":
            guard let d = pick(manager, rest) else { return notFound() }
            d.probeControls(apply: false)
            wait(seconds: d.isBuiltin ? 0 : 1.5) { d.control != .probing }
            printStatus(d)

        case "modes":
            guard let d = pick(manager, rest) else { return notFound() }
            for size in d.sizes {
                let rates = ModeMatcher.refreshRates(for: ModeTarget(size), in: d.modes).map { "\(Int($0))" }
                let mark = d.current.map { ModeTarget($0).sameSize(as: size) } == true ? "*" : " "
                print("\(mark) \(size.sizeLabel)\(size.isHiDPI ? " HiDPI" : "")  [\(size.backingLabel)]  \(rates.joined(separator: "/")) Hz\(d.isDefault(size) ? "  (default)" : "")")
            }

        case "set":
            // set 2048x864[@100] [standard] [display]
            guard let spec = rest.first, let target = parseMode(spec, hiDPI: !rest.contains("standard")) else {
                print("usage: set <width>x<height>[@hz] [standard] [display]")
                return 2
            }
            guard let d = pick(manager, Array(rest.dropFirst()).filter { $0 != "standard" }) else { return notFound() }
            var full = target
            if full.refreshRate == 0, let top = ModeMatcher.refreshRates(for: full, in: d.modes).first { full.refreshRate = top }
            guard let best = ModeMatcher.best(for: full, in: d.modes) else {
                print("\(full.summary) is not offered for \(d.name)")
                return 1
            }
            let error = Displays.apply(modeIndex: best.ioModeID, to: d.id)
            wait(seconds: 1.5) { false }
            d.refresh()
            print(error == .success ? "\(d.name): \(d.current?.summary ?? "?")" : "failed: \(error.rawValue)")
            return error == .success ? 0 : 1

        case "hdr":
            guard let d = pick(manager, rest.filter { $0 != "on" && $0 != "off" }) else { return notFound() }
            guard d.hdrSupported else {
                print("\(d.name) doesn't support HDR")
                return 1
            }
            if let arg = rest.first(where: { $0 == "on" || $0 == "off" }) {
                print(HDR.set(arg == "on", on: d.id) ? "HDR \(arg)" : "failed")
            } else {
                print("HDR is \(d.hdrEnabled ? "on" : "off")")
            }

        case "ddc":
            guard let d = pick(manager, rest), !d.isBuiltin else {
                print("pick an external display")
                return 1
            }
            let key = d.key
            let lines = blocking { () async -> [String] in
                guard let channel = DDCChannel.forDisplay(key) else { return ["no DDC channel found for \(key)"] }
                var out: [String] = []
                for code in VCP.allCases {
                    let value = await channel.read(code)
                    out.append(String(format: "VCP 0x%02X %@: %@", code.rawValue, "\(code)",
                                      value.map { "\($0.current)/\($0.maximum)" } ?? "no reply"))
                }
                return out
            }
            lines.forEach { print($0) }

        case "macbook":
            // macbook [on|off]: turn the built-in screen on/off for this session.
            guard let arg = rest.first, arg == "on" || arg == "off" else {
                print("MacBook screen: \(manager.builtIn != nil ? "on" : manager.builtInIsOff ? "off" : "not present (or lid closed)")")
                return 0
            }
            if arg == "off", manager.externals.isEmpty {
                print("refusing: no other display connected")
                return 1
            }
            guard let id = manager.builtIn?.id ?? manager.settings.builtInID else {
                print("no MacBook screen known")
                return 1
            }
            let error = BuiltInScreen.set(arg == "on", id: id)
            print(error == .success ? "MacBook screen \(arg)" : "failed: \(error.rawValue)")
            return error == .success ? 0 : 1

        case "login":
            if rest.first == "off" {
                LoginItem.set(false)
            } else {
                LoginItem.set(false)
                LoginItem.set(true)
            }
            print("open at login: \(LoginItem.isEnabled ? "on" : "off") (\(Bundle.main.bundlePath))")

        case "snapshot":
            // snapshot [path] [display]: renders the panel to a PNG (for checking the UI).
            let path = rest.first ?? "panel.png"
            if let d = pick(manager, Array(rest.dropFirst())) { manager.selectedID = d.id }
            manager.displays.forEach { $0.probeControls(apply: false) }
            wait(seconds: 2) { manager.displays.allSatisfy { $0.control != .probing } }
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                guard let png = render(PanelView(manager: manager), appearance: appearance) else { return 1 }
                let out = appearance == .aqua ? path : path.replacingOccurrences(of: ".png", with: "-dark.png")
                try? png.write(to: URL(fileURLWithPath: out))
                print(out)
            }

        default:
            print("""
            SupremeDisplay: sharp modes, HDR and brightness for every display.

              list                          every connected display
              status [display]              mode, HDR, brightness control, link
              modes [display]               every size macOS offers (incl. hidden sharp ones)
              set WxH[@hz] [standard] [display]
                                            switch size once (sharp HiDPI unless "standard")
              hdr [on|off] [display]        read or set HDR
              ddc [display]                 read the monitor's own controls (DDC/CI)
              macbook [on|off]              turn the MacBook screen off/on for this session
              login [off]                   register this app copy to open at login
              snapshot [path] [display]     render the menu-bar panel to PNGs (light and dark)

            [display] is a name (or part of it) or a display ID; default: first external.
            Run without arguments for the menu-bar app.
            """)
        }
        return 0
    }

    // MARK: Helpers

    /// A display by ID or (part of its) name; default the first external one.
    private static func pick(_ manager: DisplayManager, _ args: [String]) -> DisplayState? {
        guard let query = args.first else { return manager.externals.first ?? manager.displays.first }
        if let id = UInt32(query) { return manager.displays.first { $0.id == id } }
        return manager.displays.first { $0.name.localizedCaseInsensitiveContains(query) }
    }

    /// "2048x864@100" → target. Refresh 0 means "highest available".
    nonisolated static func parseMode(_ spec: String, hiDPI: Bool) -> ModeTarget? {
        let parts = spec.lowercased().split(separator: "@")
        let size = parts.first?.split(separator: "x").compactMap { Int($0) } ?? []
        guard size.count == 2, size[0] > 0, size[1] > 0 else { return nil }
        let rate = parts.count > 1 ? Double(parts[1]) ?? 0 : 0
        return ModeTarget(width: size[0], height: size[1], hiDPI: hiDPI, refreshRate: rate)
    }

    private static func printStatus(_ d: DisplayState) {
        print("display:    \(d.name) (id \(d.id), \(d.isBuiltin ? "built-in" : "external"), \(d.key))")
        print("mode:       \(d.current.map { "\($0.summary) [\($0.backingLabel)]" } ?? "–")")
        print("hdr:        \(d.hdrSupported ? (d.hdrEnabled ? "on" : "off") : "unsupported")")
        print("brightness: \(Int((d.level * 100).rounded()))% via \(d.control.label), max \(Int((d.maxLevel * 100).rounded()))%")
        print("gamma:      \(gammaSummary(d.id))")
        print("locked:     \(d.config.lock ? (d.config.mode?.summary ?? "yes") : "no")")
        print("presets:    \(d.config.presets.count)")
        if !d.isBuiltin, let link = LinkInfo.all().first { print("link:       \(link.summary)") }
    }

    /// What the display's gamma table does right now (set by the running app).
    private static func gammaSummary(_ id: CGDirectDisplayID) -> String {
        var r = [CGGammaValue](repeating: 0, count: 256), g = r, b = r
        var count: UInt32 = 0
        guard CGGetDisplayTransferByTable(id, 256, &r, &g, &b, &count) == .success, count > 1 else { return "unknown" }
        let top = Double(r[Int(count) - 1])
        if abs(top - 1) < 0.005 { return "peak 100%" }
        // top = gain^(1/2.2)
        return "peak \(Int((pow(top, 2.2) * 100).rounded()))% (colour profile + SupremeDisplay)"
    }

    /// Draws a SwiftUI view through a real window, so native controls render.
    private static func render(_ view: some View, appearance: NSAppearance.Name) -> Data? {
        let hosting = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        hosting.appearance = NSAppearance(named: appearance)
        let size = hosting.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10000, y: -10000), size: size),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.backgroundColor = .windowBackgroundColor
        window.contentView = hosting
        hosting.frame = NSRect(origin: .zero, size: size)
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        hosting.layoutSubtreeIfNeeded()
        defer { window.orderOut(nil) }
        guard let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) else { return nil }
        hosting.cacheDisplay(in: hosting.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    private static func notFound() -> Int32 {
        print("display not found; run `list`")
        return 1
    }

    /// Spins the run loop until `done` or the timeout (async work needs the main loop).
    private static func wait(seconds: Double, until done: () -> Bool) {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end, !done() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
    }

    private static func blocking<T: Sendable>(_ work: @escaping @Sendable () async -> T) -> T {
        nonisolated(unsafe) var result: T?
        let task = Task.detached { result = await work() }
        while result == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        _ = task
        return result!
    }
}
