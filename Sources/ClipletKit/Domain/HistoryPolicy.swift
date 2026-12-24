import Foundation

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
        let multiline = needle.contains("\n")
        return items.filter { item in
            guard kind == nil || item.kind == kind else { return false }
            if needle.isEmpty { return true }
            let text = item.searchableText
            let haystack = multiline ? text.replacingOccurrences(of: "\r\n", with: "\n") : text
            return haystack.localizedLowercase.contains(needle)
        }
    }
}
