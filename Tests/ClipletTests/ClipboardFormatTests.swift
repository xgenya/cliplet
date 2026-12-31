import AppKit
import Vision
import XCTest
@testable import ClipletKit

private actor DeferredImageRecognizer: ImageRecognizing {
    private(set) var inputs: [Data] = []
    private var first: CheckedContinuation<Void, Never>?

    func recognize(_ data: Data) async throws -> String? {
        inputs.append(data)
        if inputs.count == 1 { await withCheckedContinuation { first = $0 } }
        return "done"
    }

    func finishFirst() {
        first?.resume()
        first = nil
    }
}

final class ClipboardFormatTests: XCTestCase {
    func testRecognitionSupportsChineseAndEnglishWithoutRemovingRepeatedLines() {
        let request = ImageRecognitionService.textRequest()
        XCTAssertEqual(request.recognitionLevel, .accurate)
        XCTAssertTrue(request.recognitionLanguages.contains("zh-Hans"))
        XCTAssertTrue(request.recognitionLanguages.contains("en-US"))
        XCTAssertEqual(
            ImageRecognitionService.recognizedText(
                lines: ["剪贴板", "September", "September"], codes: ["剪贴板", "code", "code"]),
            "剪贴板\nSeptember\nSeptember\ncode")
        XCTAssertNil(ImageRecognitionService.recognizedText(lines: [], codes: []))
    }

    @MainActor
    func testEmptyTextRepresentationsDoNotHideURLOrRichText() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = MemoryClipboard()
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: board,
            source: { ClipboardSource(bundleIdentifier: "test.source", name: "Test") })
        let link = "https://example.test/page"
        board.setString("", forType: .string)
        board.setString(link, forType: .URL)
        monitor.poll()
        XCTAssertEqual(store.items.first?.text, link)
        XCTAssertEqual(store.items.first?.urlString, link)
        board.clear()
        board.setString(" \n ", forType: .string)
        board.setString(" ", forType: .URL)
        board.setString(#"{\rtf1\ansi Rich}"#, forType: .rtf)
        monitor.poll()
        XCTAssertTrue(store.items.contains { $0.text == "Rich" && $0.urlString == nil })
        board.clear()
        board.setString("\t", forType: .string)
        board.setString(#"{\rtf1\ansi   }"#, forType: .rtf)
        board.setString("<b>Example</b>", forType: .html)
        monitor.poll()
        XCTAssertTrue(store.items.contains { $0.text == "Example" && $0.rtfData == nil && $0.htmlData != nil })
    }

    @MainActor
    func testRichTextAndURLWithoutPlainTextRemainSearchableAndCopyable() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let pasteboard = MemoryClipboard()
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: pasteboard,
            source: { ClipboardSource(bundleIdentifier: "test.source", name: "Test") })
        let destination = MemoryClipboard()
        let paste = PasteService(settings: settings, pasteboard: destination)

        let rtf = Data(#"{\rtf1\ansi Hello \b RTF\b0}"#.utf8)
        pasteboard.setData(rtf, forType: .rtf)
        monitor.poll()
        let first = try XCTUnwrap(store.items.first)
        XCTAssertEqual(first.text, "Hello RTF")
        XCTAssertNotNil(paste.write(first))
        XCTAssertEqual(destination.data(forType: .rtf), rtf)
        XCTAssertEqual(destination.string(forType: .string), first.text)

        pasteboard.clear()
        let html = Data("<style>b{color:red}</style><b>中文 &amp; HTML</b><script>ignored()</script>".utf8)
        pasteboard.setData(html, forType: .html)
        monitor.poll()
        let second = try XCTUnwrap(store.items.first { $0.htmlData != nil })
        XCTAssertEqual(second.text, "中文 & HTML")
        XCTAssertNotNil(paste.write(second))
        XCTAssertEqual(destination.data(forType: .html), html)
        XCTAssertEqual(destination.string(forType: .string), second.text)

        pasteboard.clear()
        let address = "https://example.test/story"
        pasteboard.setString(address, forType: .URL)
        monitor.poll()
        XCTAssertEqual(store.items.first { $0.kind == .link }?.text, address)
    }

    @MainActor
    func testInvalidPNGFallsBackToTIFF() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let pasteboard = MemoryClipboard()
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: pasteboard,
            source: { ClipboardSource(bundleIdentifier: "test.source", name: "Test") })
        defer { monitor.stop() }
        let png = fixtureImage()
        let tiff = try XCTUnwrap(NSImage(data: png)?.tiffRepresentation)
        for invalid in [Data(), Data(png.prefix(24))] {
            store.clearUnpinned()
            pasteboard.setData(invalid, forType: .png)
            pasteboard.setData(tiff, forType: .tiff)
            monitor.poll()
            XCTAssertEqual(store.items.first?.imageData, tiff)
        }
    }

    @MainActor
    func testOCRSkipsExcludedBundleRegardlessOfCaseAndContinuesWithAllowedImages() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        settings.excludedBundleIDsText = "test.Private"
        var excluded = fixtureItem(image: Data([1]))
        excluded.sourceBundleIdentifier = "test.private"
        let allowed = fixtureItem(date: excluded.createdAt.addingTimeInterval(-1), image: Data([2]))
        let store = ClipboardStore(
            settings: settings, repository: MemoryHistoryRepository(items: [excluded, allowed]),
            maintenanceInterval: nil)
        let recognizer = DeferredImageRecognizer()
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: MemoryClipboard(), recognizer: recognizer)
        defer { monitor.stop() }
        monitor.start()
        for _ in 0..<200 where await recognizer.inputs.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        await recognizer.finishFirst()
        try await waitUntil { store.items.first(where: { $0.id == allowed.id })?.recognitionCompleted == true }
        let inputs = await recognizer.inputs
        XCTAssertEqual(inputs, [Data([2])])
        XCTAssertNil(store.items.first(where: { $0.id == excluded.id })?.text)
    }

    @MainActor
    func testResumedRecognitionOnlyReadsEachFileWhenItsTurnArrives() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Cliplet-OCR-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = fixtureItem(image: Data([1]))
        let data = Data([2])
        var second = fixtureItem(date: first.createdAt.addingTimeInterval(-1), image: data)
        let name = second.contentHash + ".payload"
        second.imageData = nil
        second.payloadDirectory = directory
        second.payloadReferences = ["image": name]
        let store = ClipboardStore(
            settings: settings, repository: MemoryHistoryRepository(items: [first, second]), maintenanceInterval: nil)
        let recognizer = DeferredImageRecognizer()
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: MemoryClipboard(),
            source: { ClipboardSource(bundleIdentifier: "test.source", name: "Test") }, recognizer: recognizer)
        defer { monitor.stop() }
        monitor.start()
        for _ in 0..<200 where await recognizer.inputs.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        // The second file becomes available while the first request is still suspended.
        try data.write(to: directory.appendingPathComponent(name))
        await recognizer.finishFirst()
        try await waitUntil { store.items.allSatisfy { $0.recognitionCompleted == true } }
        let inputs = await recognizer.inputs
        XCTAssertEqual(inputs, [Data([1]), data])
    }

    @MainActor
    func testDeletingTheActiveAndAQueuedImageAdvancesRecognition() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let first = fixtureItem(image: Data([1]))
        let removed = fixtureItem(date: first.createdAt.addingTimeInterval(-1), image: Data([2]))
        let last = fixtureItem(date: first.createdAt.addingTimeInterval(-2), image: Data([3]))
        let store = ClipboardStore(
            settings: settings, repository: MemoryHistoryRepository(items: [first, removed, last]),
            maintenanceInterval: nil)
        let recognizer = DeferredImageRecognizer()
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: MemoryClipboard(),
            source: { ClipboardSource(bundleIdentifier: "test.source", name: "Test") }, recognizer: recognizer)
        defer { monitor.stop() }
        monitor.start()
        for _ in 0..<200 where await recognizer.inputs.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        monitor.start()
        store.delete(removed.id)
        store.delete(first.id)
        try await waitUntil { store.items.first?.recognitionCompleted == true }
        await recognizer.finishFirst()
        let inputs = await recognizer.inputs
        XCTAssertEqual(inputs, [Data([1]), Data([3])])
        XCTAssertEqual(store.items.map(\.id), [last.id])
    }
}
