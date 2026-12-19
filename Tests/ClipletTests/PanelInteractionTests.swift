import AppKit
import Carbon
import XCTest
@testable import ClipletKit

@MainActor
final class PanelInteractionTests: XCTestCase {
    private func key(
        _ code: Int, _ text: String, flags: NSEvent.ModifierFlags = [], repeatKey: Bool = false
    ) throws -> NSEvent {
        try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: text, charactersIgnoringModifiers: text, isARepeat: repeatKey, keyCode: UInt16(code)))
    }

    func testComposingSearchOwnsReturnArrowsAndEscapeUntilCommit() throws {
        let editor = NSTextView(frame: .zero)
        editor.setMarkedText(
            "ni", selectedRange: NSRange(location: 2, length: 0),
            replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue(editor.hasMarkedText())
        let enter = try key(kVK_Return, "\r")
        let keys = try [
            enter, key(kVK_ANSI_KeypadEnter, "\r"), key(kVK_Return, "\r", flags: .command),
            key(kVK_UpArrow, "\u{F700}"), key(kVK_DownArrow, "\u{F701}"), key(kVK_Escape, "\u{1B}"),
        ]
        for event in keys {
            XCTAssertEqual(PanelKeyCommand.resolve(event, responder: editor, showingActions: false), .passThrough)
        }
        editor.unmarkText()
        XCTAssertEqual(PanelKeyCommand.resolve(enter, responder: editor, showingActions: false), .paste)
    }

    func testHeldDeleteAndReturnCannotActOnAnotherItemAfterMenuDismissal() throws {
        let delete = try key(kVK_ANSI_X, "x", flags: .control)
        XCTAssertEqual(PanelKeyCommand.resolve(delete, responder: nil, showingActions: false), .delete)
        XCTAssertEqual(PanelKeyCommand.resolve(delete, responder: nil, showingActions: true), .passThrough)
        let repeatedDelete = try key(kVK_ANSI_X, "x", flags: .control, repeatKey: true)
        let repeatedReturn = try key(kVK_Return, "\r", repeatKey: true)
        for showingActions in [true, false] {
            for event in [repeatedDelete, repeatedReturn] {
                XCTAssertEqual(PanelKeyCommand.resolve(event, responder: nil, showingActions: showingActions), .ignore)
            }
        }
        let down = try key(kVK_DownArrow, "\u{F701}", repeatKey: true)
        XCTAssertEqual(PanelKeyCommand.resolve(down, responder: nil, showingActions: false), .move(1))
        XCTAssertEqual(PanelKeyCommand.resolve(down, responder: nil, showingActions: true), .passThrough)
    }

    func testShortcutsRequireExactModifiersWithoutInterceptingOtherEditingCommands() throws {
        let editor = NSTextView(frame: .zero)
        for extra in [NSEvent.ModifierFlags.option, .shift, .command, .function] {
            let event = try key(kVK_ANSI_X, "x", flags: [.control, extra])
            XCTAssertEqual(PanelKeyCommand.resolve(event, responder: editor, showingActions: false), .passThrough)
        }
        let passThrough = try [
            key(kVK_ANSI_K, "k", flags: [.command, .shift]),
            key(kVK_ANSI_Period, ".", flags: [.command, .option]),
            key(kVK_Return, "\r", flags: [.command, .option]),
            key(kVK_UpArrow, "\u{F700}", flags: [.command, .function]),
        ]
        for event in passThrough {
            XCTAssertEqual(PanelKeyCommand.resolve(event, responder: editor, showingActions: false), .passThrough)
        }
        let down = try key(kVK_DownArrow, "\u{F701}", flags: [.function, .numericPad])
        XCTAssertEqual(PanelKeyCommand.resolve(down, responder: editor, showingActions: false), .move(1))
        let delete = try key(kVK_ANSI_X, "X", flags: [.capsLock, .control])
        XCTAssertEqual(PanelKeyCommand.resolve(delete, responder: editor, showingActions: false), .delete)
    }

    func testInvalidStoredShortcutsFallBackWithoutTrappingOrRegisteringOrdinaryTyping() throws {
        let name = "Cliplet.Tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("a", forKey: "hotkeyKeyEquivalent")
        defaults.set("A", forKey: "hotkeyKeyDisplay")
        let invalid = [
            (kVK_ANSI_A, shiftKey), (kVK_ANSI_A, 0), (kVK_ANSI_A, -1), (kVK_ANSI_A, Int.max),
            (kVK_ANSI_A, optionKey | alphaLock), (-1, controlKey), (128, controlKey), (Int.max, optionKey),
        ]
        for (code, modifiers) in invalid {
            defaults.set(code, forKey: "hotkeyKeyCode")
            defaults.set(modifiers, forKey: "hotkeyModifiers")
            XCTAssertEqual(AppSettings(defaults: defaults).globalHotkey, .defaultValue)
        }
        defaults.set(kVK_ANSI_A, forKey: "hotkeyKeyCode")
        defaults.set(shiftKey | cmdKey, forKey: "hotkeyModifiers")
        XCTAssertEqual(AppSettings(defaults: defaults).globalHotkey.displayString, "⇧⌘A")
    }

    func testClockRollbackKeepsKeyboardOrderAndVisualOrderAligned() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let now = Date()
        let future = fixtureItem("before clock correction", date: now.addingTimeInterval(172_800))
        let today = fixtureItem("after clock correction", date: now)
        let store = ClipboardStore(
            settings: settings, repository: MemoryHistoryRepository(items: [today, future]), maintenanceInterval: nil)
        let state = ClipboardViewState(store: store)
        XCTAssertEqual(state.listRows.prefix(2).map(\.id), [.header(.future), .item(future.id)])
        XCTAssertEqual(state.selectedID, future.id)
        state.select(offset: 1)
        XCTAssertEqual(state.selectedID, today.id)
    }

    func testBlankFirstLinesDoNotHideTextTitle() {
        let source = "   \r\n\t\n   func greet() {}  \nmore code"
        let item = fixtureItem(source)
        XCTAssertEqual(item.displayTitle, "func greet() {}")
        XCTAssertEqual(item.text, source)
        XCTAssertFalse(fixtureItem(" \t\n").displayTitle.isEmpty)
    }

    func testDeletionKeepsSelectionNearTheRemovedRowWithinSearchResults() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let now = Date()
        let pin = fixtureItem("entry pinned", pinned: true)
        let first = fixtureItem("entry first", date: now)
        let middle = fixtureItem("entry middle", date: now.addingTimeInterval(-10))
        let hidden = fixtureItem("unrelated", date: now.addingTimeInterval(-15))
        let last = fixtureItem("entry last", date: now.addingTimeInterval(-20))
        let repository = MemoryHistoryRepository(items: [pin, first, middle, hidden, last])
        let store = ClipboardStore(settings: settings, repository: repository, maintenanceInterval: nil)
        let state = ClipboardViewState(store: store)
        state.query = "entry"
        state.selectedID = middle.id
        store.delete(middle.id)
        XCTAssertEqual(state.selectedID, last.id)
        store.delete(last.id)
        XCTAssertEqual(state.selectedID, first.id)
        state.query = "pinned"
        XCTAssertEqual(state.selectedID, pin.id)
    }

    func testPauseMenuTracksChangesFromSettingsAndLanguage() {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.language = .english
        let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        let subscription = AppDelegate.bindPauseMenuItem(item, to: settings)
        defer { subscription.cancel() }
        XCTAssertEqual(item.title, "Pause Recording")
        XCTAssertEqual(item.state, .off)
        settings.isPaused = true
        XCTAssertEqual(item.title, "Resume Recording")
        XCTAssertEqual(item.state, .on)
        settings.language = .simplifiedChinese
        XCTAssertEqual(item.title, "继续记录")
        settings.isPaused = false
        XCTAssertEqual(item.title, "暂停记录")
        XCTAssertEqual(item.state, .off)
    }
}

@MainActor
final class HistoryLimitTests: XCTestCase {
    func testChangingUnlimitedToLargerCapKeepsEveryEntryOnDisk() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.maximumItems = 0
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Cliplet-limit-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        let now = Date()
        let items = (0..<15_000).map { fixtureItem("Item \($0)", date: now.addingTimeInterval(-Double($0))) }
        repository.save(items) { _ in }
        try repository.flush()
        let store = ClipboardStore(settings: settings, repository: repository, maintenanceInterval: nil)
        var draft = HistoryLimitDraft(maximum: settings.maximumItems)
        draft.isUnlimited = false
        XCTAssertNil(draft.value)
        draft.text = "2"
        XCTAssertEqual(settings.maximumItems, 0)
        draft.text = "20000"
        XCTAssertEqual(draft.apply(to: settings, items: store.items), 0)
        XCTAssertEqual(settings.maximumItems, 20_000)
        store.applyRetentionPolicy()
        try store.flush()
        XCTAssertEqual(try HistoryRepository(directory: directory).load().map(\.id), items.map(\.id))
    }

    func testLowerCapOnlyPrunesAfterApprovingActualNumberOfUnpinnedRemovals() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let pin = fixtureItem("pin", pinned: true)
        let secondPin = fixtureItem("other pin", pinned: true)
        let repository = MemoryHistoryRepository(items: [pin, secondPin, fixtureItem("ordinary")])
        let store = ClipboardStore(settings: settings, repository: repository, maintenanceInterval: nil)
        let original = settings.maximumItems
        var draft = HistoryLimitDraft(maximum: original)
        for invalid in ["", "-1", "0", "abc", String(Int.max) + "0"] {
            draft.text = invalid
            XCTAssertNil(draft.value)
            XCTAssertEqual(draft.apply(to: settings, items: store.items), 0)
            XCTAssertEqual(settings.maximumItems, original)
        }
        draft.text = "1"
        XCTAssertEqual(draft.apply(to: settings, items: store.items), 1)
        XCTAssertEqual(settings.maximumItems, original)
        store.add(fixtureItem("copied while the prompt is open"))
        XCTAssertEqual(draft.apply(to: settings, items: store.items, confirmedRemovals: 1), 2)
        XCTAssertEqual(settings.maximumItems, original)
        XCTAssertEqual(draft.apply(to: settings, items: store.items, confirmedRemovals: 2), 0)
        try await waitUntil { store.items.count == 2 }
        XCTAssertEqual(Set(try repository.load().map(\.id)), [pin.id, secondPin.id])
        draft.isUnlimited = true
        XCTAssertEqual(draft.apply(to: settings, items: store.items), 0)
        XCTAssertEqual(settings.maximumItems, 0)
    }
}
