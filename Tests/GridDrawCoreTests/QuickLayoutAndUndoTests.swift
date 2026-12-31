import XCTest
@testable import GridDrawCore

final class QuickLayoutAndUndoTests: XCTestCase {
    func testLeftAndRightHalvesSplitTwelveColumns() {
        let left = QuickLayout.leftHalf.span(columns: 12, rows: 8)
        let right = QuickLayout.rightHalf.span(columns: 12, rows: 8)
        XCTAssertEqual(left, GridSpan(colStart: 0, colEnd: 5, rowStart: 0, rowEnd: 7))
        XCTAssertEqual(right, GridSpan(colStart: 6, colEnd: 11, rowStart: 0, rowEnd: 7))
    }

    func testCenterTwoThirdsIsCentered() {
        let span = QuickLayout.centerTwoThirds.span(columns: 12, rows: 8)
        XCTAssertEqual(span.columnCount, 8)
        XCTAssertEqual(span.colStart, 2)
        XCTAssertEqual(span.colEnd, 9)
        XCTAssertEqual(span.rowStart, 0)
        XCTAssertEqual(span.rowEnd, 7)
    }

    func testFullGridCoversEveryCell() {
        let span = QuickLayout.fullGrid.span(columns: 12, rows: 8)
        XCTAssertEqual(span, GridSpan(colStart: 0, colEnd: 11, rowStart: 0, rowEnd: 7))
    }

    func testUndoStackReturnsMostRecentFrame() {
        let stack = SnapUndoStack()
        XCTAssertFalse(stack.canUndo)
        stack.push(SnapUndoRecord(pid: 11, frame: ScreenRect(x: 10, y: 20, width: 300, height: 200)))
        stack.push(SnapUndoRecord(pid: 11, frame: ScreenRect(x: 40, y: 50, width: 320, height: 240)))
        XCTAssertTrue(stack.canUndo)
        XCTAssertEqual(stack.pop()?.frame, ScreenRect(x: 40, y: 50, width: 320, height: 240))
        XCTAssertEqual(stack.pop()?.frame.x, 10)
        XCTAssertNil(stack.pop())
        XCTAssertFalse(stack.canUndo)
    }
}
