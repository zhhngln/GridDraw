import XCTest
@testable import GridDrawCore

final class AppRuleStoreTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        super.setUp()
        suiteName = "GridDrawTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        super.tearDown()
    }

    func testSaveLookupAndReplaceRule() {
        let store = AppRuleStore(defaults: defaults)
        let first = AppRule(
            bundleIdentifier: "com.apple.Safari",
            displayName: "Safari",
            displayID: 1,
            span: GridSpan(colStart: 0, colEnd: 2, rowStart: 0, rowEnd: 1)
        )
        store.save(first)
        XCTAssertEqual(store.rule(for: "com.apple.Safari"), first)

        let updated = AppRule(
            bundleIdentifier: "com.apple.Safari",
            displayName: "Safari",
            displayID: 7,
            span: GridSpan(colStart: 3, colEnd: 5, rowStart: 2, rowEnd: 3)
        )
        store.save(updated)
        XCTAssertEqual(store.all().count, 1)
        XCTAssertEqual(store.rule(for: "com.apple.Safari")?.displayID, 7)
        XCTAssertEqual(store.rule(for: "com.apple.Safari")?.span.colStart, 3)
    }

    func testDeleteRemovesOnlyThatApp() {
        let store = AppRuleStore(defaults: defaults)
        store.save(AppRule(bundleIdentifier: "com.apple.Safari", displayName: "Safari", displayID: 1, span: GridSpan(colStart: 0, colEnd: 1, rowStart: 0, rowEnd: 0)))
        store.save(AppRule(bundleIdentifier: "com.apple.finder", displayName: "Finder", displayID: 1, span: GridSpan(colStart: 2, colEnd: 3, rowStart: 1, rowEnd: 2)))
        store.delete(bundleIdentifier: "com.apple.Safari")
        XCTAssertNil(store.rule(for: "com.apple.Safari"))
        XCTAssertEqual(store.rule(for: "com.apple.finder")?.displayName, "Finder")
        XCTAssertEqual(store.all().map(\.bundleIdentifier), ["com.apple.finder"])
    }

    func testRulesPersistAcrossStoreInstances() {
        let store = AppRuleStore(defaults: defaults)
        store.save(AppRule(bundleIdentifier: "com.apple.TextEdit", displayName: "TextEdit", displayID: 2, span: GridSpan(colStart: 1, colEnd: 4, rowStart: 0, rowEnd: 2)))

        let reloaded = AppRuleStore(defaults: defaults)
        let rule = reloaded.rule(for: "com.apple.TextEdit")
        XCTAssertEqual(rule?.span, GridSpan(colStart: 1, colEnd: 4, rowStart: 0, rowEnd: 2))
        XCTAssertEqual(rule?.displayID, 2)
    }

    func testMissingBundleReturnsNil() {
        let store = AppRuleStore(defaults: defaults)
        XCTAssertNil(store.rule(for: "com.example.missing"))
        XCTAssertTrue(store.all().isEmpty)
    }
}
