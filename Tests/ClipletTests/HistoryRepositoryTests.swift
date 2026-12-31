import XCTest
@testable import ClipletKit

final class HistoryRepositoryTests: XCTestCase {
    private var directory: URL!
    private var historyURL: URL { directory.appendingPathComponent("history.json") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("Cliplet-tests-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws { try FileManager.default.removeItem(at: directory) }

    private struct Document: Encodable {
        let version = 1
        let items: [ClipboardItem]
    }

    func testLinkedHistoryRootCannotOverwriteOrChangePermissionsOfAnotherDirectory() throws {
        let files = FileManager.default
        let root = directory.appendingPathComponent("Cliplet", isDirectory: true)
        let other = directory.appendingPathComponent("Other", isDirectory: true)
        try files.createDirectory(at: other, withIntermediateDirectories: false)
        try files.setAttributes([.posixPermissions: 0o750], ofItemAtPath: other.path)
        let original = try JSONEncoder().encode(Document(items: [fixtureItem("other")]))
        let metadata = other.appendingPathComponent("history.json")
        try original.write(to: metadata)
        try files.createSymbolicLink(at: root, withDestinationURL: other)
        let repository = HistoryRepository(directory: root)
        XCTAssertThrowsError(try repository.load())
        repository.save([fixtureItem("new")]) { _ in }
        XCTAssertThrowsError(try repository.flush())
        XCTAssertEqual(try Data(contentsOf: metadata), original)
        XCTAssertEqual(try files.attributesOfItem(atPath: other.path)[.posixPermissions] as? Int, 0o750)
    }

    func testDanglingHistoryLinkIsNotTreatedAsFirstLaunch() throws {
        let files = FileManager.default
        let missing = directory.appendingPathComponent("unavailable.json")
        try files.createSymbolicLink(at: historyURL, withDestinationURL: missing)
        let repository = HistoryRepository(directory: directory)
        XCTAssertThrowsError(try repository.load())
        repository.save([fixtureItem()]) { _ in }
        XCTAssertThrowsError(try repository.flush())
        XCTAssertEqual(try files.destinationOfSymbolicLink(atPath: historyURL.path), missing.path)
    }

    func testRedirectedPayloadDirectoryCannotDeleteAnotherHistorysFiles() throws {
        let files = FileManager.default
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        repository.save([fixtureItem()]) { _ in }
        try repository.flush()
        let original = try Data(contentsOf: historyURL)
        let payloads = directory.appendingPathComponent("Payloads")
        let other = directory.appendingPathComponent("OtherPayloads")
        try files.moveItem(at: payloads, to: other)
        let data = Data([1, 2, 3])
        let unrelated = other.appendingPathComponent(HistoryRepository.payloadName(for: data))
        try data.write(to: unrelated)
        try files.createSymbolicLink(at: payloads, withDestinationURL: other)

        repository.save([fixtureItem("changed", image: Data([4]))]) { _ in }
        XCTAssertThrowsError(try repository.flush())
        XCTAssertEqual(try Data(contentsOf: historyURL), original)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: other.path), [unrelated.lastPathComponent])
        XCTAssertEqual(try Data(contentsOf: unrelated), data)
        XCTAssertThrowsError(try HistoryRepository(directory: directory).load())

        try files.removeItem(at: payloads)
        try repository.flush()
        XCTAssertEqual(try repository.load().first?.payloadData(for: "image"), Data([4]))
    }

    func testLazyReadAndReloadRejectNonRegularPayloadsEvenWhenReadable() throws {
        let files = FileManager.default
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        repository.save([fixtureItem(image: Data([9]))]) { _ in }
        try repository.flush()
        let item = try XCTUnwrap(repository.load().first)
        let name = try XCTUnwrap(item.payloadReferences?["image"])
        let payload = directory.appendingPathComponent("Payloads/\(name)")
        let moved = directory.appendingPathComponent("moved")
        try files.moveItem(at: payload, to: moved)
        try files.createSymbolicLink(at: payload, withDestinationURL: moved)
        XCTAssertThrowsError(try item.payloadData(for: "image"))
        XCTAssertThrowsError(try HistoryRepository(directory: directory).load())
        try files.removeItem(at: payload)
        try files.createDirectory(at: payload, withIntermediateDirectories: false)
        XCTAssertThrowsError(try HistoryRepository(directory: directory).load())
    }

    func testCleanupNeverRecursivelyDeletesDirectoriesWithPayloadNames() throws {
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        let name = HistoryRepository.payloadName(for: Data([0]))
        let folder = directory.appendingPathComponent("Payloads/\(name)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let nested = folder.appendingPathComponent("keep.txt")
        try Data([1]).write(to: nested)
        repository.save([fixtureItem()]) { _ in }
        try repository.flush()
        XCTAssertEqual(try Data(contentsOf: nested), Data([1]))
    }

    func testInaccessibleHistoryDirectoryBlocksWritesAfterPermissionsReturn() throws {
        let files = FileManager.default
        let destination = directory.appendingPathComponent("Cliplet", isDirectory: true)
        let metadata = destination.appendingPathComponent("history.json")
        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        let original = try JSONEncoder().encode(Document(items: [fixtureItem()]))
        try original.write(to: metadata)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: destination.path) }
        try XCTSkipIf(files.isReadableFile(atPath: metadata.path), "This process can bypass directory permissions")
        let repository = HistoryRepository(directory: destination)
        XCTAssertThrowsError(try repository.load())
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: destination.path)
        repository.save([fixtureItem("new")]) { _ in }
        XCTAssertThrowsError(try repository.flush())
        XCTAssertEqual(try Data(contentsOf: metadata), original)
    }

    func testFlushCommitsLatestSnapshotWithoutWaitingForDebounce() throws {
        let repository = HistoryRepository(directory: directory, debounce: 60)
        XCTAssertTrue(try repository.load().isEmpty)
        repository.save([fixtureItem("old")]) { _ in }
        let latest = fixtureItem("latest")
        repository.save([latest]) { _ in }
        try repository.flush()
        XCTAssertEqual(try HistoryRepository(directory: directory).load().map(\.id), [latest.id])
    }

    func testRunningWriteCannotOverwriteNewerSnapshot() throws {
        let started = expectation(description: "old commit started")
        let release = DispatchSemaphore(value: 0)
        let writes = Locked(0)
        let repository = HistoryRepository(directory: directory, debounce: 0) { data, url in
            if url.lastPathComponent == "history.json" {
                let count = writes.withValue {
                    $0 += 1; return $0
                }
                if count == 1 {
                    started.fulfill()
                    guard release.wait(timeout: .now() + 5) == .success else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                }
            }
            try data.write(to: url, options: .atomic)
        }
        _ = try repository.load()
        repository.save([fixtureItem("old")]) { _ in }
        wait(for: [started], timeout: 3)
        let newest = fixtureItem("newest")
        repository.save([newest]) { _ in }
        release.signal()
        try repository.flush()
        XCTAssertEqual(try HistoryRepository(directory: directory).load().map(\.id), [newest.id])
    }

    func testCorruptAndUnsupportedHistoryIsNeverOverwritten() throws {
        let unversioned = try JSONEncoder().encode([fixtureItem(image: Data([1, 2, 3]))])
        for original in [
            Data("broken JSON".utf8), unversioned,
            Data(#"{"version":0,"items":[]}"#.utf8), Data(#"{"version":99,"items":[]}"#.utf8),
        ] {
            try original.write(to: historyURL)
            let repository = HistoryRepository(directory: directory)
            XCTAssertThrowsError(try repository.load())
            repository.save([fixtureItem()]) { _ in }
            XCTAssertThrowsError(try repository.flush())
            XCTAssertEqual(try Data(contentsOf: historyURL), original)
        }
    }

    func testReadErrorIsNotTreatedAsFirstLaunch() throws {
        try FileManager.default.createDirectory(at: historyURL, withIntermediateDirectories: true)
        let repository = HistoryRepository(directory: directory)
        XCTAssertThrowsError(try repository.load())
        repository.save([fixtureItem()]) { _ in }
        XCTAssertThrowsError(try repository.flush())
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: historyURL.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
    }

    func testSaveExternalizesAndLazilyLoadsAllPayloadKinds() throws {
        var item = fixtureItem(image: Data(repeating: 42, count: 100_000))
        item.rtfData = Data("synthetic rtf".utf8)
        item.htmlData = Data("<b>synthetic html</b>".utf8)
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        repository.save([item]) { _ in }
        try repository.flush()
        let stored = try XCTUnwrap(HistoryRepository(directory: directory).load().first)
        XCTAssertNil(stored.imageData)
        XCTAssertNil(stored.rtfData)
        XCTAssertNil(stored.htmlData)
        XCTAssertEqual(try stored.payloadData(for: "image"), item.imageData)
        XCTAssertEqual(try stored.payloadData(for: "rtf"), item.rtfData)
        XCTAssertEqual(try stored.payloadData(for: "html"), item.htmlData)
        XCTAssertLessThan(try Data(contentsOf: historyURL).count, 3_000)
        let document = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: historyURL)) as? [String: Any])
        XCTAssertEqual(document["version"] as? Int, 1)
        XCTAssertFalse(String(decoding: try Data(contentsOf: historyURL), as: UTF8.self).contains(directory.path))
        let permissions = try FileManager.default.attributesOfItem(atPath: historyURL.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o600)
    }

    func testDuplicateIdentifiersInHistoryBlockLoadingAndOverwriting() throws {
        let ordinary = fixtureItem("ordinary")
        var pinned = fixtureItem("pinned", pinned: true)
        pinned.id = ordinary.id
        let original = try JSONEncoder().encode(Document(items: [ordinary, pinned]))
        try original.write(to: historyURL)
        let repository = HistoryRepository(directory: directory)
        XCTAssertThrowsError(try repository.load())
        repository.save([]) { _ in }
        XCTAssertThrowsError(try repository.flush())
        XCTAssertEqual(try Data(contentsOf: historyURL), original)
    }

    func testDuplicateIdentifiersInSnapshotAreRejectedBeforeAnyWrite() throws {
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        let pinned = fixtureItem("pinned", pinned: true)
        repository.save([pinned]) { _ in }
        try repository.flush()
        let original = try Data(contentsOf: historyURL)
        var image = fixtureItem(image: Data([1, 2, 3]))
        image.id = pinned.id
        repository.save([pinned, image]) { _ in }
        XCTAssertThrowsError(try repository.flush())
        XCTAssertEqual(try Data(contentsOf: historyURL), original)
        let payloads = directory.appendingPathComponent("Payloads")
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: payloads.path).isEmpty)
    }

    @MainActor
    func testAlteredPayloadIsRejectedOnDemandAndRecopyRepairsIt() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        var item = fixtureItem("Good")
        item.htmlData = Data("<b>Good</b>".utf8)
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        repository.save([item]) { _ in }
        try repository.flush()
        let name = try XCTUnwrap(repository.load().first?.payloadReferences?["html"])
        let payload = directory.appendingPathComponent("Payloads/\(name)")
        try Data("<b>Oops</b>".utf8).write(to: payload, options: .atomic)

        // Loading the metadata stays lazy. Reading the changed file must fail before clearing the clipboard.
        let stored = try XCTUnwrap(repository.load().first)
        XCTAssertNil(stored.htmlData)
        XCTAssertThrowsError(try stored.payloadData(for: "html"))
        let board = MemoryClipboard()
        board.setString("previous", forType: .string)
        let paste = PasteService(settings: settings, pasteboard: board)
        XCTAssertNil(paste.write(stored))
        XCTAssertEqual(board.string(forType: .string), "previous")
        XCTAssertNil(board.data(forType: .html))

        repository.save([item]) { _ in }
        try repository.flush()
        XCTAssertNotNil(paste.write(stored))
        XCTAssertEqual(board.data(forType: .html), item.htmlData)
    }

    func testInlineDataRepairsTruncatedOrChangedAttachmentsAndReusesValidCopies() throws {
        let files = FileManager.default
        let image = Data([1, 2, 3])
        let item = fixtureItem(image: image)
        let payloads = directory.appendingPathComponent("Payloads", isDirectory: true)
        let url = payloads.appendingPathComponent(item.contentHash + ".payload")
        try files.createDirectory(at: payloads, withIntermediateDirectories: true)
        try Data().write(to: url)
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        repository.save([item]) { _ in }
        try repository.flush()
        XCTAssertEqual(try repository.load().first?.payloadData(for: "image"), image)

        try Data([9, 8, 7]).write(to: url)
        repository.save([item]) { _ in }
        try repository.flush()
        XCTAssertEqual(try Data(contentsOf: url), image)

        let sentinel = Date(timeIntervalSince1970: 1_000)
        try files.setAttributes([.modificationDate: sentinel], ofItemAtPath: url.path)
        repository.save([item]) { _ in }
        try repository.flush()
        XCTAssertEqual(try files.attributesOfItem(atPath: url.path)[.modificationDate] as? Date, sentinel)
    }

    func testMissingFilesAfterLoadOnlyDiscardAffectedContentOnSave() throws {
        let repository = HistoryRepository(directory: directory)
        var text = fixtureItem("keep the plain text")
        text.rtfData = Data([4])
        text.htmlData = Data([5])
        _ = try repository.load()
        repository.save([text, fixtureItem(image: Data([6]))]) { _ in }
        try repository.flush()
        let loaded = try repository.load()
        try FileManager.default.removeItem(at: directory.appendingPathComponent("Payloads"))
        var newEntry = fixtureItem("added after load")
        // A later item can restore a shared attachment before older references are pruned.
        newEntry.htmlData = text.htmlData
        repository.save(loaded + [newEntry]) { _ in }
        try repository.flush()
        let restored = try HistoryRepository(directory: directory).load()
        XCTAssertEqual(restored.map(\.id), [text.id, newEntry.id])
        XCTAssertNil(restored.first?.payloadReferences?["rtf"])
        XCTAssertEqual(try restored.first?.payloadData(for: "html"), text.htmlData)
    }

    func testPayloadPermissionLossAfterLoadPreservesHistoryUntilRetry() throws {
        let files = FileManager.default
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        let pinned = fixtureItem(pinned: true, image: Data([7]))
        repository.save([pinned]) { _ in }
        try repository.flush()
        let original = try Data(contentsOf: historyURL)
        let item = try XCTUnwrap(repository.load().first)
        let name = try XCTUnwrap(item.payloadReferences?["image"])
        let url = directory.appendingPathComponent("Payloads/\(name)")
        try files.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        defer { try? files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }
        try XCTSkipIf(files.isReadableFile(atPath: url.path), "This process can bypass file permissions")

        let text = fixtureItem()
        repository.save([item, text]) { _ in }
        XCTAssertThrowsError(try repository.flush())
        XCTAssertEqual(try Data(contentsOf: historyURL), original)
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        try repository.flush()
        XCTAssertEqual(try repository.load().map(\.id), [pinned.id, text.id])
    }

    func testFailedPayloadCleanupDoesNotInvalidateCommitAndRetriesOnNextSave() throws {
        let files = FileManager.default
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        repository.save([fixtureItem(image: Data([42]))]) { _ in }
        try repository.flush()
        let payloads = directory.appendingPathComponent("Payloads", isDirectory: true)
        try files.setAttributes([.posixPermissions: 0o300], ofItemAtPath: payloads.path)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: payloads.path) }
        try XCTSkipIf(
            (try? files.contentsOfDirectory(atPath: payloads.path)) != nil,
            "This process can bypass directory permissions")
        let text = fixtureItem("committed")
        repository.save([text]) { _ in }
        try repository.flush()
        XCTAssertEqual(try HistoryRepository(directory: directory).load().map(\.id), [text.id])
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: payloads.path)
        XCTAssertEqual(try files.contentsOfDirectory(atPath: payloads.path).count, 1)
        repository.save([text]) { _ in }
        try repository.flush()
        XCTAssertTrue(try files.contentsOfDirectory(atPath: payloads.path).isEmpty)
    }

    func testMetadataEditsReusePayloadAndCleanupRespectsSharedReferences() throws {
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        let first = fixtureItem(image: Data([10, 20, 30]))
        let second = fixtureItem(image: Data([10, 20, 30]))
        repository.save([first, second]) { _ in }
        try repository.flush()
        var stored = try repository.load()
        let name = try XCTUnwrap(stored.first?.payloadReferences?["image"])
        let payloadURL = directory.appendingPathComponent("Payloads").appendingPathComponent(name)
        let sentinel = Date(timeIntervalSince1970: 1_000)
        try FileManager.default.setAttributes([.modificationDate: sentinel], ofItemAtPath: payloadURL.path)
        stored[0].customName = "renamed"
        repository.save([stored[0]]) { _ in }
        try repository.flush()
        XCTAssertEqual(
            try FileManager.default.attributesOfItem(atPath: payloadURL.path)[.modificationDate] as? Date, sentinel)
        XCTAssertEqual(try repository.load().first?.customName, "renamed")
        repository.save([]) { _ in }
        try repository.flush()
        XCTAssertFalse(FileManager.default.fileExists(atPath: payloadURL.path))
    }

    func testFailedCommitKeepsPreviousMetadataAndPayloadThenCanRetry() throws {
        let fail = Locked(false)
        let repository = HistoryRepository(directory: directory) { data, url in
            if fail.withValue({ $0 }) && url.lastPathComponent == "history.json" {
                throw CocoaError(.fileWriteOutOfSpace)
            }
            try data.write(to: url, options: .atomic)
        }
        _ = try repository.load()
        repository.save([fixtureItem(image: Data([1, 9]))]) { _ in }
        try repository.flush()
        let original = try Data(contentsOf: historyURL)
        fail.withValue { $0 = true }
        repository.save([]) { _ in }
        XCTAssertThrowsError(try repository.flush())
        XCTAssertEqual(try Data(contentsOf: historyURL), original)
        XCTAssertEqual(
            try HistoryRepository(directory: directory).load().first?.payloadData(for: "image"), Data([1, 9]))
        fail.withValue { $0 = false }
        // Retry the pending snapshot without another user edit.
        try repository.flush()
        XCTAssertTrue(try repository.load().isEmpty)
    }

    func testInvalidOrUnreadablePayloadBlocksWrites() throws {
        let unreadable = String(repeating: "a", count: 64) + ".payload"
        let payloads = directory.appendingPathComponent("Payloads", isDirectory: true)
        try FileManager.default.createDirectory(at: payloads, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(
            at: payloads.appendingPathComponent(unreadable), withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o000])
        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o700], ofItemAtPath: payloads.appendingPathComponent(unreadable).path)
        }
        let missing = String(repeating: "b", count: 64) + ".payload"
        for reference in [["image": "../outside"], ["image": unreadable], ["unknown": missing]] {
            var item = fixtureItem()
            item.payloadReferences = reference
            let original = try JSONEncoder().encode(Document(items: [item]))
            try original.write(to: historyURL)
            let repository = HistoryRepository(directory: directory)
            XCTAssertThrowsError(try repository.load())
            repository.save([]) { _ in }
            XCTAssertThrowsError(try repository.flush())
            XCTAssertEqual(try Data(contentsOf: historyURL), original)
        }
    }

    func testInaccessiblePayloadDirectoryBlocksWritesAndPreservesPinnedImages() throws {
        let files = FileManager.default
        let payloads = directory.appendingPathComponent("Payloads", isDirectory: true)
        let pinned = fixtureItem(pinned: true, image: Data([1, 2, 3]))
        let initial = HistoryRepository(directory: directory)
        _ = try initial.load()
        initial.save([pinned]) { _ in }
        try initial.flush()
        let original = try Data(contentsOf: historyURL)
        let name = try XCTUnwrap(files.contentsOfDirectory(atPath: payloads.path).first)

        // The attachment is intact, but its parent cannot be traversed.
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: payloads.path)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: payloads.path) }
        try XCTSkipIf(
            files.isReadableFile(atPath: payloads.appendingPathComponent(name).path),
            "This process can bypass directory permissions")
        let repository = HistoryRepository(directory: directory)
        XCTAssertThrowsError(try repository.load())
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: payloads.path)

        // Restoring permissions must not let a failed load overwrite the previous history.
        repository.save([fixtureItem("new entry")]) { _ in }
        XCTAssertThrowsError(try repository.flush())
        XCTAssertEqual(try Data(contentsOf: historyURL), original)
        let restored = try XCTUnwrap(HistoryRepository(directory: directory).load().first)
        XCTAssertEqual(restored.id, pinned.id)
        XCTAssertEqual(try restored.payloadData(for: "image"), pinned.imageData)
    }

    func testMissingPayloadFileOnlyDropsAffectedContent() throws {
        let missing = String(repeating: "b", count: 64) + ".payload"
        var text = fixtureItem("keeps text")
        text.payloadReferences = ["rtf": missing]
        var image = fixtureItem("image", image: nil)
        image.kind = .image
        image.text = nil
        image.payloadReferences = ["image": missing]
        try JSONEncoder().encode(Document(items: [text, image])).write(to: historyURL)
        let repository = HistoryRepository(directory: directory)
        let loaded = try repository.load()
        XCTAssertEqual(loaded.map(\.id), [text.id])
        XCTAssertNil(loaded.first?.payloadReferences)
        repository.save(loaded) { _ in }
        XCTAssertNoThrow(try repository.flush())
    }
}
