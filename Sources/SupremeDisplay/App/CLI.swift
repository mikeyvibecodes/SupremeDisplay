import AppKit
import CoreGraphics
import SwiftUI

/// `SupremeDisplay <command>` for scripting and diagnostics.
@MainActor
enum CLI {
    static let commands = ["status", "modes", "apply", "hdr", "ddc", "snapshot", "login", "help"]

    static func handles(_ arg: String) -> Bool { commands.contains(arg) || arg == "--help" }

    static func run(_ args: [String]) -> Int32 {
        let controller = DisplayController()
        controller.refresh()
        switch args.first {
        case "status":
            controller.assess()
            printStatus(controller)
        case "modes":
            guard controller.displayID != nil else { return notConnected() }
            let current = controller.current
            for mode in ModeMatcher.sizes(in: controller.modes, hiDPIOnly: false) {
                let rates = ModeMatcher.refreshRates(for: ModeTarget(mode), in: controller.modes).map { "\(Int($0))" }
                let mark = current.map { $0.width == mode.width && $0.height == mode.height && $0.isHiDPI == mode.isHiDPI } == true ? "*" : " "
                print("\(mark) \(mode.sizeLabel)\(mode.isHiDPI ? " HiDPI" : "")  [\(mode.backingLabel)]  \(rates.joined(separator: "/")) Hz")
            }
        case "apply":
            guard controller.displayID != nil else { return notConnected() }
            if let name = args.dropFirst().first {
                guard let preset = PicturePreset(rawValue: name) else {
                    print("unknown preset \(name); use: \(PicturePreset.allCases.map(\.rawValue).joined(separator: ", "))")
                    return 2
                }
                Settings.shared.preset = preset
            }
            let fresh = DisplayController()
            fresh.enforce("cli", force: true)
            // Second pass: an HDR change must settle before the mode is set.
            for _ in 0..<6 {
                RunLoop.main.run(until: Date().addingTimeInterval(1))
                fresh.enforce("cli verify", force: true)
                if fresh.status == .locked { break }
            }
            printStatus(fresh)
            return fresh.status == .locked ? 0 : 1
        case "hdr":
            guard let id = controller.displayID else { return notConnected() }
            guard let arg = args.dropFirst().first, arg == "on" || arg == "off" else {
                print("HDR is \(HDR.isEnabled(id) ? "on" : "off")")
                return 0
            }
            print(HDR.set(arg == "on", on: id) ? "HDR \(arg)" : "failed")
        case "login":
            // Re-registers this bundle as the login item (after moving the app).
            if args.dropFirst().first == "off" {
                LoginItem.set(false)
            } else {
                LoginItem.set(false)
                LoginItem.set(true)
            }
            print("open at login: \(LoginItem.isEnabled ? "on" : "off") (\(Bundle.main.bundlePath))")
        case "snapshot":
            // Renders the menu bar panel to a PNG (for checking the UI).
            let path = args.dropFirst().first ?? "panel.png"
            controller.assess()
            let renderer = ImageRenderer(content: PanelView(controller: controller).background(Color(nsColor: .windowBackgroundColor)))
            renderer.scale = 2
            guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            else { return 1 }
            try? png.write(to: URL(fileURLWithPath: path))
            print(path)
        case "ddc":
            let semaphore = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var lines: [String] = []
            Task.detached {
                guard let channel = DDCChannel.forDisplay(LGProfile.key) else {
                    lines = ["no external AV service"]
                    semaphore.signal()
                    return
                }
                for code in VCP.allCases {
                    let value = await channel.read(code)
                    lines.append(String(format: "VCP 0x%02X %@: %@", code.rawValue, "\(code)",
                                        value.map { "\($0.current)/\($0.maximum)" } ?? "no reply"))
                }
                semaphore.signal()
            }
            while semaphore.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
            lines.forEach { print($0) }
        default:
            print("""
            SupremeDisplay — keeps the LG ULTRAWIDE sharp.
              status            current mode, HDR, link
              modes             every mode macOS offers the LG
              apply [preset]    apply a preset once (hdr | hdrFullColour | sharp)
              hdr [on|off]      read or set HDR on the LG
              ddc               probe DDC/CI hardware controls
              login [off]       register this app copy to open at login
              snapshot [path]   render the menu bar panel to a PNG
            Run without arguments for the menu bar app.
            """)
        }
        return 0
    }

    private static func printStatus(_ c: DisplayController) {
        print("display:  \(c.displayID.map { "\(LGProfile.name) (id \($0))" } ?? "not connected")")
        print("mode:     \(c.current.map { "\($0.summary) [\($0.backingLabel)]" } ?? "–")")
        print("target:   \(c.target.summary) (\(c.preset.rawValue))")
        print("hdr:      \(c.hdrSupported ? (c.hdrEnabled ? "on" : "off") : "unsupported")")
        print("link:     \(c.link?.summary ?? "–")")
        print("macbook:  \(c.builtInSummary ?? "–")")
        print("status:   \(c.status.label)")
    }

    private static func notConnected() -> Int32 {
        print("\(LGProfile.name) is not connected")
        return 1
    }
}
