import Combine
import Foundation

@MainActor
final class ClipboardViewState: ObservableObject {
    @Published var query = "" { didSet { refresh(store.items) } }
    @Published var filter: ClipboardKind? { didSet { refresh(store.items) } }
    @Published var selectedID: UUID? {
        didSet {
            guard oldValue != selectedID else { return }
            if showActions { showActions = false }
            if writeFailed { writeFailed = false }
        }
    }
    @Published var showActions = false
    @Published var continuousPaste = false
    @Published private(set) var writeFailed = false
    private(set) var actionPresentationID = UUID()
    /// Changes each time the panel opens, so the view can play its entrance.
    @Published private(set) var panelPresentationCount = 0
    @Published private(set) var visibleItems: [ClipboardItem] = []
    @Published private(set) var listRows: [HistoryListRow] = []
    private var itemIndices: [UUID: Int] = [:]
    private let store: ClipboardStore
    private var subscription: AnyCancellable?
    private var calendarSubscription: AnyCancellable?

    init(store: ClipboardStore) {
        self.store = store
        refresh(store.items)
        subscription = store.$snapshot.dropFirst().sink { [weak self] in self?.apply($0) }
        calendarSubscription = NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
            .receive(on: RunLoop.main).sink { [weak self] _ in
                guard let self else { return }
                self.listRows = HistoryListRow.make(self.visibleItems)
            }
    }

    var selectedItem: ClipboardItem? {
        selectedID.flatMap(item(for:)) ?? visibleItems.first
    }

    func item(for id: UUID) -> ClipboardItem? {
        itemIndices[id].map { visibleItems[$0] }
    }

    var hasActiveSearch: Bool { filter != nil || !query.normalizedForClipboard.isEmpty }

    func notePanelPresented() {
        if writeFailed { writeFailed = false }
        panelPresentationCount += 1
    }

    enum Dismissal { case close, lostFocus, didWrite }

    /// Only an explicit close ends a continuous paste session. Keep the query and selection intact.
    func requestDismissal(_ reason: Dismissal) -> Bool {
        if showActions { showActions = false }
        if reason == .didWrite && writeFailed { writeFailed = false }
        guard continuousPaste else { return true }
        guard reason == .close else { return false }
        continuousPaste = false
        return true
    }

    func noteWriteFailure() {
        if showActions { showActions = false }
        writeFailed = true
    }

    func toggleActions() {
        if showActions {
            showActions = false
        } else if let item = selectedItem {
            if selectedID != item.id { selectedID = item.id }
            actionPresentationID = UUID()
            showActions = true
        }
    }

    /// A dismissed menu can still receive a shortcut during its exit animation.
    func consumeAction(for id: UUID, presentation: UUID) -> Bool {
        guard showActions, actionPresentationID == presentation, selectedID == id, itemIndices[id] != nil else {
            return false
        }
        showActions = false
        return true
    }

    func select(offset: Int) {
        guard !visibleItems.isEmpty else { selectedID = nil; return }
        let current = selectedID.flatMap { itemIndices[$0] } ?? 0
        selectedID = visibleItems[min(max(current + offset, 0), visibleItems.count - 1)].id
    }

    func cycleFilter() {
        let options: [ClipboardKind?] = [nil] + ClipboardKind.allCases.map(Optional.some)
        let index = options.firstIndex(where: { $0 == filter }) ?? 0
        filter = options[(index + 1) % options.count]
    }

    private func apply(_ snapshot: ClipboardStore.Snapshot) {
        guard let index = snapshot.usageIndex else {
            refresh(snapshot.items, keepingPosition: true)
            return
        }
        // Usage does not change matches, order or date headers. Reuse the array for a full match.
        if visibleItems.count == snapshot.items.count {
            visibleItems = snapshot.items
        } else if let visibleIndex = itemIndices[snapshot.items[index].id] {
            visibleItems[visibleIndex] = snapshot.items[index]
        }
    }

    private func refresh(_ items: [ClipboardItem], keepingPosition: Bool = false) {
        let previousIndex = keepingPosition ? selectedID.flatMap { itemIndices[$0] } : nil
        visibleItems = HistoryPolicy.matching(items, query: query, kind: filter)
        itemIndices = Dictionary(
            visibleItems.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: { first, _ in first })
        listRows = HistoryListRow.make(visibleItems)
        if let previousIndex, let selectedID, itemIndices[selectedID] == nil {
            // Deleting a row selects its successor, or the previous row at the end of the list.
            self.selectedID = visibleItems.prefix(previousIndex + 1).last?.id
        } else if selectedID.flatMap({ itemIndices[$0] }) == nil {
            selectedID = visibleItems.first?.id
        }
        if visibleItems.isEmpty { showActions = false }
    }
}
