import XCTest
@testable import GridDrawCore

final class GridMathTests: XCTestCase {
    private let frame = ScreenRect(x: 0, y: 70, width: 1280, height: 700)
    private let config = GridConfig(columns: 6, rows: 4, margin: 8, gap: 8)

    func testCellSizeAccountsForMarginsAndGaps() {
        let metrics = GridMath.metrics(config: config, visibleFrame: frame)
        // usable 1264 x 684; 5 horizontal gaps and 3 vertical gaps of 8 => cell 204 x 165
        XCTAssertEqual(metrics.cellWidth, 204, accuracy: 0.001)
        XCTAssertEqual(metrics.cellHeight, 165, accuracy: 0.001)
        XCTAssertEqual(metrics.originX, 8, accuracy: 0.001)
        XCTAssertEqual(metrics.originY, 78, accuracy: 0.001)
    }

    func testTopLeftCellSitsInsideMargin() {
        let rect = GridMath.cellRect(config: config, visibleFrame: frame, column: 0, row: 0)
        XCTAssertEqual(rect.x, 8, accuracy: 0.001)
        XCTAssertEqual(rect.width, 204, accuracy: 0.001)
        XCTAssertEqual(rect.height, 165, accuracy: 0.001)
        // Row 0 is the top row. usable top = 70+700-8 = 762; cell origin y = 762-165 = 597
        XCTAssertEqual(rect.y, 597, accuracy: 0.001)
    }

    func testSpanRectIncludesInteriorGaps() {
        let span = GridSpan(colStart: 1, colEnd: 3, rowStart: 0, rowEnd: 1)
        let rect = GridMath.spanRect(config: config, visibleFrame: frame, span: span)
        // 3 columns + 2 gaps = 204*3 + 16 = 628
        // 2 rows + 1 gap = 165*2 + 8 = 338
        XCTAssertEqual(rect.width, 628, accuracy: 0.001)
        XCTAssertEqual(rect.height, 338, accuracy: 0.001)
        XCTAssertEqual(rect.x, 8 + 204 + 8, accuracy: 0.001)
        XCTAssertEqual(rect.y, 597 - 8 - 165, accuracy: 0.001)
    }

    func testReverseDragNormalizesBottomRightToTopLeft() {
        let span = GridMath.span(fromColumn: 4, fromRow: 3, toColumn: 1, toRow: 1)
        XCTAssertEqual(span, GridSpan(colStart: 1, colEnd: 4, rowStart: 1, rowEnd: 3))
        XCTAssertEqual(span.columnCount, 4)
        XCTAssertEqual(span.rowCount, 3)
    }

    func testPointOutsideGridClampsToNearestCell() {
        let low = GridMath.cell(atX: -40, y: -10, config: config, visibleFrame: frame)
        XCTAssertEqual(low.column, 0)
        XCTAssertEqual(low.row, 3)

        let high = GridMath.cell(atX: 4000, y: 4000, config: config, visibleFrame: frame)
        XCTAssertEqual(high.column, 5)
        XCTAssertEqual(high.row, 0)
    }

    func testPointInsideSecondCell() {
        // second column starts at 8+204+8 = 220; second row from top starts below first cell + gap
        let cell = GridMath.cell(atX: 230, y: 597 - 8 - 10, config: config, visibleFrame: frame)
        XCTAssertEqual(cell.column, 1)
        XCTAssertEqual(cell.row, 1)
    }

    func testDefaultGridIsTwelveByEightWithTightGap() {
        let defaults = GridConfig()
        XCTAssertEqual(defaults.columns, 12)
        XCTAssertEqual(defaults.rows, 8)
        XCTAssertEqual(defaults.margin, 12)
        XCTAssertEqual(defaults.gap, 4)

        let metrics = GridMath.metrics(config: defaults, visibleFrame: frame)
        // usable 1256 x 676; 11 horizontal gaps and 7 vertical gaps of 4
        XCTAssertEqual(metrics.cellWidth, (1256 - 44) / 12, accuracy: 0.001)
        XCTAssertEqual(metrics.cellHeight, (676 - 28) / 8, accuracy: 0.001)
    }

    func testZeroGapKeepsCellsFlush() {
        let seamless = GridConfig(columns: 12, rows: 8, margin: 8, gap: 0)
        let left = GridMath.cellRect(config: seamless, visibleFrame: frame, column: 0, row: 0)
        let right = GridMath.cellRect(config: seamless, visibleFrame: frame, column: 1, row: 0)
        XCTAssertEqual(right.x, left.maxX, accuracy: 0.001)
    }

    func testCustomGridStillFitsVisibleFrame() {
        let custom = GridConfig(columns: 12, rows: 8, margin: 12, gap: 6)
        let last = GridMath.cellRect(config: custom, visibleFrame: frame, column: 11, row: 7)
        XCTAssertGreaterThanOrEqual(last.x, frame.x + custom.margin - 0.01)
        XCTAssertGreaterThanOrEqual(last.y, frame.y + custom.margin - 0.01)
        XCTAssertLessThanOrEqual(last.maxX, frame.maxX - custom.margin + 0.01)
        XCTAssertLessThanOrEqual(last.maxY, frame.maxY - custom.margin + 0.01)
    }
}
