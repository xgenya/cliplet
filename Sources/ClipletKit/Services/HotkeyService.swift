import AppKit
import Carbon
import Foundation

struct GlobalHotkey: Equatable {
    let keyCode: UInt32
    let carbonModifiers: UInt32
    let keyEquivalent: String
    let keyDisplay: String

    static let defaultValue = GlobalHotkey(
        keyCode: kVK_ANSI_V,
        carbonModifiers: optionKey,
        keyEquivalent: "v",
        keyDisplay: "V"
    )!

    var displayString: String {
        var result = ""
        if carbonModifiers & UInt32(controlKey) != 0 { result += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { result += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { result += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { result += "⌘" }
        return result + keyDisplay
    }

    var appKitModifiers: NSEvent.ModifierFlags {
        var result: NSEvent.ModifierFlags = []
        if carbonModifiers & UInt32(controlKey) != 0 { result.insert(.control) }
        if carbonModifiers & UInt32(optionKey) != 0 { result.insert(.option) }
        if carbonModifiers & UInt32(shiftKey) != 0 { result.insert(.shift) }
        if carbonModifiers & UInt32(cmdKey) != 0 { result.insert(.command) }
        return result
    }

    init?(keyCode: Int, carbonModifiers: Int, keyEquivalent: String, keyDisplay: String) {
        // Validate recorded and stored shortcuts before narrowing or registering them system-wide.
        let required = cmdKey | optionKey | controlKey
        guard (0...127).contains(keyCode), carbonModifiers & required != 0,
            carbonModifiers & ~(required | shiftKey) == 0, !keyEquivalent.isEmpty, !keyDisplay.isEmpty
        else { return nil }
        self.keyCode = UInt32(keyCode)
        self.carbonModifiers = UInt32(carbonModifiers)
        self.keyEquivalent = keyEquivalent
        self.keyDisplay = keyDisplay
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers = 0
        if flags.contains(.control) { modifiers |= controlKey }
        if flags.contains(.option) { modifiers |= optionKey }
        if flags.contains(.shift) { modifiers |= shiftKey }
        if flags.contains(.command) { modifiers |= cmdKey }
        let equivalent = event.charactersIgnoringModifiers ?? ""
        self.init(
            keyCode: Int(event.keyCode), carbonModifiers: modifiers, keyEquivalent: equivalent.lowercased(),
            keyDisplay: Self.displayName(keyCode: event.keyCode, characters: equivalent))
    }

    private static func displayName(keyCode: UInt16, characters: String) -> String {
        switch Int(keyCode) {
        case kVK_Return: return "↩"
        case kVK_Tab: return "⇥"
        case kVK_Space: return "Space"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_Home: return "↖"
        case kVK_End: return "↘"
        case kVK_PageUp: return "⇞"
        case kVK_PageDown: return "⇟"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_DownArrow: return "↓"
        case kVK_UpArrow: return "↑"
        default: return characters.uppercased()
        }
    }
}

final class HotkeyService {
    private var hotKeyRef: EventHotKeyRef?
    private var handlerRef: EventHandlerRef?
    private(set) var registeredShortcut: GlobalHotkey?
    var onPressed: (() -> Void)?

    @discardableResult
    func register(_ shortcut: GlobalHotkey) -> Bool {
        installHandlerIfNeeded()

        let previousShortcut = registeredShortcut
        unregisterCurrentHotkey()
        if registerCarbonHotkey(shortcut) {
            registeredShortcut = shortcut
            return true
        }

        if let previousShortcut, registerCarbonHotkey(previousShortcut) {
            registeredShortcut = previousShortcut
        }
        return false
    }

    private func installHandlerIfNeeded() {
        guard handlerRef == nil else { return }
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: OSType(kEventHotKeyPressed))
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, pointer in
                guard let pointer else { return noErr }
                let service = Unmanaged<HotkeyService>.fromOpaque(pointer).takeUnretainedValue()
                var hotKeyID = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &hotKeyID)
                if hotKeyID.id == 1 { service.onPressed?() }
                return noErr
            }, 1, &eventType, Unmanaged.passUnretained(self).toOpaque(), &handlerRef)
    }

    private func registerCarbonHotkey(_ shortcut: GlobalHotkey) -> Bool {
        let id = EventHotKeyID(signature: OSType(0x434C4950), id: 1)  // CLIP
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            shortcut.keyCode,
            shortcut.carbonModifiers,
            id,
            GetApplicationEventTarget(),
            0,
            &reference
        )
        guard status == noErr, let reference else { return false }
        hotKeyRef = reference
        return true
    }

    private func unregisterCurrentHotkey() {
        if let hotKeyRef { UnregisterEventHotKey(hotKeyRef) }
        hotKeyRef = nil
        registeredShortcut = nil
    }

    deinit {
        unregisterCurrentHotkey()
        if let handlerRef { RemoveEventHandler(handlerRef) }
    }
}
