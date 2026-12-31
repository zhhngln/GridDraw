import XCTest
import GridDrawCore

final class OccupiedCellsTests: XCTestCase {
    // In top-left coordinates the cells span 10...110 and 120...220 on both axes.
    private let frame = ScreenRect(x: 0, y: 0, width: 230, height: 230)
    private let topLeft = GridCell(column: 0, row: 0)
    private let topRight = GridCell(column: 1, row: 0)
    private let bottomLeft = GridCell(column: 0, row: 1)
    private let bottomRight = GridCell(column: 1, row: 1)

    private func window(_ x: Double, _ y: Double, width: Double = 100, height: Double = 100,
                        pid: Int32 = 1) -> OccupiedCells.Window {
        OccupiedCells.Window(pid: pid, bounds: ScreenRect(x: x, y: y, width: width, height: height))
    }

    private func snapshot(_ windows: [OccupiedCells.Window], overlay: ScreenRect? = nil,
                          primaryMaxY: Double = 230) -> OccupiedCells {
        let metrics = GridMath.metrics(config: GridConfig(columns: 2, rows: 2, margin: 10, gap: 10),
                                       visibleFrame: frame)
        return OccupiedCells(windows: windows, primaryMaxY: primaryMaxY,
                             overlayFrame: overlay ?? frame, metrics: metrics)
    }

    func testEmptyInput() {
        XCTAssertTrue(snapshot([]).cells().isEmpty)
    }

    func testExactCellAndSpan() {
        XCTAssertEqual(snapshot([window(120, 120)]).cells(), [bottomRight])
        XCTAssertEqual(snapshot([window(10, 10, width: 210)]).cells(), [topLeft, topRight])
    }

    func testPartialIntersectionAcrossColumns() {
        XCTAssertEqual(snapshot([window(60, 10)]).cells(), [topLeft, topRight])
    }

    func testWindowsOutsideOrTouchingGridDoNotClampToEdgeCells() {
        XCTAssertTrue(snapshot([window(-500, -500), window(220, 120), window(10, 300)]).cells().isEmpty)
        XCTAssertEqual(snapshot([window(-50, 120)]).cells(), [bottomLeft])
    }

    func testMarginsGapsAndSmallSpillAreIgnored() {
        let margin = window(0, 0, width: 10, height: 230)
        let gap = window(10, 110, width: 210, height: 10)
        XCTAssertTrue(snapshot([margin, gap]).cells().isEmpty)
        XCTAssertEqual(snapshot([window(10, 10, width: 115)]).cells(), [topLeft])
    }

    func testQuarterCellAreaIsInclusive() {
        XCTAssertEqual(snapshot([window(60, 60, width: 50, height: 50)]).cells(), [topLeft])
        XCTAssertTrue(snapshot([window(60, 60, width: 50, height: 49.9)]).cells().isEmpty)
    }

    func testUnionCountsSharedCellsOnce() {
        let windows = [window(10, 10, width: 210), window(120, 10, height: 210, pid: 2)]
        XCTAssertEqual(snapshot(windows).cells(), [topLeft, topRight, bottomRight])
    }

    func testGlobalBoundsOnOffsetDisplays() {
        let above = ScreenRect(x: -1520, y: 860, width: 230, height: 230)
        XCTAssertEqual(snapshot([window(-1400, -280)], overlay: above, primaryMaxY: 800).cells(), [topRight])
        let below = ScreenRect(x: 250, y: -490, width: 230, height: 230)
        XCTAssertEqual(snapshot([window(260, 1180)], overlay: below, primaryMaxY: 800).cells(), [bottomLeft])
    }

    func testExcludeOnlyMatchingSiblingAndAllowRounding() {
        let windows = snapshot([window(10, 10), window(120, 120), window(10, 120, pid: 2)])
        XCTAssertTrue(windows.hasMultipleWindows(for: 1))
        XCTAssertFalse(windows.hasMultipleWindows(for: 2))
        let focused = ScreenRect(x: 120.5, y: 119, width: 99, height: 100)
        XCTAssertEqual(windows.cells(excludingPID: 1, targetBounds: focused), [topLeft, bottomLeft])
        XCTAssertEqual(windows.cells(excludingPID: 2), [topLeft, bottomRight])
    }

    func testOverlappingWindowsRemainOccupiedWhenOneIsExcluded() {
        let windows = snapshot([window(10, 10, pid: 2), window(10, 10, width: 210)])
        XCTAssertEqual(windows.cells(excludingPID: 1, targetBounds: window(10, 10, width: 210).bounds), [topLeft])
    }

    func testMissingAXBoundsOmitOnlyFrontmostWindowOfTargetApp() {
        let windows = snapshot([window(120, 10, pid: 2), window(10, 10), window(120, 120)])
        XCTAssertEqual(windows.cells(excludingPID: 1), [topRight, bottomRight])
    }

    func testStaleAXBoundsOmitOnlyFrontmostWindowOfTargetApp() {
        let windows = snapshot([window(120, 10, pid: 2), window(10, 10), window(120, 120)])
        // Just outside the 2 pt tolerance for the back window.
        let stale = window(123, 120).bounds
        XCTAssertEqual(windows.cells(excludingPID: 1, targetBounds: stale), [topRight, bottomRight])
    }
}
