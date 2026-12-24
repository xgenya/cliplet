import AppKit
import XCTest
@testable import ClipletKit

@MainActor
final class ClipboardRichTextTests: XCTestCase {
    private func withClipboard(
        _ body: (NSPasteboard, ClipboardMonitor, ClipboardStore, PasteService, HistoryRepository) throws -> Void
    ) throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Cliplet-links-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = HistoryRepository(directory: directory)
        let store = ClipboardStore(settings: settings, repository: repository, maintenanceInterval: nil)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let access = SystemClipboard(pasteboard: board)
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: access,
            source: { ClipboardSource(bundleIdentifier: "test.editor", name: "Editor") })
        try body(board, monitor, store, PasteService(settings: settings, pasteboard: access), repository)
        try store.flush()
    }

    func testNotesAfterURLsStayTextAndExplicitURLsTakePrecedence() async throws {
        try withClipboard { board, monitor, store, _, _ in
            let address = "https://example.test/path"
            for separator in ["\n", "\r\n", " ", "\t", "\u{0001}", "\u{2028}"] {
                let note = address + separator + "note"
                board.clearContents()
                XCTAssertTrue(board.setString(note, forType: .string))
                monitor.poll()
                let item = try XCTUnwrap(store.items.first { $0.text == note })
                XCTAssertEqual(item.kind, .text)
                XCTAssertNil(item.linkURL)
            }
            let explicit = address + "%20escaped"
            board.clearContents()
            XCTAssertTrue(board.setString(address + "\nnotes", forType: .string))
            XCTAssertTrue(board.setString(explicit, forType: .URL))
            monitor.poll()
            let item = try XCTUnwrap(store.items.first { $0.kind == .link })
            XCTAssertEqual(item.linkURL?.absoluteString, explicit)
            XCTAssertEqual(item.text, address + "\nnotes")
        }
    }

    func testTwoIndependentURLsCannotBeOpenedAsOneLink() async throws {
        try withClipboard { board, monitor, store, _, _ in
            let one = try XCTUnwrap(URL(string: "https://one.test/first"))
            let two = try XCTUnwrap(URL(string: "https://two.test/second"))
            board.clearContents()
            XCTAssertTrue(board.writeObjects([one as NSURL, two as NSURL]))
            monitor.poll()
            let item = try XCTUnwrap(store.items.first)
            XCTAssertEqual(item.text, one.absoluteString + "\n" + two.absoluteString)
            XCTAssertEqual(item.kind, .text)
            XCTAssertNil(item.linkURL)
        }
    }

    func testHTMLFallbackSeparatesBlocksAndKeepsExplicitLineBreaks() async throws {
        try withClipboard { board, monitor, store, paste, _ in
            let html = "<ol><li>first</li><li>sec<b>ond</b></li></ol><p>third<br><br>fourth</p><p>last</p>"
            board.clearContents()
            XCTAssertTrue(board.setData(Data(html.utf8), forType: .html))
            monitor.poll()
            let item = try XCTUnwrap(store.items.first)
            XCTAssertTrue(paste.write(item, plainText: true))
            XCTAssertEqual(board.string(forType: .string), "first\nsecond\nthird\n\nfourth\nlast")
            XCTAssertNil(board.data(forType: .html))
            XCTAssertTrue(paste.write(item))
            XCTAssertEqual(board.data(forType: .html), Data(html.utf8))
        }
    }

    private func assertSeparateLinks(_ first: String, _ next: String) throws {
        try withClipboard { board, monitor, store, paste, repository in
            board.clearContents()
            XCTAssertTrue(board.setData(Data(first.utf8), forType: .html))
            monitor.poll()
            let id = try XCTUnwrap(store.items.first?.id)
            store.togglePin(id)
            store.rename(id, to: "Saved")
            board.clearContents()
            XCTAssertTrue(board.setData(Data(next.utf8), forType: .html))
            monitor.poll()
            try store.flush()
            let saved = try repository.load()
            XCTAssertEqual(saved.count, 2)
            XCTAssertEqual(saved.first?.text, saved.last?.text)
            let pin = try XCTUnwrap(saved.first { $0.id == id && $0.isPinned })
            XCTAssertEqual(pin.customName, "Saved")
            XCTAssertTrue(paste.write(pin))
            XCTAssertEqual(board.data(forType: .html), Data(first.utf8))
        }
    }

    func testRepeatedDestinationsDoNotHideAChangedLink() async throws {
        let prefix = #"<a href="https://one.test/">A</a> <a href="https://two.test/">B</a> "#
        try assertSeparateLinks(
            prefix + #"<a href="https://one.test/">Pick</a>"#, prefix + #"<a href="https://two.test/">Pick</a>"#)
    }

    func testMovingTheSameLinkToADifferentOccurrencePreservesBothCopies() async throws {
        try assertSeparateLinks(
            #"<a href="https://example.test/">Open</a> and Open"#,
            #"Open and <a href="https://example.test/">Open</a>"#)
    }

    func testRelativeLinksUseTheirDocumentBase() async throws {
        let first = #"<head><base href="https://one.test/"></head><body><a href="page">Open</a></body>"#
        try assertSeparateLinks(first, first.replacingOccurrences(of: "one.test", with: "two.test"))
        let parsed = ClipboardRichText(rtf: nil, html: Data(first.utf8))
        XCTAssertEqual(parsed.embeddedWebAddress(for: "Open"), "https://one.test/page")
    }

    func testSingleEmbeddedLinkCanBeFoundAndPreviewedAfterReloadWithoutChangingPasteFormats() async throws {
        try withClipboard { board, monitor, store, paste, repository in
            for path in ["one", "two"] {
                board.clearContents()
                let html = #"<a href="https://example.test/\#(path)">Open</a>"#
                XCTAssertTrue(board.setData(Data(html.utf8), forType: .html))
                monitor.poll()
            }
            try store.flush()
            let loaded = try repository.load()
            XCTAssertEqual(loaded.count, 2)
            let address = "https://example.test/one"
            let results = HistoryPolicy.matching(loaded, query: address, kind: nil)
            XCTAssertEqual(results.count, 1)
            let item = try XCTUnwrap(results.first)
            XCTAssertNil(item.htmlData)
            XCTAssertEqual(item.text, "Open")
            XCTAssertEqual(item.detail, "Open\n\n" + address)
            XCTAssertTrue(paste.write(item))
            XCTAssertEqual(board.string(forType: .string), "Open")
            XCTAssertNotNil(board.data(forType: .html))
            XCTAssertNil(board.string(forType: .URL))
        }
    }

    func testBlockAnchorsAndIndentedRepresentationsCoverTheSameTitle() {
        let address = "https://one.test/"
        let rtf = Data(#"{\rtf1\ansi   {\field{\*\fldinst HYPERLINK "https://one.test/"}{\fldrslt Open}}  }"#.utf8)
        let expected = ClipboardRichText(rtf: nil, html: nil).contentHash("Open", url: address)
        for source in [
            #"<a href="https://one.test/"><p>Open</p></a>"#,
            #"<div><br><a href="https://one.test/">Open</a><br></div>"#,
            "<p>\r\n  <a href=\"https://one.test/\"><b>Open</b></a>\r\n</p>",
        ] {
            let parsed = ClipboardRichText(rtf: rtf, html: Data(source.utf8))
            XCTAssertEqual(parsed.htmlText, "Open")
            XCTAssertEqual(parsed.rtfText?.normalizedForClipboard, "Open")
            XCTAssertEqual(parsed.embeddedWebAddress(for: "Open"), address)
            XCTAssertEqual(parsed.contentHash("Open", url: nil), expected)
        }
    }

    func testCRLFInRTFDoesNotShiftFollowingLinksRelativeToHTML() {
        let field = #"{\field{\*\fldinst HYPERLINK "https://one.test/"}{\fldrslt Open}}"#
        let rtf = Data((#"{\rtf1\ansi  Intro\u13?\u10?"# + field + "  }").utf8)
        let html = Data(#"<p>Intro</p><p><a href="https://one.test/">Open</a></p>"#.utf8)
        let combined = ClipboardRichText(rtf: rtf, html: html)
        let normalized = "Intro\nOpen"
        XCTAssertEqual(combined.rtfText?.normalizedForClipboard, normalized)
        XCTAssertEqual(combined.htmlText, normalized)
        let expected = ClipboardRichText(rtf: nil, html: html).contentHash(normalized, url: nil)
        XCTAssertEqual(combined.contentHash(normalized, url: nil), expected)
        XCTAssertEqual(ClipboardRichText(rtf: rtf, html: nil).contentHash(normalized, url: nil), expected)
    }

    func testRTFAndHTMLUseTheSameUTF16RangesAndOnlyDeduplicateEquivalentRepresentations() throws {
        let label = "🔗 Open"
        let address = "https://example.test/one"
        let target = try XCTUnwrap(URL(string: address))
        func rtf(_ range: NSRange) throws -> Data {
            let value = NSMutableAttributedString(string: label)
            value.addAttribute(.link, value: target, range: range)
            return try value.data(
                from: NSRange(location: 0, length: value.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        }
        let partial = try rtf((label as NSString).range(of: "Open"))
        let full = try rtf(NSRange(location: 0, length: label.utf16.count))
        let html = Data(#"🔗 <a href="https://example.test/one">Open</a>"#.utf8)
        let rich = ClipboardRichText(rtf: nil, html: html)
        let identity = rich.contentHash(label, url: nil)
        XCTAssertNil(rich.embeddedWebAddress(for: label))
        XCTAssertEqual(identity, ClipboardRichText(rtf: partial, html: html).contentHash(label, url: nil))
        XCTAssertEqual(identity, ClipboardRichText(rtf: partial, html: nil).contentHash(label, url: nil))
        XCTAssertNotEqual(identity, ClipboardRichText(rtf: full, html: html).contentHash(label, url: nil))
        XCTAssertNotEqual(identity, ClipboardRichText(rtf: full, html: nil).contentHash(label, url: nil))
        let whole = ClipboardRichText(rtf: full, html: nil)
        XCTAssertEqual(whole.embeddedWebAddress(for: label), address)
        XCTAssertEqual(whole.contentHash(label, url: nil), whole.contentHash(label, url: address))
        XCTAssertEqual(
            whole.contentHash(label, url: nil), ClipboardRichText(rtf: nil, html: nil).contentHash(label, url: address))
    }
}
