import Foundation
import XCTest
import GridDrawCore

final class AppPreferencesTests: XCTestCase {
    private let suiteName = "GridDrawTests.\(UUID().uuidString)"
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testFreshInstallStartsWithGuideAndDefaultShortcuts() {
        let preferences = AppPreferences(defaults: defaults)
        XCTAssertFalse(preferences.hasCompletedOnboarding)
        XCTAssertFalse(preferences.autoSnapEnabled)
        XCTAssertEqual(preferences.drawHotkey.displayString, "⌥⌘G")
        XCTAssertEqual(preferences.applyHotkey.displayString, "⌥⌘A")
        XCTAssertEqual(HotkeyChord.undoDefault.displayString, "⌥⌘Z")
        XCTAssertEqual(GridConfigStore(defaults: defaults).config(for: 9), GridConfig())
    }

    func testOpeningWithoutFinishingDoesNotDismissNextLaunch() {
        _ = AppPreferences(defaults: defaults)
        XCTAssertNil(defaults.object(forKey: "hasCompletedOnboarding"))
        XCTAssertFalse(AppPreferences(defaults: defaults).hasCompletedOnboarding)
    }

    func testCompletingAndReopeningGuideIsIdempotent() throws {
        let preferences = AppPreferences(defaults: defaults)
        preferences.completeOnboarding()
        let nextLaunch = AppPreferences(defaults: try XCTUnwrap(UserDefaults(suiteName: suiteName)))
        XCTAssertTrue(nextLaunch.hasCompletedOnboarding)
        nextLaunch.completeOnboarding()
        XCTAssertTrue(preferences.hasCompletedOnboarding)
        XCTAssertTrue(defaults.bool(forKey: "hasCompletedOnboarding"))
    }

    func testExistingPreferencesSurviveFirstGuideAndShortcutChanges() throws {
        let custom = HotkeyChord(keyCode: 15, option: false, shift: true)
        defaults.set(try JSONEncoder().encode(custom), forKey: "drawHotkey")
        defaults.set(true, forKey: "autoSnapEnabled")
        let preferences = AppPreferences(defaults: defaults)
        XCTAssertTrue(preferences.autoSnapEnabled)
        XCTAssertEqual(preferences.drawHotkey, custom)
        preferences.completeOnboarding()
        preferences.applyHotkey = HotkeyChord(keyCode: 2)
        preferences.autoSnapEnabled = false
        let reloaded = AppPreferences(defaults: defaults)
        XCTAssertEqual(reloaded.drawHotkey, custom)
        XCTAssertEqual(reloaded.applyHotkey, HotkeyChord(keyCode: 2))
        XCTAssertFalse(reloaded.autoSnapEnabled)
        XCTAssertTrue(reloaded.hasCompletedOnboarding)
    }

    func testMalformedHotkeyFallsBackWithoutLosingOtherSettings() {
        defaults.set(Data([0xff]), forKey: "applyHotkey")
        let preferences = AppPreferences(defaults: defaults)
        preferences.drawHotkey = HotkeyChord(keyCode: 13)
        XCTAssertEqual(preferences.applyHotkey, .applyDefault)
        XCTAssertEqual(preferences.drawHotkey.keyCode, 13)
    }

    func testSpacingRoundTripsIndependentlyForTwoScreens() {
        let store = GridConfigStore(defaults: defaults)
        let flush = GridConfig(columns: 8, rows: 6, margin: 0, gap: 0)
        let inset = GridConfig(columns: 6, rows: 4, margin: 48, gap: 24)
        store.set(flush, for: 13)
        store.set(inset, for: 42)
        let reloaded = GridConfigStore(defaults: defaults)
        XCTAssertEqual(reloaded.config(for: 13), flush)
        XCTAssertEqual(reloaded.config(for: 42), inset)
        XCTAssertEqual(reloaded.config(for: 77), GridConfig())
    }

    func testLegacyMigrationPreservesCustomMarginsAndRunsOnlyOnce() throws {
        let custom = GridConfig(columns: 12, rows: 8, margin: 16, gap: 4)
        let saved = ["1": GridConfig.legacyDefault, "2": custom]
        defaults.set(try JSONEncoder().encode(saved), forKey: "gridConfigs")
        let migrated = GridConfigStore(defaults: defaults)
        XCTAssertEqual(migrated.config(for: 1), GridConfig())
        XCTAssertEqual(migrated.config(for: 2), custom)
        migrated.set(.legacyDefault, for: 1)
        XCTAssertEqual(GridConfigStore(defaults: defaults).config(for: 1), .legacyDefault)
    }
}
