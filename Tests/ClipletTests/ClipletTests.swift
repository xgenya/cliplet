import AppKit
import XCTest
@testable import ClipletKit

final class ClipletTests: XCTestCase {
    func testContentClassification() {
        XCTAssertEqual("https://example.com/path".detectedClipboardKind, .link)
        XCTAssertEqual("hello@example.com".detectedClipboardKind, .email)
        XCTAssertEqual("#ff006e".detectedClipboardKind, .color)
        XCTAssertEqual("hello world".detectedClipboardKind, .text)
    }

    func testNormalization() {
        XCTAssertEqual("  hello\r\nworld  ".normalizedForClipboard, "hello\nworld")
    }

    func testWebLinkWithEmailQueryOpensWithoutChangingCopiedText() {
        let url = "https://example.test/?contact=user@example.test"
        let raw = " \(url)\r\n"
        var item = fixtureItem(raw)
        item.kind = raw.detectedClipboardKind
        XCTAssertEqual(item.kind, .link)
        XCTAssertEqual(item.linkURL?.absoluteString, url)
        XCTAssertEqual(item.text, raw)
        item.kind = .email
        XCTAssertEqual(item.linkURL?.absoluteString, url)
        item.text = "user@example.test"
        XCTAssertNil(item.linkURL)
        XCTAssertEqual("https://".detectedClipboardKind, .text)
    }

    func testColorClassificationMatchesPreview() {
        let cases: [(String, UInt32)] = [
            (" #abc\n", 0xaabbccff), ("#1234", 0x11223344), ("#DEadBE", 0xdeadbeff), ("#01234567", 0x01234567),
        ]
        for (text, expected) in cases {
            XCTAssertEqual(text.detectedClipboardKind, .color)
            XCTAssertEqual(text.normalizedForClipboard.hexColorRGBA, expected)
        }
        for text in ["#12", "#12345", "#1234567", "#12345x", "#+12"] {
            XCTAssertEqual(text.detectedClipboardKind, .text)
            XCTAssertNil(text.hexColorRGBA)
        }
    }

    @MainActor
    func testExclusionsHandleMixedNewlinesAndPersistSeparateIdentifiers() throws {
        let suite = "Cliplet.Tests.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(["test.one\r\ntest.two"], forKey: "excludedBundleIDs")
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.excludedBundleIDs, ["test.one", "test.two"])
        settings.excludedBundleIDsText = " test.one\r\ntest.two\rtest.three, test.four\n \n"
        let expected = ["test.one", "test.two", "test.three", "test.four"]
        XCTAssertEqual(defaults.stringArray(forKey: "excludedBundleIDs"), expected)
        XCTAssertEqual(AppSettings(defaults: defaults).excludedBundleIDs, Set(expected))
    }

    func testHashIsStableAndSensitiveToContent() {
        let one = ClipboardItem.hash(parts: [Data("one".utf8)])
        XCTAssertEqual(one, ClipboardItem.hash(parts: [Data("one".utf8)]))
        XCTAssertNotEqual(one, ClipboardItem.hash(parts: [Data("two".utf8)]))
    }

    func testDefaultGlobalHotkeyIsOptionV() {
        let shortcut = GlobalHotkey.defaultValue
        XCTAssertEqual(shortcut.displayString, "⌥V")
        XCTAssertEqual(shortcut.keyEquivalent, "v")
        XCTAssertTrue(shortcut.appKitModifiers.contains(.option))
        XCTAssertEqual(shortcut.appKitModifiers.intersection([.command, .control, .shift]), [])
    }

    func testRecordedShortcutRequiresNonShiftModifier() {
        func event(_ flags: NSEvent.ModifierFlags) -> NSEvent? {
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0)
        }
        XCTAssertNil(event([]).flatMap(GlobalHotkey.init(event:)))
        XCTAssertNil(event(.shift).flatMap(GlobalHotkey.init(event:)))
        XCTAssertNotNil(event([.shift, .option]).flatMap(GlobalHotkey.init(event:)))
        XCTAssertNotNil(event(.command).flatMap(GlobalHotkey.init(event:)))
    }

    @MainActor
    func testPasteKeyCodeResolvesInCurrentLayout() {
        XCTAssertNotNil(PasteService.commandKeyCode(for: "v"))
    }
}

@MainActor
final class LocalizationTests: XCTestCase {
    func testLanguageResolutionAndFallback() {
        XCTAssertEqual(AppLanguage.system.resolvedIdentifier(preferredLanguages: ["zh-CN", "en"]), "zh-Hans")
        XCTAssertEqual(AppLanguage.system.resolvedIdentifier(preferredLanguages: ["fr-FR"]), "en")
        XCTAssertEqual(AppLanguage.system.resolvedIdentifier(preferredLanguages: []), "en")
        XCTAssertEqual(AppLanguage.english.resolvedIdentifier(preferredLanguages: ["zh-CN"]), "en")
        XCTAssertEqual(L10n.tr("Copy to Clipboard", language: .simplifiedChinese), "复制到剪贴板")
        XCTAssertEqual(L10n.tr("Copy to Clipboard", language: .english), "Copy to Clipboard")
        XCTAssertEqual(L10n.tr("missing.key", language: .simplifiedChinese), "missing.key")
    }

    func testCatalogsHaveMatchingKeysAndFormatArguments() throws {
        func catalog(_ identifier: String) throws -> [String: String] {
            let bundle = L10n.bundle(for: identifier)
            XCTAssertEqual(bundle.bundleURL.pathExtension, "lproj", "Must resolve the requested language bundle")
            XCTAssertEqual(
                bundle.bundleURL.deletingPathExtension().lastPathComponent.lowercased(), identifier.lowercased())
            let url = try XCTUnwrap(
                bundle.url(forResource: "Localizable", withExtension: "strings"))
            let data = try Data(contentsOf: url)
            return try XCTUnwrap(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: String])
        }
        let english = try catalog("en")
        let chinese = try catalog("zh-Hans")
        XCTAssertGreaterThan(english.count, 100)
        XCTAssertEqual(Set(english.keys), Set(chinese.keys))
        let pattern = try NSRegularExpression(pattern: "%[@d]")
        func arguments(_ value: String) -> [String] {
            pattern.matches(in: value, range: NSRange(value.startIndex..., in: value)).map {
                String(value[Range($0.range, in: value)!])
            }
        }
        for (key, value) in english {
            let translation = try XCTUnwrap(chinese[key])
            XCTAssertFalse(translation.isEmpty, key)
            XCTAssertEqual(arguments(value), arguments(translation), key)
        }
    }
}
