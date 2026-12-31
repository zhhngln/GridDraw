import Foundation
import XCTest
import GridDrawCore

final class GridDensityTests: XCTestCase {
    private let suite = "GridDrawTests.\(UUID().uuidString)"
    private var defaults: UserDefaults!
    private let desktop = ScreenRect(x: -2400, y: 60, width: 2400, height: 1800)

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testNewAndExistingChoicesAreUniqueWithUnchangedDefault() {
        let names = GridConfig.presets.map(\.name)
        XCTAssertEqual(Set(names).count, names.count)
        for name in ["4×3", "6×4", "8×4", "8×6", "12×8", "16×10"] {
            XCTAssertTrue(names.contains(name))
        }
        let fresh = GridConfigStore(defaults: defaults).config(for: 1)
        XCTAssertEqual(fresh.densityName, "12×8")
        XCTAssertEqual(fresh.margin, 12)
        XCTAssertEqual(fresh.gap, 4)
    }

    func testSwitchAndReloadEveryDensityWithoutLosingCustomSpacingOrOtherDisplay() throws {
        let custom = GridConfig(columns: 9, rows: 5, margin: 31, gap: 12)
        let store = GridConfigStore(defaults: defaults)
        store.set(custom, for: 1)
        store.set(custom, for: 2)
        for preset in GridConfig.presets {
            let next = try XCTUnwrap(store.config(for: 1).withDensity(columns: preset.columns, rows: preset.rows,
                                                                     in: desktop))
            XCTAssertEqual(next.densityName, preset.name)
            XCTAssertEqual(next.margin, custom.margin)
            XCTAssertEqual(next.gap, custom.gap)
            store.set(next, for: 1)
            let nextLaunch = GridConfigStore(defaults: defaults)
            XCTAssertEqual(nextLaunch.config(for: 1), next)
            XCTAssertEqual(nextLaunch.config(for: 2), custom)
        }
    }

    func testDisplayLimitAccountsForBothAxesMarginsAndGaps() {
        let small = ScreenRect(x: 0, y: 0, width: 672, height: 336)
        let tight = GridConfig(margin: 0, gap: 4)
        XCTAssertNotNil(tight.withDensity(columns: 8, rows: 4, in: small))
        XCTAssertNil(tight.withDensity(columns: 8, rows: 6, in: small))
        XCTAssertNil(tight.withDensity(columns: 9, rows: 4, in: small))
        XCTAssertNil(GridConfig(margin: 12, gap: 4).withDensity(columns: 8, rows: 4, in: small))
        XCTAssertNotNil(GridConfig().withDensity(columns: 4, rows: 3, in: small))
    }

    func testInvalidDensityOrGeometryIsUnavailableInsteadOfMislabeled() {
        let grid = GridConfig()
        for (columns, rows) in [(Int.min, 4), (0, 3), (8, 1), (25, 2), (2, 17), (Int.max, Int.max)] {
            XCTAssertNil(grid.withDensity(columns: columns, rows: rows, in: desktop))
        }
        let invalid = ScreenRect(x: 0, y: 0, width: .nan, height: 400)
        XCTAssertNil(grid.withDensity(columns: 4, rows: 3, in: invalid))
    }

    func testMalformedAndOutOfRangeStoredValuesFallBackIndependently() throws {
        let good = GridConfig(columns: 7, rows: 5, margin: 9, gap: 3)
        var negative = good
        negative.columns = -1
        var invalidGap = good
        invalidGap.gap = -2
        let configs = ["1": good, "2": negative, "3": GridConfig(rows: 17),
                       "4": GridConfig(columns: 25), "5": invalidGap, "6": GridConfig(margin: 49)]
        let data = try JSONEncoder().encode(configs)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json["7"] = ["columns": "bad", "rows": 4] as [String: Any]
        json["8"] = NSNull()
        let mixed = try JSONSerialization.data(withJSONObject: json)
        defaults.set(mixed, forKey: "gridConfigs")
        let store = GridConfigStore(defaults: defaults)
        XCTAssertEqual(store.config(for: 1), good)
        for id in UInt32(2)...UInt32(8) {
            XCTAssertEqual(store.config(for: id), GridConfig())
        }
        XCTAssertEqual(defaults.data(forKey: "gridConfigsBackup"), mixed)
        XCTAssertEqual(GridConfigStore(defaults: defaults).config(for: 1), good)
    }

    func testBadWritesCannotPoisonPreviouslyStoredDensities() {
        let store = GridConfigStore(defaults: defaults)
        let good = GridConfig(columns: 4, rows: 3)
        store.set(good, for: 2)
        for bad in [GridConfig(columns: 1), GridConfig(rows: Int.max), GridConfig(gap: .infinity)] {
            store.set(bad, for: 2)
            XCTAssertEqual(store.config(for: 2), good)
        }
        XCTAssertEqual(GridConfigStore(defaults: defaults).config(for: 2), good)
    }

    func testCorruptGridDataRecoversAndModernSixByFourIsNotMigratedAway() {
        let raw = Data([0xfe])
        defaults.set(raw, forKey: "gridConfigs")
        let store = GridConfigStore(defaults: defaults)
        XCTAssertEqual(store.config(for: 3), GridConfig())
        let chosen = GridConfig(columns: 6, rows: 4)
        store.set(chosen, for: 3)
        XCTAssertEqual(GridConfigStore(defaults: defaults).config(for: 3), chosen)
        XCTAssertEqual(defaults.data(forKey: "gridConfigsBackup"), raw)
    }
}
