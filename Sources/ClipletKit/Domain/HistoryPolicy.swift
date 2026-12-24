import Foundation
import Synchronization

/// Pure history rules: independent of windows, preferences storage and the clock.
enum HistoryPolicy {
    static func retained(_ items: [ClipboardItem], days: Int, maximum: Int, now: Date) -> [ClipboardItem] {
        let cutoff = Calendar.current.date(byAdding: .day, value: -max(days, 1), to: now) ?? now
        var retained = items.filter { $0.isPinned || $0.createdAt >= cutoff }
        // A clock correction can leave older copies dated in the future. Evict by
        // capture order, while keeping calendar groups and keyboard order aligned.
        if maximum > 0, retained.count > maximum {
            let pinCount = retained.count(where: \.isPinned)
            retained.sort {
                if $0.isPinned != $1.isPinned { return $0.isPinned }
                return capturedLater($0, $1)
            }
            retained.removeLast(retained.count - max(maximum, pinCount))
        }
        retained.sort {
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            if $0.createdAt != $1.createdAt { return $0.createdAt > $1.createdAt }
            return capturedLater($0, $1)
        }
        return retained
    }

    static func capturedLater(_ lhs: ClipboardItem, _ rhs: ClipboardItem) -> Bool {
        let left = lhs.captureOrder ?? 0
        let right = rhs.captureOrder ?? 0
        if left != right { return left > right }
        if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    static func matching(_ items: [ClipboardItem], query: String, kind: ClipboardKind?) -> [ClipboardItem] {
        let needle = query.normalizedForClipboard.localizedLowercase
        if needle.isEmpty {
            guard let kind else { return items }
            return items.filter { $0.kind == kind }
        }
        let multiline = needle.contains("\n")
        @Sendable func matches(_ item: ClipboardItem) -> Bool {
            guard kind == nil || item.kind == kind else { return false }
            let text = item.searchableText
            let haystack = multiline ? text.replacingOccurrences(of: "\r\n", with: "\n") : text
            return haystack.localizedLowercase.contains(needle)
        }

        // Keep small searches serial. For large histories, filter contiguous ranges
        // independently and join in history order, regardless of completion order.
        let partitions = min(8, items.count / 1_000)
        guard partitions > 1 else { return items.filter(matches) }
        let results = Mutex(Array(repeating: [ClipboardItem](), count: partitions))
        DispatchQueue.concurrentPerform(iterations: partitions) { index in
            let lower = items.count * index / partitions
            let upper = items.count * (index + 1) / partitions
            let batch = items[lower..<upper].filter(matches)
            results.withLock { $0[index] = batch }
        }
        return results.withLock { $0.flatMap { $0 } }
    }
}
