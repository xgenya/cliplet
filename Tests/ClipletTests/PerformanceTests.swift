import XCTest
@testable import ClipletKit

/// Opt-in, release-mode measurements. CI archives the report rather than imposing
/// a machine-dependent wall-clock threshold on developer laptops.
final class PerformanceTests: XCTestCase {
    @MainActor
    func testRepeatedPasteWithTenThousandSearchResults() async throws {
        let (settings, cleanup) = isolatedSettings()
        defer { cleanup() }
        let items = (0..<10_000).map { fixtureItem("Sample clipboard entry \($0)") }
        let store = ClipboardStore(
            settings: settings, repository: MemoryHistoryRepository(items: items), maintenanceInterval: nil)
        let state = ClipboardViewState(store: store)
        state.query = "clipboard"
        let item = try XCTUnwrap(state.selectedItem)
        measure(metrics: [XCTClockMetric()]) {
            store.markUsed(item.id)
        }
        XCTAssertEqual(state.visibleItems.count, items.count)
        XCTAssertEqual(state.selectedItem?.useCount, store.items.first?.useCount)
    }

    func testGroupTenThousandHistoryRows() throws {
        // The most recent entry is pinned. Use noon so Today also has unpinned rows.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 1, day: 15, hour: 12)))
        let items = (0..<10_000).map {
            fixtureItem("Entry \($0)", date: now.addingTimeInterval(-Double($0 * 60)), pinned: $0 % 97 == 0)
        }
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            XCTAssertEqual(HistoryListRow.make(items, now: now, calendar: calendar).count, 10_004)
        }
    }

    func testSearchTenThousandEntries() {
        let items = (0..<10_000).map { fixtureItem("synthetic clipboard entry \($0)") }
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            for (query, count) in [("entry 99", 111), ("not found", 0), ("synthetic", 10_000)] {
                XCTAssertEqual(HistoryPolicy.matching(items, query: query, kind: nil).count, count)
            }
        }
    }

    func testSearchTenThousandMixedLanguageEntries() {
        let paragraph = String(repeating: "剪贴板历史内容，包含中文和英文 Sample Text。", count: 8)
        let items = (0..<10_000).map { fixtureItem("\(paragraph)编号 \($0)") }
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            XCTAssertEqual(HistoryPolicy.matching(items, query: "编号 99", kind: nil).count, 111)
        }
    }

    func testLoadImageHeavyHistoryWithoutLoadingPayloads() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Cliplet-performance-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let repository = HistoryRepository(directory: directory)
        _ = try repository.load()
        let items = (0..<200).map { fixtureItem(image: Data(repeating: UInt8($0), count: 256 * 1_024)) }
        repository.save(items) { _ in }
        try repository.flush()
        measure(metrics: [XCTClockMetric(), XCTMemoryMetric()]) {
            do {
                let loaded = try HistoryRepository(directory: directory).load()
                XCTAssertEqual(loaded.count, 200)
                XCTAssertTrue(loaded.allSatisfy { $0.imageData == nil && $0.payloadReferences?["image"] != nil })
            } catch { XCTFail("Metadata load failed: \(error)") }
        }
    }
}
