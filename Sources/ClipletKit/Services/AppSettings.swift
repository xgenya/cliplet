import Foundation
import ServiceManagement

@MainActor
final class AppSettings: ObservableObject {
    static let shared: AppSettings = {
        if UIPreview.enabled {
            let defaults = UserDefaults(suiteName: "Cliplet.UIPreview")!
            defaults.removePersistentDomain(forName: "Cliplet.UIPreview")
            defaults.set("zh-Hans", forKey: "appLanguage")
            return AppSettings(defaults: defaults)
        }
        return AppSettings(defaults: AppEnvironment.current.defaults)
    }()

    private enum Key {
        static let isPaused = "isPaused"
        static let retentionDays = "retentionDays"
        static let maximumItems = "maximumItems"
        static let pasteAutomatically = "pasteAutomatically"
        static let preferPlainText = "preferPlainText"
        static let excludedBundleIDs = "excludedBundleIDs"
        static let hotkeyKeyCode = "hotkeyKeyCode"
        static let hotkeyModifiers = "hotkeyModifiers"
        static let hotkeyKeyEquivalent = "hotkeyKeyEquivalent"
        static let hotkeyKeyDisplay = "hotkeyKeyDisplay"
        static let panelLegibility = "panelLegibility"
        static let panelUnrestrictedGlass = "panelUnrestrictedGlass"
        static let panelAnimation = "panelAnimation"
    }

    @Published var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: "appLanguage") }
    }
    @Published var isPaused: Bool { didSet { defaults.set(isPaused, forKey: Key.isPaused) } }
    @Published var retentionDays: Int { didSet { saveLimit(retentionDays, forKey: Key.retentionDays) } }
    @Published var maximumItems: Int { didSet { saveLimit(maximumItems, forKey: Key.maximumItems) } }
    @Published var pasteAutomatically: Bool {
        didSet { defaults.set(pasteAutomatically, forKey: Key.pasteAutomatically) }
    }
    @Published var preferPlainText: Bool { didSet { defaults.set(preferPlainText, forKey: Key.preferPlainText) } }
    @Published var globalHotkey: GlobalHotkey {
        didSet {
            defaults.set(Int(globalHotkey.keyCode), forKey: Key.hotkeyKeyCode)
            defaults.set(Int(globalHotkey.carbonModifiers), forKey: Key.hotkeyModifiers)
            defaults.set(globalHotkey.keyEquivalent, forKey: Key.hotkeyKeyEquivalent)
            defaults.set(globalHotkey.keyDisplay, forKey: Key.hotkeyKeyDisplay)
        }
    }
    /// 0 is the standard glass panel; 1 adds the strongest legibility tint.
    @Published var panelLegibility: Double {
        didSet { defaults.set(panelLegibility, forKey: Key.panelLegibility) }
    }
    /// Extends the slider to the clear glass variant and a fully opaque tint.
    @Published var panelUnrestrictedGlass: Bool {
        didSet { defaults.set(panelUnrestrictedGlass, forKey: Key.panelUnrestrictedGlass) }
    }
    @Published var panelAnimation: PanelAnimation {
        didSet { defaults.set(panelAnimation.rawValue, forKey: Key.panelAnimation) }
    }
    @Published private(set) var hotkeyRegistrationSucceeded = true
    @Published private(set) var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    private(set) var excludedBundleIDs: Set<String>
    @Published var excludedBundleIDsText: String {
        didSet {
            let values = Self.parseExclusions(excludedBundleIDsText)
            excludedBundleIDs = Set(values)
            defaults.set(values, forKey: Key.excludedBundleIDs)
        }
    }

    private let defaults: UserDefaults
    private static let defaultRetentionDays = 90
    private static let defaultMaximumItems = 10_000
    private static let defaultExclusions = [
        "com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password",
        "com.agilebits.onepassword7", "com.bitwarden.desktop", "com.lastpass.LastPass",
    ]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        defaults.register(defaults: [
            Key.retentionDays: Self.defaultRetentionDays,
            Key.maximumItems: Self.defaultMaximumItems,
            Key.pasteAutomatically: true,
            Key.preferPlainText: false,
            Key.panelLegibility: 0.0,
            Key.panelAnimation: PanelAnimation.spotlight.rawValue,
            Key.hotkeyKeyCode: Int(GlobalHotkey.defaultValue.keyCode),
            Key.hotkeyModifiers: Int(GlobalHotkey.defaultValue.carbonModifiers),
            Key.hotkeyKeyEquivalent: GlobalHotkey.defaultValue.keyEquivalent,
            Key.hotkeyKeyDisplay: GlobalHotkey.defaultValue.keyDisplay,
            Key.excludedBundleIDs: Self.defaultExclusions,
        ])
        language = AppLanguage(rawValue: defaults.string(forKey: "appLanguage") ?? "system") ?? .system
        isPaused = defaults.bool(forKey: Key.isPaused)
        // integer(forKey:) coerces malformed values to zero, which would expire history after one day.
        retentionDays = Self.readLimit(defaults, key: Key.retentionDays, minimum: 1) ?? Self.defaultRetentionDays
        maximumItems = Self.readLimit(defaults, key: Key.maximumItems, minimum: 0) ?? Self.defaultMaximumItems
        pasteAutomatically = defaults.bool(forKey: Key.pasteAutomatically)
        preferPlainText = defaults.bool(forKey: Key.preferPlainText)
        panelLegibility = min(max(defaults.double(forKey: Key.panelLegibility), 0), 1)
        panelUnrestrictedGlass = defaults.bool(forKey: Key.panelUnrestrictedGlass)
        panelAnimation =
            PanelAnimation(rawValue: defaults.string(forKey: Key.panelAnimation) ?? "")?.resolved ?? .spotlight
        globalHotkey =
            GlobalHotkey(
                keyCode: defaults.object(forKey: Key.hotkeyKeyCode) as? Int ?? -1,
                carbonModifiers: defaults.object(forKey: Key.hotkeyModifiers) as? Int ?? 0,
                keyEquivalent: defaults.string(forKey: Key.hotkeyKeyEquivalent) ?? "",
                keyDisplay: defaults.string(forKey: Key.hotkeyKeyDisplay) ?? ""
            ) ?? .defaultValue
        let exclusions = (defaults.stringArray(forKey: Key.excludedBundleIDs) ?? Self.defaultExclusions)
            .joined(separator: "\n")
        excludedBundleIDsText = exclusions
        excludedBundleIDs = Set(Self.parseExclusions(exclusions))
    }

    private static func readLimit(_ defaults: UserDefaults, key: String, minimum: Int) -> Int? {
        guard let value = defaults.object(forKey: key) as? NSNumber,
            CFGetTypeID(value) != CFBooleanGetTypeID(), let limit = value as? Int, limit >= minimum
        else { return nil }
        return limit
    }

    private func saveLimit(_ limit: Int, forKey key: String) {
        // UserDefaults treats true and 1 as equal and may keep the old Boolean type.
        if let old = defaults.object(forKey: key) as? NSNumber, CFGetTypeID(old) == CFBooleanGetTypeID() {
            defaults.removeObject(forKey: key)
        }
        defaults.set(limit, forKey: key)
    }

    func excludes(_ identifier: String?) -> Bool {
        guard let identifier else { return false }
        return excludedBundleIDs.contains { $0.caseInsensitiveCompare(identifier) == .orderedSame }
    }

    private static func parseExclusions(_ text: String) -> [String] {
        text.split(whereSeparator: { $0.isNewline || $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            launchAtLogin = enabled
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    func setHotkeyRegistrationSucceeded(_ succeeded: Bool) {
        hotkeyRegistrationSucceeded = succeeded
    }
}
