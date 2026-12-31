import XCTest

@testable import ClipletKit

@MainActor
final class SettingsNavigationTests: XCTestCase {
    func testHistoryIgnoresRepeatSelectionsAndOnlyTrimsForwardPathWhenBranching() {
        var navigation = SettingsNavigation()
        navigation.goBack()
        XCTAssertEqual(navigation.current, .general)
        XCTAssertFalse(navigation.canGoBack)
        XCTAssertFalse(navigation.canGoForward)
        navigation.select(.privacy)
        navigation.select(.history)
        navigation.goBack()
        navigation.select(.privacy)
        XCTAssertTrue(navigation.canGoForward)
        navigation.goForward()
        navigation.goForward()
        XCTAssertEqual(navigation.current, .history)
        navigation.goBack()
        navigation.select(.about)
        XCTAssertFalse(navigation.canGoForward)
        navigation.goBack()
        XCTAssertEqual(navigation.current, .privacy)
        navigation.goBack()
        XCTAssertEqual(navigation.current, .general)
        XCTAssertFalse(navigation.canGoBack)
    }

    func testSearchPrefersCategoryTitlesAndReturnsOneRowPerPane() {
        let matches = SettingsTab.matches(for: "  hIStOry  ", language: .english)
        XCTAssertEqual(matches.map(\.tab), [.history, .clipboard])
        XCTAssertNil(matches.first?.subtitle)
        XCTAssertEqual(matches.last?.subtitle, "Record Clipboard History")
        XCTAssertEqual(SettingsTab.matches(for: "历史", language: .simplifiedChinese).map(\.tab), [.history, .clipboard])
        XCTAssertEqual(SettingsTab.matches(for: "application", language: .english).map(\.tab), [.privacy])
    }

    func testSearchFindsControlsUsingEitherLanguageAndShowsLocalizedDescriptions() {
        let glass = SettingsTab.matches(for: "玻璃", language: .english)
        XCTAssertEqual(glass, [.init(tab: .general, subtitle: "Liquid Glass")])
        let access = SettingsTab.matches(for: "accessibility", language: .simplifiedChinese)
        XCTAssertEqual(access, [.init(tab: .privacy, subtitle: "辅助功能")])
        let version = SettingsTab.matches(for: "Version", language: .simplifiedChinese)
        XCTAssertEqual(version, [.init(tab: .about, subtitle: "版本")])
        let exclusions = SettingsTab.matches(for: "exclude", language: .simplifiedChinese)
        XCTAssertEqual(exclusions, [.init(tab: .privacy, subtitle: "排除的应用")])
    }

    func testEmptyQueryRestoresSidebarAndNoMatchesLeaveItEmpty() {
        let empty = SettingsTab.matches(for: " \n  ", language: .english)
        XCTAssertEqual(empty.map(\.tab), SettingsTab.allCases)
        XCTAssertTrue(empty.allSatisfy { $0.subtitle == nil })
        XCTAssertTrue(SettingsTab.matches(for: "unrelated search", language: .english).isEmpty)
    }
}
