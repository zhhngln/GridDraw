import Foundation
import XCTest
import GridDrawCore

final class RuleReliabilityTests: XCTestCase {
    private let suite = "GridDrawTests.\(UUID().uuidString)"
    private var defaults: UserDefaults!
    private let span = GridSpan(colStart: 1, colEnd: 2, rowStart: 0, rowEnd: 3)

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testDuplicateBundleIDsAndCaseVariantsKeepLastValidEntry() throws {
        let first = AppRule(bundleIdentifier: "com.example.Editor", displayName: "Editor", displayID: 1, span: span)
        var last = first
        last.bundleIdentifier = "com.example.editor"
        last.displayID = 2
        let raw = try JSONEncoder().encode([first, first, last])
        defaults.set(raw, forKey: "appRules")
        let store = AppRuleStore(defaults: defaults)
        XCTAssertEqual(store.all(), [last])
        XCTAssertEqual(store.rule(for: "COM.EXAMPLE.EDITOR"), last)
        XCTAssertEqual(defaults.data(forKey: "appRulesBackup"), raw)
        store.delete(bundleIdentifier: first.bundleIdentifier)
        XCTAssertTrue(AppRuleStore(defaults: defaults).all().isEmpty)
    }

    func testMalformedRowsDoNotDiscardGoodRulesOrReplaceTheBackup() throws {
        let good = AppRule(bundleIdentifier: "com.example.Reader", displayName: "Reader", displayID: 2, span: span)
        var bad = good
        bad.span.colEnd = Int.max
        let raw = try JSONEncoder().encode([good, bad])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: raw) as? [Any])
        json.insert(["bad": 42], at: 1)
        let mixed = try JSONSerialization.data(withJSONObject: json)
        defaults.set(mixed, forKey: "appRules")
        let store = AppRuleStore(defaults: defaults)
        XCTAssertEqual(store.all(), [good])
        XCTAssertEqual(defaults.data(forKey: "appRulesBackup"), mixed)
        defaults.set(Data([0xff]), forKey: "appRules")
        XCTAssertTrue(AppRuleStore(defaults: defaults).all().isEmpty)
        XCTAssertEqual(defaults.data(forKey: "appRulesBackup"), mixed)
    }

    func testCorruptPayloadIsRecoverableAfterNextSave() {
        let raw = Data([0xfe, 0xff])
        defaults.set(raw, forKey: "appRules")
        let store = AppRuleStore(defaults: defaults)
        let good = AppRule(bundleIdentifier: "com.example.Reader", displayName: "Reader", displayID: 2, span: span)
        store.save(good)
        XCTAssertEqual(defaults.data(forKey: "appRulesBackup"), raw)
        XCTAssertEqual(AppRuleStore(defaults: defaults).all(), [good])
    }

    func testInvalidIdentifiersAndSpansCannotReplaceAValidRule() {
        let store = AppRuleStore(defaults: defaults)
        let good = AppRule(bundleIdentifier: "com.example.Reader", displayName: "Reader", displayID: 1, span: span)
        store.save(good)
        var invalid = good
        invalid.span.rowEnd = -1
        store.save(invalid)
        for bundle in ["", " ", "com. example"] {
            store.save(AppRule(bundleIdentifier: bundle, displayName: "Other", displayID: 3, span: span))
        }
        XCTAssertEqual(store.all(), [good])
    }

    func testEqualNamesSortByIdentifier() {
        let store = AppRuleStore(defaults: defaults)
        for id in ["b", "a"] {
            store.save(AppRule(bundleIdentifier: id, displayName: "App", displayID: 1, span: span))
        }
        XCTAssertEqual(store.all().map(\.id), ["a", "b"])
    }

    func testAutoSnapCannotDriftToADifferentProcess() {
        XCTAssertEqual(RuleTarget.select(eligible: [1, 2], activated: 2, frontmost: 1), .process(2))
        XCTAssertEqual(RuleTarget.select(eligible: [1], activated: 2, frontmost: 1), .unavailable)
    }

    func testManualAndBatchMatchingNeverGuessBetweenSiblings() {
        XCTAssertEqual(RuleTarget.select(eligible: [], activated: nil, frontmost: nil), .unavailable)
        XCTAssertEqual(RuleTarget.select(eligible: [2], activated: nil, frontmost: 1), .process(2))
        XCTAssertEqual(RuleTarget.select(eligible: [2, 1], activated: nil, frontmost: 1), .process(1))
        XCTAssertEqual(RuleTarget.select(eligible: [1, 2], activated: nil, frontmost: 9), .ambiguous)
    }
}
