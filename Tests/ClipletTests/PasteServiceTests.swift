import AppKit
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
            XCTAssertTrue(service.write(item))
            let output = try XCTUnwrap(board.data(forType: .tiff))
            let result = try XCTUnwrap(NSBitmapImageRep(data: output))
            XCTAssertEqual(result.pixelsWide, bitmap.pixelsWide)
            XCTAssertEqual(result.pixelsHigh, bitmap.pixelsHigh)
            XCTAssertEqual(result.size.width, size.width, accuracy: 0.01)
            XCTAssertEqual(result.size.height, size.height, accuracy: 0.01)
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
