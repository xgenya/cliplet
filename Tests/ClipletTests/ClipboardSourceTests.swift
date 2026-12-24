import AppKit
import XCTest
@testable import ClipletKit

final class ClipboardSourceTests: XCTestCase {
    @MainActor
    func testExclusionsIgnoreCaseAndRemovingOneSkipsUnpolledContent() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.excludedBundleIDsText = "test.Private"
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        let board = MemoryClipboard()
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: board,
            source: { ClipboardSource(bundleIdentifier: "test.private", name: "Private") })
        board.beforeRead = { _, _ in XCTFail("Read a copy made while excluded") }
        board.setString("excluded", forType: .string)
        monitor.poll()
        board.setString("pending", forType: .string)
        settings.excludedBundleIDsText = ""
        monitor.poll()
        XCTAssertTrue(store.items.isEmpty)
        board.beforeRead = nil
        board.setString("after removal", forType: .string)
        monitor.poll()
        XCTAssertEqual(store.items.compactMap(\.text), ["after removal"])
    }

    @MainActor
    func testEditingAnUnrelatedExclusionKeepsAnAllowedCopy() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        let board = MemoryClipboard()
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: board,
            source: { ClipboardSource(bundleIdentifier: "test.allowed", name: "Editor") })
        board.setString("pending copy", forType: .string)
        settings.excludedBundleIDsText = "test.other"
        monitor.poll()
        XCTAssertEqual(store.items.compactMap(\.text), ["pending copy"])
    }

    @MainActor
    func testPollImmediatelyBeforePanelActivationKeepsCopyAndSkipsPanelChanges() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = MemoryClipboard()
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        let editor = ClipboardSource(bundleIdentifier: "test.editor", name: "Editor")
        var app = editor
        let monitor = ClipboardMonitor(store: store, settings: settings, pasteboard: board, source: { app })
        board.setString("just copied", forType: .string)
        monitor.poll()
        app = ClipboardSource(bundleIdentifier: Bundle.main.bundleIdentifier, name: "Cliplet")
        monitor.poll(activating: app)
        board.setString("panel change", forType: .string)
        app = editor
        monitor.poll(activating: app)
        monitor.poll()
        XCTAssertEqual(store.items.compactMap(\.text), ["just copied"])
        XCTAssertEqual(store.items.first?.sourceBundleIdentifier, editor.bundleIdentifier)
    }

    @MainActor
    func testSwitchingOutOfExcludedOrUnknownAppSkipsPendingCopyWithoutReadingIt() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.excludedBundleIDsText = "test.private"
        for previousID in ["test.private", nil] {
            let store = ClipboardStore(
                settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
            let board = MemoryClipboard()
            var app = ClipboardSource(bundleIdentifier: previousID, name: nil)
            let monitor = ClipboardMonitor(store: store, settings: settings, pasteboard: board, source: { app })
            board.setString("before switch", forType: .string)
            board.beforeRead = { _, _ in XCTFail("Ambiguous copy was read") }
            app = ClipboardSource(bundleIdentifier: "test.allowed", name: "Allowed")
            monitor.poll(activating: app)
            monitor.poll()
            XCTAssertTrue(store.items.isEmpty)
            board.beforeRead = nil
            board.setString("after switch", forType: .string)
            monitor.poll()
            XCTAssertEqual(store.items.compactMap(\.text), ["after switch"])
        }
    }

    @MainActor
    func testActivationCapturesOutgoingCopyAndSkipsUnobservedSwitches() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = MemoryClipboard()
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        var app = ClipboardSource(bundleIdentifier: "test.first", name: "First")
        let monitor = ClipboardMonitor(store: store, settings: settings, pasteboard: board, source: { app })
        board.setString("before activation", forType: .string)
        app = ClipboardSource(bundleIdentifier: "test.second", name: "Second")
        monitor.poll(activating: app)
        monitor.poll()
        XCTAssertEqual(store.items.first?.sourceBundleIdentifier, "test.first")
        board.setString("uncertain", forType: .string)
        app = ClipboardSource(bundleIdentifier: "test.third", name: "Third")
        monitor.poll()
        monitor.poll()
        XCTAssertEqual(store.items.compactMap(\.text), ["before activation"])
    }

    @MainActor
    func testFocusChangeDuringReadDiscardsSnapshot() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = MemoryClipboard()
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        var app = ClipboardSource(bundleIdentifier: "test.allowed", name: "Allowed")
        let monitor = ClipboardMonitor(store: store, settings: settings, pasteboard: board, source: { app })
        board.setString("uncertain", forType: .string)
        board.beforeRead = { _, _ in app = ClipboardSource(bundleIdentifier: "test.other", name: "Other") }
        monitor.poll()
        XCTAssertTrue(store.items.isEmpty)
    }
}
