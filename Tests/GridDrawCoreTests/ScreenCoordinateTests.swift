import XCTest
@testable import GridDrawCore

final class ScreenCoordinateTests: XCTestCase {
    func testSingleDisplayVisibleFrameConvertsToAccessibilityTopLeft() {
        // Primary display 1280x800, menu bar 30, Dock 70. visibleFrame origin is above the Dock.
        let appKit = ScreenRect(x: 8, y: 78, width: 200, height: 100)
        let ax = ScreenCoordinates.appKitToAccessibility(appKit, primaryMaxY: 800)
        XCTAssertEqual(ax.x, 8, accuracy: 0.001)
        XCTAssertEqual(ax.y, 622, accuracy: 0.001) // 800 - 78 - 100
        XCTAssertEqual(ax.width, 200, accuracy: 0.001)
        XCTAssertEqual(ax.height, 100, accuracy: 0.001)

        let roundTrip = ScreenCoordinates.accessibilityToAppKit(ax, primaryMaxY: 800)
        XCTAssertEqual(roundTrip, appKit)
    }

    func testSecondaryDisplayLeftOfPrimaryKeepsNegativeX() {
        // Secondary 1920x1080 sits left of the primary. AX x stays negative.
        // AX y is still measured from the primary display's top edge.
        let appKit = ScreenRect(x: -1800, y: 100, width: 400, height: 300)
        let ax = ScreenCoordinates.appKitToAccessibility(appKit, primaryMaxY: 800)
        XCTAssertEqual(ax.x, -1800, accuracy: 0.001)
        XCTAssertEqual(ax.y, 400, accuracy: 0.001) // 800 - 100 - 300
        XCTAssertEqual(ax.height, 300, accuracy: 0.001)
    }

    func testSecondaryDisplayAbovePrimaryUsesNegativeAccessibilityY() {
        let appKit = ScreenRect(x: 40, y: 900, width: 240, height: 120)
        let ax = ScreenCoordinates.appKitToAccessibility(appKit, primaryMaxY: 800)
        XCTAssertEqual(ax.x, 40, accuracy: 0.001)
        XCTAssertEqual(ax.y, -220, accuracy: 0.001) // 800 - 900 - 120
    }

    func testSecondaryDisplayBelowPrimaryUsesLargerAccessibilityY() {
        let appKit = ScreenRect(x: 16, y: -500, width: 300, height: 200)
        let ax = ScreenCoordinates.appKitToAccessibility(appKit, primaryMaxY: 800)
        XCTAssertEqual(ax.y, 1100, accuracy: 0.001) // 800 - (-500) - 200
    }

    func testVisibleFrameInsetIsPreservedThroughConversion() {
        let visible = ScreenRect(x: -1920, y: 40, width: 1920, height: 1000)
        let cell = GridMath.spanRect(
            config: GridConfig(columns: 4, rows: 3, margin: 8, gap: 8),
            visibleFrame: visible,
            span: GridSpan(colStart: 0, colEnd: 1, rowStart: 0, rowEnd: 0)
        )
        let ax = ScreenCoordinates.appKitToAccessibility(cell, primaryMaxY: 800)
        let back = ScreenCoordinates.accessibilityToAppKit(ax, primaryMaxY: 800)
        XCTAssertEqual(back.x, cell.x, accuracy: 0.001)
        XCTAssertEqual(back.y, cell.y, accuracy: 0.001)
        XCTAssertEqual(back.width, cell.width, accuracy: 0.001)
        XCTAssertEqual(back.height, cell.height, accuracy: 0.001)
        XCTAssertLessThan(ax.x, 0)
    }
}
