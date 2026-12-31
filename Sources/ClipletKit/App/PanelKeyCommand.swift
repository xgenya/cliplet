import AppKit
import Carbon

extension NSEvent.ModifierFlags {
    var panelModifiers: Self { intersection([.command, .control, .option, .shift, .function]) }
}

enum PanelKeyCommand: Equatable {
    case passThrough, ignore, focusSearch, dismiss, move(Int)
    case perform(PasteAction), toggleContinuousPaste, pin, delete, open, rename, settings, actions, filter

    @MainActor
    static func resolve(_ event: NSEvent, responder: NSResponder?, showingActions: Bool) -> Self {
        // The local monitor runs before the field editor has handled the input method's candidate keys.
        if (responder as? NSTextInputClient)?.hasMarkedText() == true { return .passThrough }

        let code = Int(event.keyCode)
        let flags = event.modifierFlags.panelModifiers
        let key = event.charactersIgnoringModifiers?.lowercased()
        if code == kVK_Return || code == kVK_ANSI_KeypadEnter {
            let action: PasteAction
            switch flags {
            case []: action = .paste
            case .shift: action = .plainText
            case .command: action = .copy
            default: return .passThrough
            }
            if event.isARepeat { return .ignore }
            return showingActions ? .passThrough : .perform(action)
        }
        let isDelete = flags == .control && key == "x"
        let isPin = flags == .command && key == "."
        // A held shortcut can outlive the actions menu and target the next selection.
        if event.isARepeat && (isDelete || isPin) { return .ignore }
        if code == kVK_Escape, flags.isEmpty { return .dismiss }
        if flags == .command, key == "k" { return .actions }
        if showingActions { return .passThrough }

        // AppKit marks the arrow keys as function keys even without Fn held.
        if flags.isEmpty || flags == .function {
            if code == kVK_DownArrow { return .move(1) }
            if code == kVK_UpArrow { return .move(-1) }
        }
        if flags == [.command, .shift], key == "p" { return event.isARepeat ? .ignore : .toggleContinuousPaste }
        if isDelete { return .delete }
        if isPin { return .pin }
        if flags == .command {
            switch key {
            case "o": return .open
            case "e": return .rename
            case ",": return .settings
            case "p": return .filter
            default: return .passThrough
            }
        }
        if flags.isDisjoint(with: [.command, .control, .function]), let scalar = event.characters?.unicodeScalars.first,
            !CharacterSet.controlCharacters.contains(scalar)
        {
            return .focusSearch
        }
        return .passThrough
    }
}
