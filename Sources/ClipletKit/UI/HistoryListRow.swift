import Foundation

enum HistorySection: String, CaseIterable {
    case pinned = "Pinned", future = "Future", today = "Today", yesterday = "Yesterday", earlier = "Earlier"
}

enum HistoryListRow: Hashable, Identifiable {
    case header(HistorySection)
    case item(UUID)

    var id: Self { self }

    static func make(_ items: [ClipboardItem], now: Date = Date(), calendar: Calendar = .current) -> [Self] {
        let today = calendar.startOfDay(for: now)
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        var groups: [HistorySection: [Self]] = [:]
        for item in items {
            let section: HistorySection
            if item.isPinned {
                section = .pinned
            } else if item.createdAt >= tomorrow {
                // A clock correction can leave records ahead of today in the sorted history.
                section = .future
            } else if item.createdAt >= today {
                section = .today
            } else if item.createdAt >= yesterday {
                section = .yesterday
            } else {
                section = .earlier
            }
            groups[section, default: []].append(.item(item.id))
        }
        return HistorySection.allCases.flatMap { section -> [Self] in
            guard let items = groups[section] else { return [] }
            return [.header(section)] + items
        }
    }
}
