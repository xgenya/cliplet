import AppKit
import Carbon

enum PanelKeyCommand: Equatable {
    case passThrough, ignore, focusSearch, dismiss, move(Int)
    case paste, copy, pin, delete, open, rename, settings, actions, filter

    @MainActor
    static func resolve(_ event: NSEvent, responder: NSResponder?, showingActions: Bool) -> Self {
        // The local monitor runs before the field editor has handled the input method's candidate keys.
        if (responder as? NSTextInputClient)?.hasMarkedText() == true { return .passThrough }

        let code = Int(event.keyCode)
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased()
        let isReturn = code == kVK_Return || code == kVK_ANSI_KeypadEnter
        let isDelete = flags.contains(.control) && key == "x"
        // A held shortcut can outlive the actions menu and target the next selection.
        if event.isARepeat && (isDelete || isReturn) { return .ignore }
        if code == kVK_Escape { return .dismiss }
        if flags.contains(.command), key == "k" { return .actions }
        if showingActions { return .passThrough }

        if code == kVK_DownArrow { return .move(1) }
        if code == kVK_UpArrow { return .move(-1) }
        if isReturn { return flags.contains(.command) ? .copy : .paste }
        if isDelete { return .delete }
        if flags.contains(.command) {
            switch key {
            case ".": return .pin
            case "o": return .open
            case "e": return .rename
            case ",": return .settings
            case "p": return .filter
            default: return .passThrough
            }
        }
        if flags.isDisjoint(with: [.control, .function]), let scalar = event.characters?.unicodeScalars.first,
            !CharacterSet.controlCharacters.contains(scalar)
        {
            return .focusSearch
        }
        return .passThrough
    }
}
