import Carbon.HIToolbox
import Foundation

enum HotkeyCombo: String, CaseIterable, Sendable {
    case off
    case ctrlOption
    case ctrlOptionShift
    case ctrlShift
    case optionShift
    case cmdOption

    var modifiers: UInt32 {
        switch self {
        case .off: 0
        case .ctrlOption: UInt32(controlKey | optionKey)
        case .ctrlOptionShift: UInt32(controlKey | optionKey | shiftKey)
        case .ctrlShift: UInt32(controlKey | shiftKey)
        case .optionShift: UInt32(optionKey | shiftKey)
        case .cmdOption: UInt32(cmdKey | optionKey)
        }
    }

    var symbolPrefix: String {
        switch self {
        case .off: "Off"
        case .ctrlOption: "⌃⌥"
        case .ctrlOptionShift: "⌃⌥⇧"
        case .ctrlShift: "⌃⇧"
        case .optionShift: "⌥⇧"
        case .cmdOption: "⌘⌥"
        }
    }
}

enum QuickMaskHotkey: String, CaseIterable, Identifiable, Sendable {
    case off
    case ctrlOptionM
    case ctrlShiftM
    case optionShiftM
    case cmdOptionM

    var id: String { rawValue }

    var combo: HotkeyCombo {
        switch self {
        case .off: .off
        case .ctrlOptionM: .ctrlOption
        case .ctrlShiftM: .ctrlShift
        case .optionShiftM: .optionShift
        case .cmdOptionM: .cmdOption
        }
    }

    var title: String { combo == .off ? "Off" : "\(combo.symbolPrefix)M" }
    var keyCode: UInt32 { UInt32(kVK_ANSI_M) }
    var modifiers: UInt32 { combo.modifiers }
}

enum QuickUnmaskHotkey: String, CaseIterable, Identifiable, Sendable {
    case off
    case ctrlOptionU
    case ctrlShiftU
    case optionShiftU
    case cmdOptionU

    var id: String { rawValue }

    var combo: HotkeyCombo {
        switch self {
        case .off: .off
        case .ctrlOptionU: .ctrlOption
        case .ctrlShiftU: .ctrlShift
        case .optionShiftU: .optionShift
        case .cmdOptionU: .cmdOption
        }
    }

    var title: String { combo == .off ? "Off" : "\(combo.symbolPrefix)U" }
    var keyCode: UInt32 { UInt32(kVK_ANSI_U) }
    var modifiers: UInt32 { combo.modifiers }
}

enum ShowWindowHotkey: String, CaseIterable, Identifiable, Sendable {
    case off
    case ctrlOptionShiftG
    case ctrlOptionG
    case ctrlShiftG
    case optionShiftG
    case cmdOptionG

    var id: String { rawValue }

    var combo: HotkeyCombo {
        switch self {
        case .off: .off
        case .ctrlOptionShiftG: .ctrlOptionShift
        case .ctrlOptionG: .ctrlOption
        case .ctrlShiftG: .ctrlShift
        case .optionShiftG: .optionShift
        case .cmdOptionG: .cmdOption
        }
    }

    var title: String { combo == .off ? "Off" : "\(combo.symbolPrefix)G" }
    var keyCode: UInt32 { UInt32(kVK_ANSI_G) }
    var modifiers: UInt32 { combo.modifiers }
}

@MainActor
final class GlobalHotKeyManager {
    static let shared = GlobalHotKeyManager()

    private var hotKeys: [UInt32: (ref: EventHotKeyRef, action: @MainActor () -> Void)] = [:]
    private var handlerRef: EventHandlerRef?

    func register(_ hotkey: QuickMaskHotkey, action: @escaping @MainActor () -> Void) {
        registerHotKey(id: 1, keyCode: hotkey.keyCode, modifiers: hotkey.modifiers, enabled: hotkey != .off, action: action)
    }

    func registerUnmask(_ hotkey: QuickUnmaskHotkey, action: @escaping @MainActor () -> Void) {
        registerHotKey(id: 2, keyCode: hotkey.keyCode, modifiers: hotkey.modifiers, enabled: hotkey != .off, action: action)
    }

    func registerShowWindow(_ hotkey: ShowWindowHotkey, action: @escaping @MainActor () -> Void) {
        registerHotKey(id: 3, keyCode: hotkey.keyCode, modifiers: hotkey.modifiers, enabled: hotkey != .off, action: action)
    }

    private func registerHotKey(
        id: UInt32,
        keyCode: UInt32,
        modifiers: UInt32,
        enabled: Bool,
        action: @escaping @MainActor () -> Void
    ) {
        unregister(id: id)
        guard enabled else { return }
        ensureEventHandlerInstalled()

        var ref: EventHotKeyRef?
        let hotKeyID = EventHotKeyID(signature: 0x524C4E53, id: id) // 'RLNS'
        RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &ref)
        if let ref {
            hotKeys[id] = (ref, action)
        }
    }

    private func ensureEventHandlerInstalled() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData in
                guard let userData, let event else { return noErr }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr else { return noErr }
                let manager = Unmanaged<GlobalHotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                let id = hotKeyID.id
                Task { @MainActor in
                    manager.hotKeys[id]?.action()
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &handlerRef
        )
    }

    func unregister(id: UInt32) {
        if let existing = hotKeys.removeValue(forKey: id) {
            UnregisterEventHotKey(existing.ref)
        }
        if hotKeys.isEmpty, let handlerRef {
            RemoveEventHandler(handlerRef)
            self.handlerRef = nil
        }
    }

    func unregister() {
        for id in Array(hotKeys.keys) {
            unregister(id: id)
        }
    }
}
