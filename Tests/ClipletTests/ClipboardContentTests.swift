import AppKit
import XCTest
@testable import ClipletKit

@MainActor
final class ClipboardContentTests: XCTestCase {
    func testDifferentDestinationsDoNotReplacePinnedHTMLButStyleChangesDo() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        let source = MemoryClipboard()
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: source,
            source: { ClipboardSource(bundleIdentifier: "test.editor", name: "Editor") })
        let first = #"<a href="https://example.test/one">Open</a>"#
        let second = #"<a href="https://example.test/two">Open</a>"#
        let restyled = #"<a href="https://example.test/one"><b>Open</b></a>"#
        source.setString(first, forType: .html)
        monitor.poll()
        let id = try XCTUnwrap(store.items.first?.id)
        store.togglePin(id)
        store.rename(id, to: "First document")
        source.setString(second, forType: .html)
        monitor.poll()
        let pin = try XCTUnwrap(store.items.first { $0.isPinned })
        XCTAssertEqual(pin.id, id)
        XCTAssertEqual(pin.customName, "First document")
        let target = MemoryClipboard()
        XCTAssertNotNil(PasteService(settings: settings, pasteboard: target).write(pin))
        XCTAssertEqual(target.string(forType: .html), first)

        source.setString(restyled, forType: .html)
        monitor.poll()
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items.first { $0.id == id }?.htmlData, Data(restyled.utf8))
    }

    func testRTFLinksWithDifferentTargetsHaveDifferentIdentities() throws {
        func rtf(_ destination: String) throws -> Data {
            let label = NSAttributedString(string: "Open", attributes: [.link: try XCTUnwrap(URL(string: destination))])
            return try label.data(
                from: NSRange(location: 0, length: label.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        }
        let first = try rtf("https://example.test/one")
        let second = try rtf("https://example.test/two")
        XCTAssertNotEqual(
            ClipboardRichText(rtf: first, html: nil).contentHash("Open", url: nil),
            ClipboardRichText(rtf: second, html: nil).contentHash("Open", url: nil))
    }

    func testTitleAndDestinationSurviveStorageSearchAndWriteBack() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Cliplet-URL-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = ClipboardStore(
            settings: settings, repository: HistoryRepository(directory: directory), maintenanceInterval: nil)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let access = SystemClipboard(pasteboard: board)
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: access,
            source: { ClipboardSource(bundleIdentifier: "test.editor", name: "Editor") })
        let addresses = ["https://example.test/one", "https://example.test/two"]
        for url in addresses {
            XCTAssertNotNil(access.writeText("Document", rtf: nil, html: nil, url: url))
            monitor.poll()
        }
        try store.flush()
        let loaded = try HistoryRepository(directory: directory).load()
        XCTAssertEqual(loaded.count, 2)
        let item = try XCTUnwrap(HistoryPolicy.matching(loaded, query: "/one", kind: .link).first)
        XCTAssertEqual(item.linkURL?.absoluteString, addresses[0])
        let paste = PasteService(settings: settings, pasteboard: access)
        XCTAssertNotNil(paste.write(item))
        XCTAssertEqual(board.string(forType: .URL), addresses[0])
        XCTAssertEqual(board.string(forType: .string), "Document")
        XCTAssertNotNil(paste.write(item, plainText: true))
        XCTAssertEqual(board.string(forType: .string), "Document")
        XCTAssertNil(board.string(forType: .URL))
    }

    func testWebAddressClassificationAgreesWithFilterAndDuplicateDetection() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.maximumItems = 2
        let address = "https://example.test/?contact=user@example.test"
        var pin = fixtureItem(address, pinned: true)
        pin.kind = .email
        pin.customName = "Saved site"
        let other = fixtureItem("other")
        let store = ClipboardStore(
            settings: settings, repository: MemoryHistoryRepository(items: [pin, other]), maintenanceInterval: nil)
        let state = ClipboardViewState(store: store)
        state.filter = .link
        XCTAssertEqual(state.visibleItems.map(\.id), [pin.id])
        var again = fixtureItem(address)
        again.kind = address.detectedClipboardKind
        XCTAssertEqual(store.add(again), pin.id)
        XCTAssertEqual(store.items.map(\.id), [pin.id, other.id])
        XCTAssertEqual(store.items.first?.customName, pin.customName)
        XCTAssertEqual(store.items.first?.isPinned, true)
    }

    func testInvalidImageIsRejectedBeforeReplacingSystemClipboard() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        XCTAssertTrue(board.setString("previous entry", forType: .string))
        let version = board.changeCount
        let paste = PasteService(settings: settings, pasteboard: SystemClipboard(pasteboard: board))
        let png = fixtureImage()
        XCTAssertNil(paste.write(fixtureItem(image: Data(png.prefix(24)))))
        XCTAssertEqual(board.changeCount, version)
        XCTAssertEqual(board.string(forType: .string), "previous entry")
        XCTAssertNotNil(paste.write(fixtureItem(image: png)))
        let bytes = try XCTUnwrap(board.data(forType: .tiff))
        XCTAssertTrue(NSImage(data: bytes)?.isValid == true)
    }
}
