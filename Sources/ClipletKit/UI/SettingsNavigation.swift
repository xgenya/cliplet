import Foundation

enum SettingsTab: String, CaseIterable, Identifiable {
    case about = "About"
    case general = "General"
    case clipboard = "Clipboard"
    case history = "History"
    case privacy = "Privacy"

    var id: Self { self }

    @MainActor var title: String { L10n.tr(rawValue) }

    // Search the labels in the settings window only. Never index clipboard contents
    // or the user's list of excluded apps.
    private var searchLabels: [String] {
        switch self {
        case .about: ["About Cliplet", "Version", "On-device Storage", "No Analytics"]
        case .general:
            [
                "Language", "Launch at Login", "Global Shortcut", "Panel", "Liquid Glass",
                "Unrestricted Adjustment", "Open Animation",
            ]
        case .clipboard: ["Record Clipboard History", "Paste to Active App", "Prefer Plain Text"]
        case .history:
            [
                "Retention", "Keep History For", "Unlimited Entries", "Maximum Entries", "Storage",
                "Clear History…",
            ]
        case .privacy:
            [
                "Accessibility", "Automatic Paste Permission", "Excluded Applications", "Add Application…",
                "Remove Exclusion", "Advanced", "Excluded application bundle identifiers",
            ]
        }
    }

    struct Match: Identifiable, Equatable {
        let tab: SettingsTab
        let subtitle: String?
        var id: SettingsTab { tab }
    }

    @MainActor
    static func matches(for searchText: String, language: AppLanguage) -> [Match] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ key: String) -> Bool {
            key.localizedStandardContains(query)
                || L10n.tr(key, language: .simplifiedChinese).localizedStandardContains(query)
        }

        // Category names take priority over incidental matches, e.g. History
        // before Clipboard > Record Clipboard History.
        var categories: [Match] = []
        var settings: [Match] = []
        for tab in allCases {
            if query.isEmpty || matches(tab.rawValue) {
                categories.append(Match(tab: tab, subtitle: nil))
            } else if let label = tab.searchLabels.first(where: matches) {
                settings.append(Match(tab: tab, subtitle: L10n.tr(label, language: language)))
            }
        }
        return categories + settings
    }
}

/// Sidebar selections create history entries. Moving back or forward only changes the cursor.
struct SettingsNavigation {
    private var path: [SettingsTab] = [.general]
    private var index = 0

    var current: SettingsTab { path[index] }
    var canGoBack: Bool { index > 0 }
    var canGoForward: Bool { index + 1 < path.count }

    mutating func select(_ tab: SettingsTab) {
        guard current != tab else { return }
        path.removeSubrange((index + 1)...)
        path.append(tab)
        index += 1
    }

    mutating func goBack() {
        if canGoBack { index -= 1 }
    }

    mutating func goForward() {
        if canGoForward { index += 1 }
    }
}
