import Combine
import Foundation
import OSLog

@MainActor
final class ClipboardStore: ObservableObject {
    struct Snapshot {
        let items: [ClipboardItem]
        /// Non-nil only if the last change was a usage update at this index.
        var usageIndex: Int?
    }

    @Published private(set) var snapshot = Snapshot(items: [])
    private(set) var items: [ClipboardItem] {
        get { snapshot.items }
        set { snapshot = Snapshot(items: newValue) }
    }
    @Published private(set) var storageError: String?

    private let settings: AppSettings
    private let repository: HistoryPersistence
    private let now: () -> Date
    private var revision = 0
    private var lastCaptureOrder: UInt64 = 0
    private var maintenanceTimer: Timer?
    private var settingsSubscription: AnyCancellable?
    private let logger = Logger(subsystem: "com.clipboardnative.macos", category: "history")

    init(
        settings: AppSettings, repository: HistoryPersistence,
        now: @escaping () -> Date = Date.init, maintenanceInterval: TimeInterval? = 60
    ) {
        self.settings = settings
        self.repository = repository
        self.now = now
        do {
            items = try repository.load().map { item in
                var item = item
                // Older versions also treated a URL followed by a note as one address.
                if item.linkURL != nil {
                    item.kind = .link
                } else if item.kind == .link {
                    item.kind = item.text?.detectedClipboardKind ?? .text
                }
                return item
            }
            lastCaptureOrder = items.lazy.compactMap(\.captureOrder).max() ?? 0
        } catch { report(error) }
        applyRetentionPolicy()
        settingsSubscription = settings.$retentionDays.combineLatest(settings.$maximumItems)
            .dropFirst().receive(on: DispatchQueue.main).sink { [weak self] _ in
                self?.applyRetentionPolicy()
            }
        if let maintenanceInterval {
            let timer = Timer(timeInterval: maintenanceInterval, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.applyRetentionPolicy() }
            }
            RunLoop.main.add(timer, forMode: .common)
            maintenanceTimer = timer
        }
    }

    @discardableResult
    func add(_ item: ClipboardItem) -> UUID {
        var item = item
        var updated = items
        if let index = updated.firstIndex(where: {
            guard $0.contentHash == item.contentHash, $0.kind == item.kind else { return false }
            // The normalized hash ignores indentation. Keep the exact pinned text.
            // Image text is derived by OCR and is independent of the copied bytes.
            return !$0.isPinned || $0.kind == .image || $0.text == item.text
        }) {
            let existing = updated.remove(at: index)
            item.id = existing.id
            item.isPinned = existing.isPinned
            item.customName = existing.customName
            item.useCount = existing.useCount
            item.lastUsedAt = existing.lastUsedAt
            // Preserve completed OCR when the same image is captured again.
            if item.kind == .image, item.text == nil {
                item.text = existing.text
                item.recognitionCompleted = existing.recognitionCompleted
            }
        }
        // A document may contain any decodable counter. Compact it before incrementing at the limit.
        if lastCaptureOrder == .max {
            let ordered = updated.indices.sorted { HistoryPolicy.capturedLater(updated[$1], updated[$0]) }
            for (rank, index) in ordered.enumerated() { updated[index].captureOrder = UInt64(rank + 1) }
            lastCaptureOrder = UInt64(ordered.count)
        }
        lastCaptureOrder += 1
        item.captureOrder = lastCaptureOrder
        updated.append(item)
        items = retained(updated)
        scheduleSave()
        return item.id
    }

    /// Returns false only when unpinning would remove the entry and requires confirmation.
    @discardableResult
    func togglePin(_ id: UUID, confirmRemoval: Bool = false) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return true }
        let wasPinned = items[index].isPinned
        if confirmRemoval && !wasPinned { return true }
        var updated = items
        updated[index].isPinned.toggle()
        let remaining = retained(updated)
        if wasPinned && !confirmRemoval && !remaining.contains(where: { $0.id == id }) { return false }
        // Publish pin state and its final ordering together, without exposing an
        // intermediate unsorted snapshot to selection and lazy-list observers.
        items = remaining
        scheduleSave()
        return true
    }

    func rename(_ id: UUID, to name: String?) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        let cleaned = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        items[index].customName = cleaned?.isEmpty == false ? cleaned : nil
        scheduleSave()
    }

    func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        scheduleSave()
    }

    func clearUnpinned() {
        items.removeAll { !$0.isPinned }
        scheduleSave()
    }

    func applyRetentionPolicy() {
        let remaining = retained(items)
        guard remaining != items else { return }
        items = remaining
        scheduleSave()
    }

    func markUsed(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var updated = items
        updated[index].lastUsedAt = now()
        if updated[index].useCount < .max { updated[index].useCount += 1 }
        snapshot = Snapshot(items: updated, usageIndex: index)
        scheduleSave()
    }

    func updateRecognizedText(_ text: String?, id: UUID, contentHash: String) {
        guard let index = items.firstIndex(where: { $0.id == id && $0.contentHash == contentHash }) else { return }
        guard items[index].recognitionCompleted != true || items[index].text != text else { return }
        var item = items[index]
        item.text = text
        item.recognitionCompleted = true
        items[index] = item
        scheduleSave()
    }

    func flush() throws {
        do { try repository.flush() } catch { report(error); throw error }
    }

    func stopMaintenance() { maintenanceTimer?.invalidate() }

    private func retained(_ items: [ClipboardItem]) -> [ClipboardItem] {
        HistoryPolicy.retained(
            items, days: settings.retentionDays,
            maximum: settings.maximumItems, now: now())
    }

    private func scheduleSave() {
        revision += 1
        let revision = revision
        repository.save(items) { [weak self] result in
            Task { @MainActor in
                guard let self, self.revision == revision else { return }
                switch result {
                case .success(let persisted):
                    // A metadata-only save shouldn't rebuild every search result and row.
                    if self.items != persisted { self.items = persisted }
                    self.storageError = nil
                case .failure(let error): self.report(error)
                }
            }
        }
    }

    private func report(_ error: Error) {
        storageError = error.localizedDescription
        logger.error("History storage failed; details are available in the application.")
    }

    isolated deinit { maintenanceTimer?.invalidate() }
}
