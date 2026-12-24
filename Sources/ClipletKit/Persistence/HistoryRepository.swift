import Darwin
import Foundation
import OSLog

protocol HistoryPersistence: AnyObject {
    func load() throws -> [ClipboardItem]
    func save(_ items: [ClipboardItem], completion: @escaping @Sendable (Result<[ClipboardItem], Error>) -> Void)
    func flush() throws
}

enum HistoryStorageError: LocalizedError {
    case loadRequired, unsupportedVersion(Int), duplicateIdentifier, invalidPayload, missingPayload, corruptPayload
    case invalidStoragePath

    var errorDescription: String? {
        switch self {
        case .loadRequired: return "History could not be loaded. The original file has been preserved."
        case .unsupportedVersion: return "This history format is unsupported."
        case .duplicateIdentifier: return "Multiple history entries have the same identifier."
        case .invalidPayload: return "History contains an invalid payload reference."
        case .missingPayload: return "A history payload is missing or inaccessible."
        case .corruptPayload: return "A history payload does not match its stored content hash."
        case .invalidStoragePath: return "A history file or directory has an unexpected type or is a symbolic link."
        }
    }
}

/// All reads, commits, debounce state and cleanup run on one queue. Atomic replacement
/// protects a single commit; the queue also prevents older commits overtaking newer ones.
// Queue confinement is the synchronization contract for every mutable property.
// Public entry points either enqueue work or synchronously join that same queue.
final class HistoryRepository: HistoryPersistence, @unchecked Sendable {
    private struct Document: Codable {
        let version: Int
        let items: [ClipboardItem]
    }
    private let directory: URL
    private var historyURL: URL { directory.appendingPathComponent("history.json") }
    private var payloadDirectory: URL { directory.appendingPathComponent("Payloads", isDirectory: true) }
    private let queue = DispatchQueue(label: "app.cliplet.history", qos: .utility)
    private let logger = Logger(subsystem: "com.clipboardnative.macos", category: "history")
    private let debounce: TimeInterval
    private let writeData: @Sendable (Data, URL) throws -> Void
    private var canWrite = false
    private var lastError: Error?
    private var pending: (items: [ClipboardItem], completion: @Sendable (Result<[ClipboardItem], Error>) -> Void)?
    private var generation = 0

    init(
        directory: URL, debounce: TimeInterval = 0.25,
        writeData: @escaping @Sendable (Data, URL) throws -> Void = { try $0.write(to: $1, options: .atomic) }
    ) {
        self.directory = directory
        self.debounce = debounce
        self.writeData = writeData
    }

    static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appendingPathComponent(
            AppEnvironment.current.dataDirectoryName, isDirectory: true)
    }

    func load() throws -> [ClipboardItem] {
        try queue.sync {
            canWrite = false
            do {
                try Self.validateDirectories(for: payloadDirectory)
                guard try Self.exists(at: historyURL, expecting: S_IFREG) else {
                    canWrite = true
                    lastError = nil
                    return []
                }
                let data = try Data(contentsOf: historyURL)
                let document = try JSONDecoder().decode(Document.self, from: data)
                guard document.version == 1 else { throw HistoryStorageError.unsupportedVersion(document.version) }
                try Self.validateIdentifiers(document.items)
                let items = try document.items.compactMap { try validatedItem($0) }
                canWrite = true
                lastError = nil
                return items
            } catch {
                lastError = error
                throw error
            }
        }
    }

    func save(_ items: [ClipboardItem], completion: @escaping @Sendable (Result<[ClipboardItem], Error>) -> Void) {
        queue.async {
            self.pending = (items, completion)
            self.generation += 1
            let generation = self.generation
            self.queue.asyncAfter(deadline: .now() + self.debounce) {
                guard generation == self.generation else { return }
                self.commitPending()
            }
        }
    }

    /// Drains previously enqueued work and commits the latest snapshot even inside
    /// the debounce interval. No callback needs the main queue for this to finish.
    func flush() throws {
        try queue.sync {
            generation += 1
            commitPending()
            if let lastError { throw lastError }
        }
    }

    private func commitPending() {
        guard let pending else { return }
        self.pending = nil
        let result = Result { () throws -> [ClipboardItem] in
            guard canWrite else { throw lastError ?? HistoryStorageError.loadRequired }
            return try commit(pending.items)
        }
        switch result {
        case .success: lastError = nil
        case .failure(let error):
            lastError = error
            // A later flush can retry a transient disk error without requiring an edit.
            self.pending = pending
        }
        pending.completion(result)
    }

    private static func validateIdentifiers(_ items: [ClipboardItem]) throws {
        var ids = Set<UUID>(minimumCapacity: items.count)
        for item in items {
            guard ids.insert(item.id).inserted else { throw HistoryStorageError.duplicateIdentifier }
        }
    }

    private func commit(_ items: [ClipboardItem]) throws -> [ClipboardItem] {
        try Self.validateIdentifiers(items)
        try Self.validateDirectories(for: payloadDirectory)
        _ = try Self.exists(at: historyURL, expecting: S_IFREG)
        let manager = FileManager.default
        try manager.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try manager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try manager.createDirectory(
            at: payloadDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // Restore a shared attachment from any available inline copy before pruning
        // older references to it. Metadata-only edits never read attachment contents.
        var supplied = Set<String>()
        let externalized = try items.map { item -> ClipboardItem in
            guard item.imageData != nil || item.rtfData != nil || item.htmlData != nil else { return item }
            var item = item
            var references = item.payloadReferences ?? [:]
            for (key, data) in [("image", item.imageData), ("rtf", item.rtfData), ("html", item.htmlData)] {
                guard let data else { continue }
                let name = Self.payloadName(for: data)
                if supplied.insert(name).inserted { try storePayload(data, named: name) }
                references[key] = name
            }
            item.imageData = nil
            item.rtfData = nil
            item.htmlData = nil
            item.payloadReferences = references
            return item
        }
        let stored = try externalized.compactMap { try validatedItem($0, requiring: supplied) }
        let data = try JSONEncoder().encode(Document(version: 1, items: stored))
        try writeData(data, historyURL)
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: historyURL.path)
        // Only collect after the metadata commit. A failed write must keep the old payloads.
        let live = Set(stored.flatMap { Array(($0.payloadReferences ?? [:]).values) })
        do {
            try Self.validateDirectories(for: payloadDirectory)
            for url in try manager.contentsOfDirectory(at: payloadDirectory, includingPropertiesForKeys: nil) {
                guard Self.isPayloadName(url.lastPathComponent), !live.contains(url.lastPathComponent),
                    try Self.fileType(at: url) == S_IFREG
                else { continue }
                // Never recursively remove a directory, even if the entry changes after inspection.
                if unlink(url.path) != 0, errno != ENOENT {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
            }
        } catch {
            logger.warning("History saved. Unused attachment cleanup will retry on the next save.")
        }
        return stored
    }

    private func storePayload(_ data: Data, named name: String) throws {
        let url = payloadDirectory.appendingPathComponent(name)
        if try Self.payloadExists(at: url), try Data(contentsOf: url, options: .mappedIfSafe) == data { return }
        try writeData(data, url)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    private func validatedItem(_ item: ClipboardItem, requiring supplied: Set<String> = []) throws -> ClipboardItem? {
        var item = item
        for (key, name) in item.payloadReferences ?? [:] {
            guard ["image", "rtf", "html"].contains(key), Self.isPayloadName(name) else {
                throw HistoryStorageError.invalidPayload
            }
            if try !Self.payloadExists(at: payloadDirectory.appendingPathComponent(name)) {
                // Never commit the loss of data we just tried to write.
                guard !supplied.contains(name) else { throw HistoryStorageError.missingPayload }
                item.payloadReferences?[key] = nil
            }
        }
        if item.payloadReferences?.isEmpty == true { item.payloadReferences = nil }
        item.payloadDirectory = item.payloadReferences == nil ? nil : payloadDirectory
        if item.kind == .image, item.imageData == nil, item.payloadReferences?["image"] == nil { return nil }
        return item
    }

    // A dangling link is not a missing file. Check each component owned by
    // Cliplet without following links, including when reusing an open repository.
    private static func fileType(at url: URL) throws -> mode_t? {
        var info = stat()
        if lstat(url.path, &info) == 0 { return info.st_mode & S_IFMT }
        if errno == ENOENT { return nil }
        throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }

    private static func exists(at url: URL, expecting expected: mode_t) throws -> Bool {
        guard let type = try fileType(at: url) else { return false }
        guard type == expected else { throw HistoryStorageError.invalidStoragePath }
        return true
    }

    private static func validateDirectories(for payloadDirectory: URL) throws {
        _ = try exists(at: payloadDirectory.deletingLastPathComponent(), expecting: S_IFDIR)
        _ = try exists(at: payloadDirectory, expecting: S_IFDIR)
    }

    private static func payloadExists(at url: URL) throws -> Bool {
        guard try exists(at: url, expecting: S_IFREG) else { return false }
        guard access(url.path, R_OK) == 0 else { throw HistoryStorageError.missingPayload }
        return true
    }

    static func readPayload(named name: String, in directory: URL) throws -> Data {
        guard isPayloadName(name) else { throw HistoryStorageError.invalidPayload }
        try validateDirectories(for: directory)
        let url = directory.appendingPathComponent(name)
        guard try payloadExists(at: url) else { throw HistoryStorageError.missingPayload }
        let data = try Data(contentsOf: url)
        guard payloadName(for: data) == name else { throw HistoryStorageError.corruptPayload }
        return data
    }

    static func payloadName(for data: Data) -> String {
        ClipboardItem.hash(parts: [data]) + ".payload"
    }

    static func isPayloadName(_ name: String) -> Bool {
        name.range(of: "^[a-f0-9]{64}\\.payload$", options: .regularExpression) != nil
    }
}

final class MemoryHistoryRepository: HistoryPersistence {
    private var items: [ClipboardItem]
    init(items: [ClipboardItem] = []) { self.items = items }
    func load() throws -> [ClipboardItem] { items }
    func save(_ items: [ClipboardItem], completion: @escaping @Sendable (Result<[ClipboardItem], Error>) -> Void) {
        self.items = items
        completion(.success(items))
    }
    func flush() throws {}
}
