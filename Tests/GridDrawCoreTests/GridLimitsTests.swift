import XCTest
@testable import GridDrawCore

final class GridLimitsTests: XCTestCase {
    func testLargeDisplayCapsAtTwentyFourBySixteen() {
        let columns = GridLimits.maximumColumns(visibleWidth: 3840, margin: 12, gap: 4)
        let rows = GridLimits.maximumRows(visibleHeight: 2160, margin: 12, gap: 4)
        XCTAssertEqual(columns, 24)
        XCTAssertEqual(rows, 16)
    }

    func testCellSizeStaysAtLeastEightyPoints() {
        let width = 1512.0
        let margin = 12.0
        let gap = 4.0
        let columns = GridLimits.maximumColumns(visibleWidth: width, margin: margin, gap: gap)
        let usable = width - margin * 2
        let cell = (usable - gap * Double(columns - 1)) / Double(columns)
        XCTAssertGreaterThanOrEqual(cell, 80 - 0.001)
        XCTAssertLessThanOrEqual(columns, 24)
    }

    func testSmallScreenFallsBackWithoutDroppingBelowTwo() {
        let columns = GridLimits.maximumColumns(visibleWidth: 320, margin: 12, gap: 4)
        let rows = GridLimits.maximumRows(visibleHeight: 240, margin: 12, gap: 4)
        // 320pt width still fits 3 cells of at least 80pt; 240pt height falls back to 2 rows.
        XCTAssertEqual(columns, 3)
        XCTAssertEqual(rows, 2)
    }

    func testClampReducesAnOversizedGrid() {
        let frame = ScreenRect(x: 0, y: 0, width: 1280, height: 700)
        let clamped = GridLimits.clamp(GridConfig(columns: 24, rows: 16, margin: 12, gap: 4), visibleFrame: frame)
        XCTAssertLessThanOrEqual(clamped.columns, GridLimits.maximumColumns(visibleWidth: 1280, margin: 12, gap: 4))
        XCTAssertLessThanOrEqual(clamped.rows, GridLimits.maximumRows(visibleHeight: 700, margin: 12, gap: 4))
        XCTAssertGreaterThanOrEqual(clamped.columns, 2)
        XCTAssertGreaterThanOrEqual(clamped.rows, 2)
    }
}
