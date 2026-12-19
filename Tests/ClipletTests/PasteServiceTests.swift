import AppKit
import XCTest
@testable import ClipletKit

@MainActor
private final class TestPasteTarget: PasteTarget {
    var isTerminated = false
    var isFrontmostForPaste = true
    private(set) var activations = 0

    func activateForPaste() { activations += 1 }
}

final class PasteServiceTests: XCTestCase {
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
