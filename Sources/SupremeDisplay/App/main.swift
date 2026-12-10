import AppKit

let arguments = Array(CommandLine.arguments.dropFirst())

if let command = arguments.first, CLI.handles(command) {
    exit(MainActor.assumeIsolated { CLI.run(arguments) })
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
