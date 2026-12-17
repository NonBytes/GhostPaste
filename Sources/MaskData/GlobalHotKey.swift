import Carbon.HIToolbox
import Foundation

enum QuickMaskHotkey: String, CaseIterable, Identifiable, Sendable {
    case off
    case ctrlOptionM
    case ctrlShiftM
    case optionShiftM
    case cmdOptionM

    var id: String { rawValue }

    var title: String {
        switch self {
        case .off: "Off"
        case .ctrlOptionM: "⌃⌥M"
        case .ctrlShiftM: "⌃⇧M"
        case .optionShiftM: "⌥⇧M"
        case .cmdOptionM: "⌘⌥M"
        }
    }

    var keyCode: UInt32 { UInt32(kVK_ANSI_M) }

    var modifiers: UInt32 {
        switch self {
        case .off: 0
        case .ctrlOptionM: UInt32(controlKey | optionKey)
        case .ctrlShiftM: UInt32(controlKey | shiftKey)
        case .optionShiftM: UInt32(optionKey | shiftKey)
        case .cmdOptionM: UInt32(cmdKey | optionKey)
        }
    }
}

@MainActor
final class GlobalHotKeyManager {
    static let shared = GlobalHotKeyManager()

    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private var handler: (@MainActor () -> Void)?

    func register(_ hotkey: QuickMaskHotkey, action: @escaping @MainActor () -> Void) {
        unregister()
        guard hotkey != .off else { return }
        handler = action

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, _, userData in
                guard let userData else { return noErr }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                Task { @MainActor in
                    manager.handler?()
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &handlerRef
        )

        let hotKeyID = EventHotKeyID(signature: 0x524C4E53, id: 1) // 'RLNS'
        RegisterEventHotKey(hotkey.keyCode, hotkey.modifiers, hotKeyID, GetApplicationEventTarget(), 0, &hotKeyRef)
    }

    func unregister() {
        if let hotKeyRef {
            UnregisterEventHotKey(hotKeyRef)
            self.hotKeyRef = nil
        }
        if let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
        handler = nil
    }
}
