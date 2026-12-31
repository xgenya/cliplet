import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ClipletKit

@MainActor
private final class TestPasteTarget: PasteTarget {
    let processIdentifier: pid_t = 42
    var isTerminated = false
    var isFrontmostForPaste = true
    private(set) var activations = 0

    func activateForPaste() { activations += 1 }
}

final class PasteServiceTests: XCTestCase {
    @MainActor
    func testOneTimePlainTextPastePreservesTextAndTheNextPasteRestoresFormats() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let target = TestPasteTarget()
        var events: [CGEventType] = []
        let service = PasteService(
            settings: settings, pasteboard: SystemClipboard(pasteboard: board), isTrusted: { true },
            post: { event in
                XCTAssertEqual(event.flags, .maskCommand)
                events.append(event.type)
            })
        var item = fixtureItem("  标签\ttext\r\nnext line  ")
        item.kind = .link
        item.htmlData = Data("<b>text</b>".utf8)
        item.rtfData = Data(#"{\rtf1\b text}"#.utf8)
        item.urlString = "https://example.test/doc"
        var outcomes: [PasteOutcome] = []
        service.paste(item, into: target, action: .plainText) { outcomes.append($0) }
        try await waitUntil { outcomes.count == 1 }
        XCTAssertEqual(board.string(forType: .string), item.text)
        for type in [NSPasteboard.PasteboardType.rtf, .html, .URL] { XCTAssertNil(board.data(forType: type)) }
        XCTAssertFalse(settings.preferPlainText)
        service.paste(item, into: target) { outcomes.append($0) }
        try await waitUntil { outcomes.count == 2 }
        XCTAssertEqual(board.data(forType: .rtf), item.rtfData)
        XCTAssertEqual(board.data(forType: .html), item.htmlData)
        XCTAssertEqual(board.string(forType: .URL), item.urlString)
        XCTAssertEqual(outcomes, [.pasted, .pasted])
        XCTAssertEqual(events, [.keyDown, .keyUp, .keyDown, .keyUp])
        XCTAssertEqual(target.activations, 2)
    }

    @MainActor
    func testNewSelectionSupersedesPendingPasteWithoutReplayingItsKeystroke() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = MemoryClipboard()
        let target = TestPasteTarget()
        var events: [CGEventType] = []
        var outcomes: [PasteOutcome] = []
        let service = PasteService(
            settings: settings, pasteboard: board, isTrusted: { true },
            post: { events.append($0.type) })
        var second = fixtureItem("second")
        second.htmlData = Data("<b>second</b>".utf8)

        target.isFrontmostForPaste = false
        service.paste(fixtureItem("first"), into: target, action: .plainText) { outcomes.append($0) }
        XCTAssertTrue(outcomes.isEmpty)
        target.isFrontmostForPaste = true
        service.paste(second, into: target) { outcomes.append($0) }
        XCTAssertEqual(outcomes, [.failed])
        try await waitUntil { outcomes.count == 2 }
        XCTAssertEqual(outcomes, [.failed, .pasted])
        XCTAssertEqual(events, [.keyDown, .keyUp])
        XCTAssertEqual(board.string(forType: .string), second.text)
        XCTAssertEqual(board.data(forType: .html), second.htmlData)
    }

    @MainActor
    func testPlainTextSkipsMissingAttachmentsAndHonorsCopyAndPermissionFallbacks() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = MemoryClipboard()
        let target = TestPasteTarget()
        let service = PasteService(
            settings: settings, pasteboard: board, isTrusted: { false },
            post: { _ in XCTFail("A copy must not send keystrokes") })
        var item = fixtureItem("original")
        item.payloadReferences = ["html": "missing"]
        var outcomes: [PasteOutcome] = []
        service.paste(item, into: target, action: .plainText) { outcomes.append($0) }
        XCTAssertEqual(outcomes, [.needsAccessibility])
        XCTAssertEqual(board.types, [.string])
        XCTAssertEqual(board.string(forType: .string), item.text)
        service.paste(item, into: target) { outcomes.append($0) }
        XCTAssertEqual(outcomes.last, .failed, "The override must not persist")
        settings.pasteAutomatically = false
        service.paste(item, into: target, action: .plainText) { outcomes.append($0) }
        XCTAssertEqual(outcomes.last, .copied)
        XCTAssertFalse(settings.preferPlainText)
        settings.pasteAutomatically = true
        settings.preferPlainText = true
        service.paste(item, into: target, action: .copy) { outcomes.append($0) }
        XCTAssertEqual(outcomes.last, .copied)
        XCTAssertTrue(settings.preferPlainText)
        XCTAssertEqual(target.activations, 0)
    }

    @MainActor
    func testPlainTextCommandDoesNotWriteFileMetadataOrImageRecognition() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = MemoryClipboard()
        board.setString("preserve", forType: .string)
        let service = PasteService(settings: settings, pasteboard: board)
        for kind in [ClipboardKind.file, .image] {
            var item = fixtureItem("derived text", image: fixtureImage())
            item.text = "derived text"
            item.kind = kind
            item.fileURLs = [URL(fileURLWithPath: "/tmp/sample")]
            service.paste(item, into: nil, action: .plainText) { XCTAssertEqual($0, .failed) }
            XCTAssertEqual(board.string(forType: .string), "preserve")
        }
    }

    @MainActor
    func testPanelReceivesWriteResultBeforeActivationAndNoSecondErrorWhenPasteIsCancelled() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = MemoryClipboard()
        board.setString("previous", forType: .string)
        let target = TestPasteTarget()
        target.isFrontmostForPaste = false
        let service = PasteService(
            settings: settings, pasteboard: board, isTrusted: { true },
            post: { _ in XCTFail("Unexpected paste") })
        var writes: [Bool] = []
        var outcomes: [PasteOutcome] = []
        func paste(_ item: ClipboardItem) {
            service.paste(
                item, into: target,
                onWrite: { copied in
                    XCTAssertEqual(target.activations, 0)
                    writes.append(copied)
                }, completion: { outcomes.append($0) })
        }
        var broken = fixtureItem("unavailable")
        broken.payloadReferences = ["html": "invalid"]
        paste(broken)
        XCTAssertEqual(writes, [false])
        XCTAssertEqual(outcomes, [.failed])
        XCTAssertEqual(board.string(forType: .string), "previous")
        paste(fixtureItem("next"))
        XCTAssertEqual(target.activations, 1)
        service.cancelPendingPaste()
        XCTAssertEqual(writes, [false, true])
        XCTAssertEqual(outcomes, [.failed, .failed])
        XCTAssertEqual(board.string(forType: .string), "next")
    }

    @MainActor
    func testNewCopyBeforeFirstVersionCheckIsCapturedAndNeverPasted() async {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = MemoryClipboard()
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: board,
            source: { ClipboardSource(bundleIdentifier: "test.external", name: "Editor") })
        let target = TestPasteTarget()
        let service = PasteService(
            settings: settings, pasteboard: board, isTrusted: { true },
            post: { _ in XCTFail("A newer copy must not be pasted") })
        service.monitor = monitor
        defer { service.cancelPendingPaste() }
        var file = fixtureItem()
        file.kind = .file
        file.fileURLs = [URL(fileURLWithPath: "/tmp/cliplet-test.txt")]
        var outcomes: [PasteOutcome] = []
        var copies = 0
        board.afterWrite = { board in
            copies += 1
            board.clear()
            board.setString("external \(copies)", forType: .string)
        }
        for item in [fixtureItem("selected"), fixtureItem(image: fixtureImage()), file] {
            service.paste(item, into: target) { outcomes.append($0) }
            monitor.poll()
        }
        XCTAssertFalse(service.writeText("recognized text"))
        monitor.poll()
        XCTAssertEqual(outcomes, [.failed, .failed, .failed])
        XCTAssertEqual(target.activations, 0)
        XCTAssertEqual(
            store.items.compactMap(\.text).sorted(), ["external 1", "external 2", "external 3", "external 4"])
    }

    @MainActor
    func testDelayedActivationWaitsOnceAndOtherAppCancelsEvenIfTargetRegainsFocus() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        for switched in [true, false] {
            let target = TestPasteTarget()
            target.isFrontmostForPaste = false
            var events: [CGEventType] = []
            var outcomes: [PasteOutcome] = []
            let service = PasteService(
                settings: settings, pasteboard: MemoryClipboard(), isTrusted: { true },
                post: { events.append($0.type) })
            defer { service.cancelPendingPaste() }
            service.paste(fixtureItem("selected"), into: target) { outcomes.append($0) }
            if switched {
                service.applicationDidActivate(processIdentifier: target.processIdentifier + 1)
                XCTAssertEqual(outcomes, [.failed])
            }
            target.isFrontmostForPaste = true
            service.applicationDidActivate(processIdentifier: target.processIdentifier)
            try await waitUntil { !outcomes.isEmpty }
            XCTAssertEqual(outcomes, switched ? [.failed] : [.pasted])
            XCTAssertEqual(events, switched ? [] : [.keyDown, .keyUp])
            XCTAssertEqual(target.activations, 1)
        }
    }

    @MainActor
    func testPendingActivationTimesOutWithoutReclaimingFocus() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let target = TestPasteTarget()
        target.isFrontmostForPaste = false
        let service = PasteService(
            settings: settings, pasteboard: MemoryClipboard(), isTrusted: { true },
            post: { _ in XCTFail("The target never gained focus") })
        var outcomes: [PasteOutcome] = []
        service.paste(fixtureItem("selected"), into: target) { outcomes.append($0) }
        try await waitUntil { !outcomes.isEmpty }
        XCTAssertEqual(outcomes, [.failed])
        XCTAssertEqual(target.activations, 1)
    }

    @MainActor
    func testImageRoundTripPreservesPixelsAndPointSize() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let access = SystemClipboard(pasteboard: board)
        let store = ClipboardStore(settings: settings, repository: MemoryHistoryRepository(), maintenanceInterval: nil)
        let monitor = ClipboardMonitor(
            store: store, settings: settings, pasteboard: access,
            source: { ClipboardSource(bundleIdentifier: "test.editor", name: "Editor") })
        defer { monitor.stop() }
        let service = PasteService(settings: settings, pasteboard: access)
        service.monitor = monitor
        let bitmap = try XCTUnwrap(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 120, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .calibratedRGB, bytesPerRow: 0, bitsPerPixel: 0))
        memset(try XCTUnwrap(bitmap.bitmapData), 255, bitmap.bytesPerRow * bitmap.pixelsHigh)
        let cases: [(NSBitmapImageRep.FileType, NSPasteboard.PasteboardType, NSSize)] = [
            (.png, .png, NSSize(width: 60, height: 20)),
            (.tiff, .tiff, NSSize(width: 80, height: 20)),
        ]
        for (format, type, size) in cases {
            bitmap.size = size
            let input = try XCTUnwrap(bitmap.representation(using: format, properties: [:]))
            board.clearContents()
            XCTAssertTrue(board.setData(input, forType: type))
            monitor.poll()
            let item = try XCTUnwrap(store.items.first { $0.imageData == input })
            XCTAssertNotNil(service.write(item))
            let output = try XCTUnwrap(board.data(forType: .tiff))
            let result = try XCTUnwrap(NSBitmapImageRep(data: output))
            XCTAssertEqual(result.pixelsWide, bitmap.pixelsWide)
            XCTAssertEqual(result.pixelsHigh, bitmap.pixelsHigh)
            XCTAssertEqual(result.size.width, size.width, accuracy: 0.01)
            XCTAssertEqual(result.size.height, size.height, accuracy: 0.01)
        }
    }

    @MainActor
    func testTIFFPasteAppliesRotationAndMirroringBeforeWritingPixels() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let board = MemoryClipboard()
        let service = PasteService(settings: settings, pasteboard: board)
        let context = try XCTUnwrap(
            CGContext(
                data: nil, width: 120, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 60, height: 40))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 60, y: 0, width: 60, height: 40))
        let source = try XCTUnwrap(context.makeImage())
        for orientation in [CGImagePropertyOrientation.right, .upMirrored] {
            let input = NSMutableData()
            let destination = try XCTUnwrap(
                CGImageDestinationCreateWithData(input, UTType.tiff.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(
                destination, source,
                [
                    kCGImagePropertyOrientation: orientation.rawValue,
                    kCGImagePropertyDPIWidth: 144, kCGImagePropertyDPIHeight: 72,
                ] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            XCTAssertNotNil(service.write(fixtureItem(image: input as Data)))
            let output = try XCTUnwrap(board.data(forType: .tiff))
            let result = try XCTUnwrap(NSBitmapImageRep(data: output))
            if orientation == .right {
                XCTAssertEqual(result.pixelsWide, 40)
                XCTAssertEqual(result.pixelsHigh, 120)
                XCTAssertEqual(result.size, NSSize(width: 40, height: 60))
            } else {
                let left = try XCTUnwrap(result.colorAt(x: 1, y: 1)?.usingColorSpace(.sRGB))
                XCTAssertGreaterThan(left.blueComponent, left.redComponent)
                XCTAssertEqual(result.size, NSSize(width: 60, height: 40))
            }
        }
    }

    @MainActor
    func testChangingClipboardDuringEitherTrustCheckCancelsPaste() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        for replacementAt in 1...2 {
            let board = MemoryClipboard()
            var checks = 0
            let target = TestPasteTarget()
            var outcomes: [PasteOutcome] = []
            let service = PasteService(
                settings: settings, pasteboard: board,
                isTrusted: {
                    checks += 1
                    if checks == replacementAt { board.setString("replacement", forType: .string) }
                    return true
                },
                post: { _ in XCTFail("A replaced clipboard must not be pasted") })
            defer { service.cancelPendingPaste() }
            service.paste(fixtureItem("selected"), into: target) { outcomes.append($0) }
            try await waitUntil { !outcomes.isEmpty }
            XCTAssertEqual(outcomes, [.failed])
            XCTAssertEqual(checks, replacementAt)
            XCTAssertEqual(target.activations, replacementAt - 1)
            XCTAssertEqual(board.string(forType: .string), "replacement")
        }
    }

    @MainActor
    func testPasteSendsOneKeyPairOnlyWhileTargetIsFrontmost() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        for keepFocus in [true, false] {
            let board = MemoryClipboard()
            var events: [CGEventType] = []
            var outcomes: [PasteOutcome] = []
            let target = TestPasteTarget()
            let service = PasteService(
                settings: settings, pasteboard: board, isTrusted: { true },
                post: { events.append($0.type) })
            defer { service.cancelPendingPaste() }
            service.paste(fixtureItem("selected"), into: target) { outcomes.append($0) }
            target.isFrontmostForPaste = keepFocus
            try await waitUntil { !outcomes.isEmpty }
            XCTAssertEqual(outcomes, keepFocus ? [.pasted] : [.failed])
            XCTAssertEqual(events, keepFocus ? [.keyDown, .keyUp] : [])
        }
    }
}
