import AppKit
import Carbon
import XCTest
@testable import ClipletKit

@MainActor
final class PanelInteractionTests: XCTestCase {
    func testWriteFailureKeepsCurrentSelectionUntilUserMovesOrReopensPanel() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        store.add(fixtureItem("one"))
        store.add(fixtureItem("two"))
        let state = ClipboardViewState(store: store)
        let original = state.selectedID
        state.toggleActions()
        state.noteWriteFailure()
        XCTAssertTrue(state.writeFailed)
        XCTAssertFalse(state.showActions)
        XCTAssertEqual(state.selectedID, original)
        state.select(offset: 1)
        XCTAssertNotEqual(state.selectedID, original)
        XCTAssertFalse(state.writeFailed)
        state.noteWriteFailure()
        state.notePanelPresented()
        XCTAssertFalse(state.writeFailed)
    }

    func testAnEmptyTypeFilterShowsNoResultsEvenWithoutKeywords() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        store.add(fixtureItem())
        let state = ClipboardViewState(store: store)
        state.query = "  \r\n"
        XCTAssertFalse(state.hasActiveSearch)
        state.filter = .image
        XCTAssertTrue(state.hasActiveSearch)
        XCTAssertTrue(state.visibleItems.isEmpty)
        state.filter = nil
        state.query = "missing"
        XCTAssertTrue(state.hasActiveSearch)
    }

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
            key(kVK_Return, "\r", flags: .shift), key(kVK_ANSI_P, "p", flags: [.command, .shift]),
            key(kVK_UpArrow, "\u{F700}"), key(kVK_DownArrow, "\u{F701}"), key(kVK_Escape, "\u{1B}"),
        ]
        for event in keys {
            XCTAssertEqual(PanelKeyCommand.resolve(event, responder: editor, showingActions: false), .passThrough)
        }
        editor.unmarkText()
        XCTAssertEqual(PanelKeyCommand.resolve(enter, responder: editor, showingActions: false), .perform(.paste))
    }

    func testReturnShortcutsRequireExactModifiersAndDoNotRepeatOrBypassActions() throws {
        let shortcuts: [(NSEvent.ModifierFlags, PasteAction)] = [([], .paste), (.shift, .plainText), (.command, .copy)]
        for code in [kVK_Return, kVK_ANSI_KeypadEnter] {
            for (flags, action) in shortcuts {
                let event = try key(code, "\r", flags: flags.union([.capsLock, .numericPad]))
                XCTAssertEqual(PanelKeyCommand.resolve(event, responder: nil, showingActions: false), .perform(action))
                XCTAssertEqual(PanelKeyCommand.resolve(event, responder: nil, showingActions: true), .passThrough)
                let held = try key(code, "\r", flags: flags, repeatKey: true)
                for menu in [true, false] {
                    XCTAssertEqual(PanelKeyCommand.resolve(held, responder: nil, showingActions: menu), .ignore)
                }
            }
            for extra in [NSEvent.ModifierFlags.command, .option, .control, .function] {
                let event = try key(code, "\r", flags: [.shift, extra])
                XCTAssertEqual(PanelKeyCommand.resolve(event, responder: nil, showingActions: false), .passThrough)
            }
        }
    }

    func testContinuousPasteShortcutIsDistinctFromTheFilterAndNeverRepeats() throws {
        let filter = try key(kVK_ANSI_P, "p", flags: .command)
        XCTAssertEqual(PanelKeyCommand.resolve(filter, responder: nil, showingActions: false), .filter)
        let toggle = try key(kVK_ANSI_P, "P", flags: [.command, .shift])
        XCTAssertEqual(PanelKeyCommand.resolve(toggle, responder: nil, showingActions: false), .toggleContinuousPaste)
        let held = try key(kVK_ANSI_P, "P", flags: [.command, .shift], repeatKey: true)
        XCTAssertEqual(PanelKeyCommand.resolve(held, responder: nil, showingActions: false), .ignore)
    }

    func testContinuousPasteKeepsSelectionThroughWritesAndFocusChangesUntilExplicitClose() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let records = [fixtureItem("sample one"), fixtureItem("sample two"), fixtureItem("hidden")]
        let store = ClipboardStore(
            settings: settings, repository: MemoryHistoryRepository(items: records), maintenanceInterval: nil)
        let state = ClipboardViewState(store: store)
        XCTAssertTrue(state.requestDismissal(.didWrite))
        XCTAssertTrue(state.requestDismissal(.lostFocus))
        state.continuousPaste = true
        state.filter = .text
        state.query = "sample"
        state.select(offset: 1)
        let selected = state.selectedID
        state.toggleActions()
        XCTAssertTrue(state.showActions)
        XCTAssertFalse(state.requestDismissal(.lostFocus))
        XCTAssertFalse(state.showActions)
        state.noteWriteFailure()
        XCTAssertTrue(state.writeFailed)
        XCTAssertFalse(state.requestDismissal(.didWrite))
        XCTAssertFalse(state.writeFailed)
        XCTAssertFalse(state.requestDismissal(.lostFocus))
        XCTAssertEqual(state.selectedID, selected)
        XCTAssertEqual(state.query, "sample")
        XCTAssertEqual(state.filter, .text)
        state.select(offset: -1)
        XCTAssertNotEqual(state.selectedID, selected)
        XCTAssertFalse(state.requestDismissal(.didWrite))
        XCTAssertTrue(state.requestDismissal(.close))
        XCTAssertFalse(state.continuousPaste)
        state.notePanelPresented()
        XCTAssertTrue(state.requestDismissal(.didWrite))
    }

    func testPlainTextActionOnlyAppearsForTextualItemsAndFollowsAutomaticPaste() {
        for kind in ClipboardKind.allCases {
            var item = fixtureItem("Text, file metadata or recognized text")
            item.kind = kind
            let isText = kind != .file && kind != .image
            XCTAssertEqual(
                PasteAction.available(for: item, automatic: true),
                isText ? [.paste, .plainText, .copy] : [.paste, .copy])
            XCTAssertEqual(
                PasteAction.available(for: item, automatic: false),
                isText ? [.copy, .plainText] : [.copy])
        }
        var missing = fixtureItem()
        missing.text = nil
        XCTAssertFalse(missing.supportsPlainText)
    }

    func testHeldDeletePinAndReturnCannotActOnAnotherItemAfterMenuDismissal() throws {
        let delete = try key(kVK_ANSI_X, "x", flags: .control)
        XCTAssertEqual(PanelKeyCommand.resolve(delete, responder: nil, showingActions: false), .delete)
        XCTAssertEqual(PanelKeyCommand.resolve(delete, responder: nil, showingActions: true), .passThrough)
        let pin = try key(kVK_ANSI_Period, ".", flags: .command)
        XCTAssertEqual(PanelKeyCommand.resolve(pin, responder: nil, showingActions: false), .pin)
        XCTAssertEqual(PanelKeyCommand.resolve(pin, responder: nil, showingActions: true), .passThrough)
        let repeatedDelete = try key(kVK_ANSI_X, "x", flags: .control, repeatKey: true)
        let repeatedPin = try key(kVK_ANSI_Period, ".", flags: .command, repeatKey: true)
        let repeatedReturn = try key(kVK_Return, "\r", repeatKey: true)
        for showingActions in [true, false] {
            for event in [repeatedDelete, repeatedPin, repeatedReturn] {
                XCTAssertEqual(PanelKeyCommand.resolve(event, responder: nil, showingActions: showingActions), .ignore)
            }
        }
        let down = try key(kVK_DownArrow, "\u{F701}", repeatKey: true)
        XCTAssertEqual(PanelKeyCommand.resolve(down, responder: nil, showingActions: false), .move(1))
        XCTAssertEqual(PanelKeyCommand.resolve(down, responder: nil, showingActions: true), .passThrough)
    }

    func testUnpinningExpiredEntryRequiresConfirmationAndHeldShortcutSparesNextPin() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.retentionDays = 1
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Cliplet-pin-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(
            settings: settings, repository: HistoryRepository(directory: directory), maintenanceInterval: nil)
        let now = Date()
        let first = store.add(fixtureItem("first", date: now.addingTimeInterval(-260_000), pinned: true))
        let second = store.add(fixtureItem("second", date: now.addingTimeInterval(-290_000), pinned: true))
        let state = ClipboardViewState(store: store)
        XCTAssertEqual(state.selectedID, first)
        XCTAssertFalse(store.togglePin(first))
        try store.flush()
        XCTAssertEqual(
            try HistoryRepository(directory: directory).load().filter(\.isPinned).map(\.id), [first, second])

        XCTAssertTrue(store.togglePin(first, confirmRemoval: true))
        XCTAssertEqual(state.selectedID, second)
        let held = try key(kVK_ANSI_Period, ".", flags: .command, repeatKey: true)
        XCTAssertEqual(PanelKeyCommand.resolve(held, responder: nil, showingActions: false), .ignore)
        try store.flush()
        let saved = try HistoryRepository(directory: directory).load()
        XCTAssertEqual(saved.map(\.id), [second])
        XCTAssertTrue(try XCTUnwrap(saved.first).isPinned)
    }

    func testUnpinAtCapacityRechecksRetentionAndStaleConfirmationCannotRepin() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.maximumItems = 1
        let first = fixtureItem("first", pinned: true)
        let second = fixtureItem("second", pinned: true)
        let store = ClipboardStore(
            settings: settings, repository: MemoryHistoryRepository(items: [first, second]), maintenanceInterval: nil)
        XCTAssertFalse(store.togglePin(first.id))
        XCTAssertTrue(store.items.allSatisfy(\.isPinned))
        store.delete(second.id)
        XCTAssertTrue(store.togglePin(first.id, confirmRemoval: true))
        XCTAssertFalse(try XCTUnwrap(store.items.first).isPinned)
        XCTAssertTrue(store.togglePin(first.id, confirmRemoval: true))
        XCTAssertFalse(try XCTUnwrap(store.items.first).isPinned)
    }

    func testActionMenuClosesWhenItsTargetExpiresAndRejectsStaleInvocations() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.retentionDays = 1
        var now = Date()
        let cutoff = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -1, to: now))
        let original = fixtureItem("expires soon", date: cutoff.addingTimeInterval(10))
        let other = fixtureItem("other", pinned: true)
        let store = ClipboardStore(
            settings: settings, repository: MemoryHistoryRepository(items: [original, other]),
            now: { now }, maintenanceInterval: nil)
        let state = ClipboardViewState(store: store)
        state.selectedID = original.id
        state.toggleActions()
        let oldMenu = state.actionPresentationID
        store.rename(other.id, to: "renamed")
        XCTAssertTrue(state.showActions)
        now = now.addingTimeInterval(60)
        store.applyRetentionPolicy()
        XCTAssertEqual(state.selectedID, other.id)
        XCTAssertFalse(state.showActions)
        XCTAssertFalse(state.consumeAction(for: original.id, presentation: oldMenu))

        state.toggleActions()
        let menu = state.actionPresentationID
        XCTAssertFalse(state.consumeAction(for: original.id, presentation: menu))
        XCTAssertFalse(state.consumeAction(for: other.id, presentation: oldMenu))
        XCTAssertTrue(state.consumeAction(for: other.id, presentation: menu))
        XCTAssertFalse(state.consumeAction(for: other.id, presentation: menu))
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

    func testRecordingIsScopedToOneWindowAndStopsOnFocusLoss() async throws {
        // Simulate key status without putting either window on screen or changing the active app.
        final class TestWindow: NSWindow {
            var focused = false
            override var isKeyWindow: Bool { focused }
            override func sendEvent(_ event: NSEvent) {}
        }
        let app = NSApplication.shared
        func window() -> TestWindow {
            let window = TestWindow(
                contentRect: NSRect(x: -5000, y: -5000, width: 40, height: 20), styleMask: .borderless,
                backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            return window
        }
        func commandA(in window: TestWindow) throws -> NSEvent {
            let event = try XCTUnwrap(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: "a", charactersIgnoringModifiers: "a",
                    isARepeat: false, keyCode: UInt16(kVK_ANSI_A)))
            XCTAssertTrue(event.window === window)
            return event
        }
        let settings = window()
        let panel = window()
        let recorder = ShortcutRecorderController()
        defer {
            recorder.stop()
            settings.focused = false
            settings.close()
            panel.close()
        }
        var captured: [String] = []
        func start() { recorder.toggle(in: settings) { captured.append($0.displayString) } }
        start()
        XCTAssertFalse(recorder.isRecording)
        settings.focused = true
        start()
        XCTAssertTrue(recorder.isRecording)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: panel)
        app.sendEvent(try commandA(in: panel))
        XCTAssertTrue(recorder.isRecording)
        XCTAssertTrue(captured.isEmpty)
        settings.focused = false
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: settings)
        XCTAssertFalse(recorder.isRecording)
        app.sendEvent(try commandA(in: panel))
        XCTAssertTrue(captured.isEmpty)

        settings.focused = true
        start()
        NotificationCenter.default.post(name: NSApplication.didResignActiveNotification, object: app)
        XCTAssertFalse(recorder.isRecording)
        start()
        app.sendEvent(try commandA(in: settings))
        XCTAssertEqual(captured, ["⌘A"])
        XCTAssertFalse(recorder.isRecording)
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
        var draft = HistoryLimitDraft(settings: settings)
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
        var draft = HistoryLimitDraft(settings: settings)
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
