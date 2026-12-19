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
