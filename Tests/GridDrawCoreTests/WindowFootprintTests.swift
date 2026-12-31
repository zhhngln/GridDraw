import XCTest
import GridDrawCore

final class WindowFootprintTests: XCTestCase {
    func testWorkspaceBarClearsTopRowSwapHandlesWithoutMovingForUnrelatedWindows() {
        let canvas = ScreenRect(x: 0, y: 0, width: 1440, height: 900)
        let left = ScreenRect(x: 20, y: 856, width: 24, height: 24)
        let right = ScreenRect(x: 730, y: 856, width: 24, height: 24)
        let lower = ScreenRect(x: 490, y: 802, width: 24, height: 24)
        let top = OverlayLayout.workspaceBarFrame(width: 640, height: 40, in: canvas, avoiding: [left])
        XCTAssertEqual(top, ScreenRect(x: 400, y: 848, width: 640, height: 40))
        let shifted = OverlayLayout.workspaceBarFrame(width: 640, height: 40, in: canvas, avoiding: [lower, left, right])
        XCTAssertEqual(shifted, ScreenRect(x: 400, y: 756, width: 640, height: 40))
        XCTAssertNil(shifted.intersection(right))
        XCTAssertNil(shifted.intersection(lower))
    }

    func testPrimaryMenuBarAndDockAreSubtractedExactlyOnce() throws {
        let visible = ScreenRect(x: 0, y: 70, width: 1440, height: 800)
        let display = ScreenCoordinates.appKitToAccessibility(visible, primaryMaxY: 900)
        let bounds = ScreenRect(x: 85, y: 60, width: 820, height: 470)
        let projection = try XCTUnwrap(WindowFootprint(bounds: bounds, displayBounds: display))
        XCTAssertEqual(display.y, 30)
        XCTAssertEqual(projection.localFrame, ScreenRect(x: 85, y: 300, width: 820, height: 470))
        XCTAssertEqual(projection.unclippedFrame, projection.localFrame)
        XCTAssertEqual(WindowFootprint.globalFrame(projection.localFrame, displayBounds: display), bounds)
    }

    func testAboveLeftSecondaryClipsTopAndLeftKeepingOriginalGeometry() throws {
        let visible = ScreenRect(x: -1920, y: 920, width: 1920, height: 1000)
        let display = ScreenCoordinates.appKitToAccessibility(visible, primaryMaxY: 900)
        let bounds = ScreenRect(x: -1950, y: -1040, width: 630, height: 450)
        let projection = try XCTUnwrap(WindowFootprint(bounds: bounds, displayBounds: display))
        XCTAssertEqual(projection.localFrame, ScreenRect(x: 0, y: 570, width: 600, height: 430))
        XCTAssertEqual(projection.unclippedFrame, ScreenRect(x: -30, y: 570, width: 630, height: 450))
        XCTAssertEqual(WindowFootprint.globalFrame(projection.unclippedFrame, displayBounds: display), bounds)
    }

    func testFractionalDisplayBelowPrimaryClipsBottomRightInPoints() throws {
        let visible = ScreenRect(x: 322.5, y: -930.5, width: 1240, height: 900)
        let display = ScreenCoordinates.appKitToAccessibility(visible, primaryMaxY: 900)
        let bounds = ScreenRect(x: 1500.25, y: 1800, width: 400, height: 300)
        let projection = try XCTUnwrap(WindowFootprint(bounds: bounds, displayBounds: display))
        XCTAssertEqual(projection.localFrame, ScreenRect(x: 1177.75, y: 0, width: 62.25, height: 30.5))
    }

    func testSpanningWindowProjectsToComplementaryLocalRegions() throws {
        let a = ScreenRect(x: -800, y: 30, width: 800, height: 600)
        let b = ScreenRect(x: 0, y: 30, width: 1200, height: 900)
        let bounds = ScreenRect(x: -125.5, y: 60, width: 500, height: 400)
        let first = try XCTUnwrap(WindowFootprint(bounds: bounds, displayBounds: a))
        let second = try XCTUnwrap(WindowFootprint(bounds: bounds, displayBounds: b))
        XCTAssertEqual(first.localFrame, ScreenRect(x: 674.5, y: 170, width: 125.5, height: 400))
        XCTAssertEqual(second.localFrame, ScreenRect(x: 0, y: 470, width: 374.5, height: 400))
        XCTAssertEqual(first.localFrame.width + second.localFrame.width, bounds.width)
    }

    func testEdgeTouchesInvalidFramesAndOtherDisplaysProduceNoFootprint() {
        let display = ScreenRect(x: 0, y: 30, width: 800, height: 600)
        for bounds in [ScreenRect(x: 800, y: 100, width: 120, height: 100),
                       ScreenRect(x: 100, y: 630, width: 100, height: 120),
                       ScreenRect(x: -500, y: 100, width: 100, height: 200),
                       ScreenRect(x: 200, y: .nan, width: 160, height: 300),
                       ScreenRect(x: 200, y: 70, width: .infinity, height: 300),
                       ScreenRect(x: 200, y: 70, width: 0, height: 300)] {
            XCTAssertNil(WindowFootprint(bounds: bounds, displayBounds: display))
            XCTAssertNil(WindowFootprint(bounds: display, displayBounds: bounds))
        }
    }

    func testFootprintsTrackNewSnapshotsIndependentlyOfTargetExclusionAndDensity() throws {
        let overlay = ScreenRect(x: -1200, y: 70, width: 1200, height: 800)
        let local = ScreenRect(x: 0, y: 0, width: 1200, height: 800)
        let original = ScreenRect(x: -1093.25, y: 75, width: 745.5, height: 425)
        func snapshot(_ rect: ScreenRect, grid: GridConfig) -> OccupiedCells {
            OccupiedCells(windows: [.init(pid: 7, bounds: rect, windowNumber: 17)],
                          primaryMaxY: 900, overlayFrame: overlay,
                          metrics: GridMath.metrics(config: grid, visibleFrame: local))
        }
        let first = snapshot(original, grid: GridConfig())
        let coarse = snapshot(original, grid: GridConfig(columns: 4, rows: 3))
        XCTAssertTrue(first.ghosts(excludingPID: 7, windowNumber: 17).isEmpty)
        let footprint = try XCTUnwrap(first.ghosts().first)
        XCTAssertEqual(footprint.localFrame, ScreenRect(x: 106.75, y: 330, width: 745.5, height: 425))
        XCTAssertEqual(coarse.ghosts().first?.localFrame, footprint.localFrame)
        XCTAssertNotEqual(coarse.ghosts().first?.span, footprint.span)
        var moved = original
        moved.y += 50
        XCTAssertEqual(snapshot(moved, grid: GridConfig()).ghosts().first?.localFrame.y, 280)
        XCTAssertEqual(first.ghosts().first?.localFrame.y, 330)
    }
}
