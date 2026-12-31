import XCTest
import GridDrawCore

final class GridInteractionTests: XCTestCase {
    private let origin = GridCell(column: 0, row: 0)
    private let metrics = GridMath.metrics(
        config: GridConfig(columns: 3, rows: 2, margin: 12, gap: 6),
        visibleFrame: ScreenRect(x: 0, y: 0, width: 336, height: 230)
    )

    func testThousandMovesInSameCellEmitOnePreview() {
        var state = GridInteraction()
        XCTAssertTrue(state.begin(at: metrics.cell(atX: 12, y: 218)))
        for index in 0..<1000 {
            let cell = metrics.cell(atX: 12 + Double(index) / 10, y: 170)
            XCTAssertFalse(state.drag(to: cell))
        }
        XCTAssertFalse(state.end(at: origin))
        XCTAssertFalse(state.isDragging)
        XCTAssertEqual(state.selection, GridSpan(colStart: 0, colEnd: 0, rowStart: 0, rowEnd: 0))
    }

    func testCrossingHairlinesEmitsExactExpandedRectangle() throws {
        var state = GridInteraction()
        XCTAssertTrue(state.begin(at: origin))
        XCTAssertFalse(state.drag(to: metrics.cell(atX: 114.99, y: 115.01)))
        XCTAssertTrue(state.drag(to: metrics.cell(atX: 115, y: 115.01)))
        let horizontal = try XCTUnwrap(state.selection)
        XCTAssertEqual(metrics.spanRect(horizontal), ScreenRect(x: 12, y: 118, width: 206, height: 100))
        XCTAssertTrue(state.drag(to: metrics.cell(atX: 115, y: 115)))
        let expanded = try XCTUnwrap(state.selection)
        XCTAssertEqual(metrics.spanRect(expanded), ScreenRect(x: 12, y: 12, width: 206, height: 206))
        XCTAssertFalse(state.drag(to: metrics.cell(atX: 130, y: 100)))
    }

    func testReverseDragShrinksBackToOriginalAnchor() {
        var state = GridInteraction()
        let anchor = GridCell(column: 2, row: 1)
        XCTAssertTrue(state.begin(at: anchor))
        XCTAssertTrue(state.drag(to: origin))
        XCTAssertEqual(state.selection, GridSpan(colStart: 0, colEnd: 2, rowStart: 0, rowEnd: 1))
        XCTAssertTrue(state.drag(to: anchor))
        XCTAssertEqual(state.selection, GridSpan(colStart: 2, colEnd: 2, rowStart: 1, rowEnd: 1))
    }

    func testReleaseIncludesFinalCellWithoutAnotherDragEvent() {
        var state = GridInteraction()
        XCTAssertFalse(state.drag(to: origin))
        XCTAssertTrue(state.begin(at: origin))
        XCTAssertTrue(state.end(at: metrics.cell(atX: 5000, y: -100)))
        XCTAssertEqual(state.selection, QuickLayout.fullGrid.span(columns: 3, rows: 2))
        XCTAssertFalse(state.end(at: origin))
        XCTAssertFalse(state.drag(to: origin))
        XCTAssertFalse(state.isDragging)
    }

    func testHoverCoalescesAndCannotInterruptDrag() {
        var state = GridInteraction()
        XCTAssertTrue(state.move(to: origin))
        XCTAssertFalse(state.move(to: origin))
        XCTAssertTrue(state.move(to: nil))
        XCTAssertFalse(state.move(to: nil))
        XCTAssertTrue(state.move(to: origin))
        XCTAssertTrue(state.begin(at: origin))
        XCTAssertNil(state.hover)
        XCTAssertFalse(state.move(to: GridCell(column: 2, row: 1)))
        XCTAssertNil(state.hover)
    }

    func testQuickLayoutEndsGestureAndEquivalentSelectionIsSilent() {
        var state = GridInteraction()
        XCTAssertTrue(state.begin(at: origin))
        let span = QuickLayout.fullGrid.span(columns: 3, rows: 2)
        XCTAssertTrue(state.select(span))
        XCTAssertFalse(state.isDragging)
        XCTAssertFalse(state.select(span))
        XCTAssertFalse(state.end(at: origin))
        XCTAssertEqual(state.selection, span)
    }

    func testSameCellNewGestureStillHasAnAnchor() {
        var state = GridInteraction()
        XCTAssertTrue(state.begin(at: origin))
        XCTAssertFalse(state.end(at: origin))
        XCTAssertFalse(state.begin(at: origin))
        XCTAssertTrue(state.isDragging)
        XCTAssertTrue(state.end(at: GridCell(column: 1, row: 1)))
    }

    func testReadoutIgnoresPositionButTracksCountsAndRoundedDimensions() {
        let first = GridSpan(colStart: 0, colEnd: 0, rowStart: 0, rowEnd: 0)
        let last = GridSpan(colStart: 2, colEnd: 2, rowStart: 1, rowEnd: 1)
        let value = SelectionReadout(span: first, rect: metrics.spanRect(first))
        var rect = metrics.spanRect(last)
        rect.width += 0.4
        XCTAssertEqual(value, SelectionReadout(span: last, rect: rect))
        XCTAssertNotEqual(value, SelectionReadout(span: QuickLayout.fullGrid.span(columns: 3, rows: 2), rect: rect))
        rect.height += 1
        XCTAssertNotEqual(value, SelectionReadout(span: last, rect: rect))
    }
}
