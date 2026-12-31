import AppKit
import XCTest
@testable import ClipletKit

@MainActor
final class HistoryRetentionTests: XCTestCase {
    func testClockCorrectionAtCapacityKeepsNewCopiesAcrossRestarts() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.maximumItems = 2
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Cliplet-clock-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let now = Date()
        let store = ClipboardStore(
            settings: settings, repository: HistoryRepository(directory: directory), now: { now },
            maintenanceInterval: nil)
        store.add(fixtureItem("first", date: now.addingTimeInterval(3400)))
        let second = store.add(fixtureItem("second", date: now.addingTimeInterval(3500)))
        let board = MemoryClipboard()
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: board,
            source: { ClipboardSource(bundleIdentifier: "test.editor", name: "Editor") }, now: { now })
        board.setString("after correction", forType: .string)
        monitor.poll()
        try store.flush()
        let reopened = ClipboardStore(
            settings: settings, repository: HistoryRepository(directory: directory), now: { now },
            maintenanceInterval: nil)
        XCTAssertEqual(reopened.items.compactMap(\.text), ["second", "after correction"])
        XCTAssertEqual(reopened.items.first?.id, second)
        XCTAssertEqual(reopened.items.last?.createdAt, now)
        reopened.add(fixtureItem("another copy", date: now))
        try reopened.flush()
        let saved = try HistoryRepository(directory: directory).load()
        XCTAssertEqual(saved.compactMap(\.text), ["another copy", "after correction"])
    }

    func testRecopyRefreshesEvictionOrderWithoutChangingIdentityOrDisplacingPins() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.maximumItems = 3
        let now = Date()
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        let pin = store.add(fixtureItem("pin", pinned: true))
        let old = store.add(fixtureItem("first"))
        store.add(fixtureItem("before correction", date: now.addingTimeInterval(3600)))
        XCTAssertEqual(store.add(fixtureItem("first", date: now)), old)
        let current = store.add(fixtureItem("latest", date: now))
        XCTAssertEqual(store.items.map(\.id), [pin, current, old])
    }

    func testExhaustedStoredCounterStillAcceptsNewCopies() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.maximumItems = 2
        var original = fixtureItem("old")
        original.captureOrder = .max
        let store = ClipboardStore(
            settings: settings, repository: MemoryHistoryRepository(items: [original]), maintenanceInterval: nil)
        let first = store.add(fixtureItem("one", date: original.createdAt))
        let second = store.add(fixtureItem("two", date: original.createdAt))
        XCTAssertEqual(store.items.map(\.id), [second, first])
    }

    func testCancellingRetentionDraftLeavesBothStoredSettingsAndHistoryIntact() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Cliplet-days-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(
            settings: settings, repository: HistoryRepository(directory: directory), maintenanceInterval: nil)
        store.add(fixtureItem("last week", date: Date().addingTimeInterval(-7 * 86_400)))
        store.add(fixtureItem("today"))
        try store.flush()
        var draft = HistoryLimitDraft(settings: settings)
        let original = settings.maximumItems
        draft.text = "50"
        draft.days = 1
        XCTAssertTrue(draft.hasChanges(from: settings))
        XCTAssertEqual(draft.apply(to: settings, items: store.items), 1)
        draft = HistoryLimitDraft(settings: settings)
        XCTAssertFalse(draft.hasChanges(from: settings))
        XCTAssertEqual(draft.days, 90)
        XCTAssertEqual(draft.value, original)
        store.applyRetentionPolicy()
        try store.flush()
        XCTAssertEqual(try HistoryRepository(directory: directory).load().compactMap(\.text), ["today", "last week"])
    }

    func testDaysAloneNeedApprovalEvenWithNoCountLimit() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.maximumItems = 0
        let date = Date().addingTimeInterval(-7 * 86_400)
        let pin = fixtureItem("pinned", date: date, pinned: true)
        let repository = MemoryHistoryRepository(items: [fixtureItem("last week", date: date), pin])
        let store = ClipboardStore(settings: settings, repository: repository, maintenanceInterval: nil)
        var draft = HistoryLimitDraft(settings: settings)
        draft.days = 1
        XCTAssertTrue(draft.hasChanges(from: settings))
        XCTAssertEqual(draft.apply(to: settings, items: store.items), 1)
        XCTAssertEqual(settings.retentionDays, 90)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(draft.apply(to: settings, items: store.items, confirmedRemovals: 1), 0)
        XCTAssertEqual(settings.retentionDays, 1)
        try await waitUntil { store.items.count == 1 }
        XCTAssertEqual(try repository.load().map(\.id), [pin.id])
    }

    func testCombinedRetentionRechecksTheFinalRemovalCountWhenCopiesArrive() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        let now = Date()
        store.add(fixtureItem("old", date: now.addingTimeInterval(-7 * 86_400)))
        store.add(fixtureItem("recent", date: now))
        let pin = store.add(fixtureItem("pin", pinned: true))
        var draft = HistoryLimitDraft(settings: settings)
        draft.days = 1
        draft.text = "2"
        XCTAssertEqual(draft.apply(to: settings, items: store.items), 1)
        let newest = store.add(fixtureItem("new", date: now))
        XCTAssertEqual(draft.apply(to: settings, items: store.items, confirmedRemovals: 1), 2)
        XCTAssertEqual(settings.retentionDays, 90)
        XCTAssertEqual(settings.maximumItems, 10_000)
        XCTAssertEqual(draft.apply(to: settings, items: store.items, confirmedRemovals: 2), 0)
        try await waitUntil { store.items.count == 2 }
        XCTAssertEqual(store.items.map(\.id), [pin, newest])
    }

    func testPinnedIndentationSurvivesCopyingAndReusingPlainVariant() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Cliplet-indent-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(
            settings: settings, repository: HistoryRepository(directory: directory), maintenanceInterval: nil)
        let board = MemoryClipboard()
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: board,
            source: { ClipboardSource(bundleIdentifier: "test.editor", name: "Editor") })
        let body = "    print(value)"
        board.setString(body, forType: .string)
        monitor.poll()
        let id = try XCTUnwrap(store.items.first?.id)
        store.togglePin(id)
        store.rename(id, to: "Python body")
        for _ in 0..<2 {
            board.setString("print(value)", forType: .string)
            monitor.poll()
        }
        try store.flush()
        let saved = try HistoryRepository(directory: directory).load()
        XCTAssertEqual(saved.count, 2)
        let pin = try XCTUnwrap(saved.first { $0.isPinned && $0.customName == "Python body" })
        XCTAssertEqual(pin.id, id)
        let target = MemoryClipboard()
        XCTAssertNotNil(PasteService(settings: settings, pasteboard: target).write(pin))
        XCTAssertEqual(target.string(forType: .string), body)
        XCTAssertEqual(saved.last?.text, "print(value)")
    }

    func testMultilineSearchNormalizesBothSidesWithoutEditingCopiedText() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let original = "Line one\r\nLine two"
        let store = ClipboardStore(
            settings: settings, repository: MemoryHistoryRepository(items: [fixtureItem(original)]),
            maintenanceInterval: nil)
        let state = ClipboardViewState(store: store)
        for query in [original, "line one\nline TWO", "one\r\nLine"] {
            state.query = query
            XCTAssertEqual(state.visibleItems.compactMap(\.text), [original])
        }
        state.filter = .image
        XCTAssertTrue(state.visibleItems.isEmpty)
    }

    func testSearchMatchesUnicodeAndAllMetadataWithoutReorderingResults() {
        var first = fixtureItem("Cafe\u{301}\r\n复制记录")
        first.customName = "Saved Project"
        first.sourceApplicationName = "Sample Editor"
        first.embeddedURLString = "https://example.test/Article"
        var second = fixtureItem("CAFÉ")
        second.urlString = "https://example.test/page"
        second.kind = .link
        var files = fixtureItem()
        files.kind = .file
        files.text = nil
        files.fileURLs = [URL(fileURLWithPath: "/tmp/one"), URL(fileURLWithPath: "/tmp/资料/Report.txt")]
        let items = [first, second, files]
        func matches(_ query: String, _ kind: ClipboardKind? = nil) -> [UUID] {
            HistoryPolicy.matching(items, query: query, kind: kind).map(\.id)
        }
        XCTAssertEqual(matches(" CAFÉ "), [first.id, second.id])
        XCTAssertEqual(matches("cafe"), [])
        XCTAssertEqual(matches("fé\n复制"), [first.id])
        XCTAssertEqual(matches("记录"), [first.id])
        XCTAssertEqual(matches("sample EDITOR"), [first.id])
        XCTAssertEqual(matches("PROJECT"), [first.id])
        XCTAssertEqual(matches("example.test"), [first.id, second.id])
        XCTAssertEqual(matches("example.test", .link), [second.id])
        XCTAssertEqual(matches("资料/report"), [files.id])
        XCTAssertEqual(matches("  \r\n", .file), [files.id])
        XCTAssertEqual(matches(""), items.map(\.id))
    }

    func testLargeSearchKeepsEveryMatchingEntryInHistoryOrderAcrossUnevenPartitions() {
        let original = fixtureItem()
        let items = (0..<8_013).map { index in
            var item = original
            item.id = UUID()
            item.kind = index.isMultiple(of: 3) ? .link : .text
            item.text = index.isMultiple(of: 2) ? "搜索\r\nMatch \(index)" : "skip"
            return item
        }
        let expected = stride(from: 0, to: items.count, by: 6).map { items[$0].id }
        let results = HistoryPolicy.matching(items, query: "搜索\nmatch", kind: .link)
        XCTAssertEqual(results.map(\.id), expected)
        XCTAssertEqual(HistoryPolicy.matching(items, query: "test", kind: nil).map(\.id), items.map(\.id))
        XCTAssertTrue(HistoryPolicy.matching(items, query: "missing", kind: nil).isEmpty)
    }
}
