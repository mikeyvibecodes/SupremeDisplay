import Carbon
import Foundation

/// Global shortcuts through Carbon hot keys. These need no permission, so
/// they're the safety net when the brightness keys aren't set up:
///
/// - ⌃⌥⌘↑ / ⌃⌥⌘↓: brightness up / down on the display under the mouse
/// - ⌃⌥⌘B: bring back the MacBook screen
@MainActor
final class HotKeys {
    enum Action: UInt32, CaseIterable {
        case brightnessUp = 1
        case brightnessDown = 2
        case bringBackBuiltIn = 3

        var keyCode: Int {
            switch self {
            case .brightnessUp: kVK_UpArrow
            case .brightnessDown: kVK_DownArrow
            case .bringBackBuiltIn: kVK_ANSI_B
            }
        }

        var label: String {
            switch self {
            case .brightnessUp: "⌃⌥⌘↑"
            case .brightnessDown: "⌃⌥⌘↓"
            case .bringBackBuiltIn: "⌃⌥⌘B"
            }
        }
    }

    private var refs: [EventHotKeyRef] = []
    private var handlerRef: EventHandlerRef?
    nonisolated(unsafe) fileprivate static var onAction: (@MainActor (Action) -> Void)?

    func register(_ handler: @escaping @MainActor (Action) -> Void) {
        Self.onAction = handler
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                              MemoryLayout<EventHotKeyID>.size, nil, &id)
            if let action = HotKeys.Action(rawValue: id.id) {
                MainActor.assumeIsolated { HotKeys.onAction?(action) }
            }
            return noErr
        }, 1, &spec, nil, &handlerRef)

        let modifiers = UInt32(controlKey | optionKey | cmdKey)
        for action in Action.allCases {
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x5344_4953), id: action.rawValue)  // 'SDIS'
            let status = RegisterEventHotKey(UInt32(action.keyCode), modifiers, id, GetApplicationEventTarget(), 0, &ref)
            if status == noErr, let ref {
                refs.append(ref)
            } else {
                Log.info("shortcut \(action) not available (taken by another app? error \(status))")
            }
        }
    }
}
