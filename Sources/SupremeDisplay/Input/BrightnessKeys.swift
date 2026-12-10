import AppKit
import ApplicationServices
import CoreGraphics

/// Listens for the keyboard brightness keys and hands them to the display
/// under the mouse. Keys over the MacBook screen pass through to macOS, so
/// its own brightness (and the system's on-screen display) keep working.
///
/// Needs the Accessibility permission (macOS requires it to read keys).
@MainActor
final class BrightnessKeys {
    /// Called for every brightness key press (`isDown`) and release. Returns
    /// true when the key belongs to SupremeDisplay (and should be swallowed);
    /// only presses change brightness.
    typealias Handler = @MainActor (_ up: Bool, _ isDown: Bool) -> Bool

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private let handler: Handler
    nonisolated(unsafe) fileprivate static var current: BrightnessKeys?

    init(handler: @escaping Handler) { self.handler = handler }

    var isRunning: Bool { tap != nil }

    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Shows the macOS prompt and opens the Accessibility settings page.
    static func askForPermission() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// Starts listening. Returns false without permission.
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        guard Self.isTrusted else { return false }
        // NX_SYSDEFINED (14) carries the media and brightness keys; keyDown covers
        // keyboards that send brightness as key codes 144/145.
        let mask = CGEventMask(1 << 14) | CGEventMask(1 << CGEventType.keyDown.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: brightnessTapCallback, userInfo: nil)
        else { return false }
        Self.current = self
        self.tap = tap
        source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        if Self.current === self { Self.current = nil }
    }

    fileprivate func reenable() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    fileprivate func handle(up: Bool, isDown: Bool) -> Bool { handler(up, isDown) }
}

/// What a raw event means for brightness, kept pure so it's unit-tested.
enum BrightnessKeyDecoder {
    static let brightnessUp = 2  // NX_KEYTYPE_BRIGHTNESS_UP
    static let brightnessDown = 3  // NX_KEYTYPE_BRIGHTNESS_DOWN

    /// Decodes NX_SYSDEFINED `data1`: returns (up?, isKeyDown) for brightness keys, nil otherwise.
    static func decode(subtype: Int16, data1: Int) -> (up: Bool, down: Bool)? {
        guard subtype == 8 else { return nil }
        let keyCode = (data1 & 0xFFFF_0000) >> 16
        let keyState = (data1 & 0xFF00) >> 8
        guard keyCode == brightnessUp || keyCode == brightnessDown else { return nil }
        return (keyCode == brightnessUp, keyState == 0x0A)
    }

    /// Key codes some keyboards send for brightness instead of NX_SYSDEFINED.
    static func decode(keyCode: Int64) -> Bool? {
        switch keyCode {
        case 144: true
        case 145: false
        default: nil
        }
    }
}

private func brightnessTapCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, userInfo: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    // macOS disables slow or timed-out taps; turn it straight back on.
    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        MainActor.assumeIsolated { BrightnessKeys.current?.reenable() }
        return Unmanaged.passUnretained(event)
    }
    var press: (up: Bool, down: Bool)?
    if type.rawValue == 14, let ns = NSEvent(cgEvent: event) {
        press = BrightnessKeyDecoder.decode(subtype: ns.subtype.rawValue, data1: ns.data1)
    } else if type == .keyDown, let up = BrightnessKeyDecoder.decode(keyCode: event.getIntegerValueField(.keyboardEventKeycode)) {
        press = (up, true)
    }
    guard let press else { return Unmanaged.passUnretained(event) }
    let handled = MainActor.assumeIsolated { () -> Bool in
        guard let keys = BrightnessKeys.current else { return false }
        // Releases of keys we handle are swallowed too, so macOS never sees half a press.
        return keys.handle(up: press.up, isDown: press.down)
    }
    return handled ? nil : Unmanaged.passUnretained(event)
}
