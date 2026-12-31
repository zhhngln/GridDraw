import XCTest
@testable import GridDrawCore

final class OverlayLayoutTests: XCTestCase {
    func testOverlayFrameMatchesVisibleFrameExactly() {
        let visible = ScreenRect(x: 0, y: 70, width: 1280, height: 700)
        XCTAssertEqual(OverlayLayout.overlayFrame(visibleFrame: visible), visible)
    }

    func testGridSitsTwelvePointsInsideEveryVisibleEdge() {
        let visible = ScreenRect(x: 0, y: 70, width: 1280, height: 700)
        let grid = OverlayLayout.gridFrame(visibleFrame: visible, margin: 12)
        XCTAssertEqual(grid.x, 12, accuracy: 0.001)
        XCTAssertEqual(grid.y, 82, accuracy: 0.001)
        XCTAssertEqual(grid.maxX, 1268, accuracy: 0.001)
        XCTAssertEqual(grid.maxY, 758, accuracy: 0.001)
        // Top gap below the menu bar is only the symmetric margin, not a second menu-bar inset.
        XCTAssertEqual(visible.maxY - grid.maxY, 12, accuracy: 0.001)
    }

    func testSecondaryDisplayVisibleFrameStaysFlush() {
        let visible = ScreenRect(x: -1920, y: 40, width: 1920, height: 1000)
        let overlay = OverlayLayout.overlayFrame(visibleFrame: visible)
        let grid = OverlayLayout.gridFrame(visibleFrame: visible, margin: 12)
        XCTAssertEqual(overlay.x, -1920, accuracy: 0.001)
        XCTAssertEqual(grid.x, -1908, accuracy: 0.001)
        XCTAssertEqual(visible.maxY - grid.maxY, 12, accuracy: 0.001)
    }
}
