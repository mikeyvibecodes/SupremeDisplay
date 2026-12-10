import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let manager = DisplayManager()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private let hotKeys = HotKeys()
    private lazy var keys = BrightnessKeys { [weak self] up, isDown in
        self?.manager.handleBrightnessKey(up: up, isDown: isDown) ?? false
    }
    private var keysRetry: Task<Void, Never>?
    private var outsideClicks: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if terminateIfAlreadyRunning() { return }
        Log.toFile = true
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        Log.info("SupremeDisplay \(version) started (macOS \(ProcessInfo.processInfo.operatingSystemVersionString))")

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = MenuBarIcon.image
            button.action = #selector(togglePopover(_:))
            button.target = self
        }
        statusItem = item

        popover.behavior = .transient
        popover.delegate = self
        popover.animates = false
        // Track the panel's size: sections appear after launch (e.g. once the
        // DDC probe finishes), and a fixed popover would clip.
        let hosting = NSHostingController(rootView: PanelView(manager: manager))
        hosting.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hosting

        let settings = Settings.shared
        if !settings.firstRunDone {
            settings.firstRunDone = true
            LoginItem.set(true)
        }

        manager.onKeysChanged = { [weak self] in self?.updateKeys() }
        manager.start()
        TestHook.install(manager: manager)
        hotKeys.register { [weak self] action in self?.manager.shortcut(action) }
        updateKeys()
    }

    func applicationWillTerminate(_ notification: Notification) {
        keys.stop()
        manager.stop()
        Log.info("quit: screens restored")
    }

    /// Starts the brightness-key listener when it's wanted and allowed. Until
    /// permission is granted, checks every few seconds so it starts by itself.
    private func updateKeys() {
        keysRetry?.cancel()
        guard manager.brightnessKeys else {
            keys.stop()
            return
        }
        if keys.start() {
            manager.updateKeysAllowed()
            Log.info("brightness keys listening")
            return
        }
        Log.info("brightness keys waiting for Accessibility permission")
        keysRetry = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                guard let self, self.manager.brightnessKeys else { return }
                if self.keys.start() {
                    self.manager.updateKeysAllowed()
                    Log.info("Accessibility allowed: brightness keys listening")
                    return
                }
            }
        }
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            manager.refreshAll()
            // A menu-bar app isn't active, so macOS can miss "clicked outside".
            // Activating it and watching clicks in other apps makes closing reliable.
            NSApp.activate()
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            outsideClicks = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.popover.performClose(nil) }
            }
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let outsideClicks { NSEvent.removeMonitor(outsideClicks) }
        outsideClicks = nil
    }

    private func terminateIfAlreadyRunning() -> Bool {
        guard let bundleID = Bundle.main.bundleIdentifier else { return false }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        guard !others.isEmpty else { return false }
        NSApp.terminate(nil)
        return true
    }
}

/// The menu-bar icon: a monitor with a small sparkle (sharpness), drawn as a
/// template so it adapts to light and dark menu bars.
enum MenuBarIcon {
    static var image: NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            NSColor.black.set()
            let screen = NSBezierPath(roundedRect: NSRect(x: 1.2, y: 2.2, width: 17.6, height: 10.6), xRadius: 2, yRadius: 2)
            screen.lineWidth = 1.4
            screen.stroke()
            let stand = NSBezierPath()
            stand.move(to: NSPoint(x: 10, y: 12.8)); stand.line(to: NSPoint(x: 10, y: 15))
            stand.move(to: NSPoint(x: 6.5, y: 15.6)); stand.line(to: NSPoint(x: 13.5, y: 15.6))
            stand.lineWidth = 1.4
            stand.lineCapStyle = .round
            stand.stroke()
            // four-point sparkle in the screen
            let c = NSPoint(x: 10, y: 7.5), r: CGFloat = 3.4, w: CGFloat = 0.9
            let star = NSBezierPath()
            star.move(to: NSPoint(x: c.x, y: c.y - r))
            star.line(to: NSPoint(x: c.x + w, y: c.y - w)); star.line(to: NSPoint(x: c.x + r, y: c.y))
            star.line(to: NSPoint(x: c.x + w, y: c.y + w)); star.line(to: NSPoint(x: c.x, y: c.y + r))
            star.line(to: NSPoint(x: c.x - w, y: c.y + w)); star.line(to: NSPoint(x: c.x - r, y: c.y))
            star.line(to: NSPoint(x: c.x - w, y: c.y - w)); star.close()
            star.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "SupremeDisplay"
        return image
    }
}
