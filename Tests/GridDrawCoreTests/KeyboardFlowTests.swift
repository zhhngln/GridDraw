import XCTest
import GridDrawCore

final class KeyboardFlowTests: XCTestCase {
    private let grid = GhostGrid()

    func testPickerDisplaysAtMostEightButSearchFindsLaterApps() {
        var picker = TargetPicker(names: (1...10).map { "App \($0)" })
        XCTAssertEqual(picker.matches, Array(0..<8))
        XCTAssertEqual(picker.candidate(number: 8), 7)
        XCTAssertNil(picker.candidate(number: 9))
        picker.type("aPP 10")
        XCTAssertEqual(picker.matches, [9])
        XCTAssertEqual(picker.candidate(number: 1), 9)
    }

    func testArrowWrapHoverAndNumberKeysSelectTheVisibleCandidate() {
        var picker = TargetPicker(names: ["Notes", "Maps", "News", "Numbers"])
        picker.type("N")
        XCTAssertEqual(picker.matches, [0, 2, 3])
        picker.advance(up: true)
        XCTAssertEqual(picker.candidate(), 3)
        picker.advance(up: false)
        XCTAssertEqual(picker.candidate(), 0)
        picker.highlight(1)
        picker.highlight(-1)
        XCTAssertEqual(picker.candidate(), 2)
        XCTAssertEqual(picker.candidate(number: 1), 0)
        XCTAssertNil(picker.candidate(number: 0))
        XCTAssertNil(picker.candidate(number: Int.min))
    }

    func testEmptySearchHasNoSelectionAndDeleteResetsHighlight() {
        var picker = TargetPicker(names: ["Notes", "Maps"])
        picker.highlight(1)
        picker.type("字")
        picker.advance(up: true)
        XCTAssertNil(picker.candidate())
        XCTAssertNil(picker.candidate(number: 1))
        picker.backspace()
        picker.backspace()
        XCTAssertEqual(picker.query, "")
        XCTAssertEqual(picker.row, 0)
        XCTAssertEqual(picker.candidate(), 0)
    }

    func testPickerIgnoresControlCharactersAndBoundsInput() {
        var picker = TargetPicker(names: [])
        picker.type("\t")
        picker.type("\r")
        XCTAssertTrue(picker.query.isEmpty)
        picker.type(String(repeating: "字", count: 60))
        XCTAssertEqual(picker.query.count, 48)
        XCTAssertNil(picker.candidate())
    }

    func testArrowMovesWholeSelectionAndStopsAtEdges() {
        var state = GridInteraction()
        _ = state.select(grid.ghost(1, 1...2, 0...2).span)
        XCTAssertTrue(state.step(.right, extending: false, metrics: grid.metrics))
        XCTAssertTrue(state.step(.down, extending: false, metrics: grid.metrics))
        XCTAssertEqual(state.selection, grid.ghost(1, 2...3, 1...3).span)
        XCTAssertFalse(state.step(.right, extending: false, metrics: grid.metrics))
        XCTAssertFalse(state.step(.down, extending: false, metrics: grid.metrics))
    }

    func testShiftArrowsContractAndCrossTheFixedCorner() {
        var state = GridInteraction()
        _ = state.move(to: GridCell(column: 1, row: 2))
        XCTAssertTrue(state.step(.left, extending: true, metrics: grid.metrics))
        XCTAssertTrue(state.step(.up, extending: true, metrics: grid.metrics))
        XCTAssertEqual(state.selection, grid.ghost(1, 0...1, 1...2).span)
        XCTAssertTrue(state.step(.right, extending: true, metrics: grid.metrics))
        XCTAssertTrue(state.step(.right, extending: true, metrics: grid.metrics))
        XCTAssertEqual(state.selection, grid.ghost(1, 1...2, 1...2).span)
        XCTAssertTrue(state.step(.up, extending: false, metrics: grid.metrics))
        XCTAssertTrue(state.step(.down, extending: true, metrics: grid.metrics))
        XCTAssertEqual(state.selection, grid.ghost(1, 1...2, 0...2).span)
    }

    func testKeyboardNeverHijacksMouseDragOrLeavesAnchorForNextGesture() {
        var state = GridInteraction()
        _ = state.step(.down, extending: true, metrics: grid.metrics)
        let cell = GridCell(column: 3, row: 3)
        _ = state.begin(at: cell)
        XCTAssertFalse(state.step(.left, extending: true, metrics: grid.metrics))
        XCTAssertTrue(state.isDragging)
        _ = state.end(at: cell)
        XCTAssertTrue(state.step(.up, extending: true, metrics: grid.metrics))
        XCTAssertEqual(state.selection, grid.ghost(1, 3...3, 2...3).span)
        XCTAssertFalse(state.isDragging)
    }

    func testKeyboardStartsAtTopLeftAndRejectsOutOfGridSelections() {
        var state = GridInteraction()
        XCTAssertTrue(state.step(.up, extending: false, metrics: grid.metrics))
        XCTAssertEqual(state.selection, grid.ghost(1, 0...0, 0...0).span)
        _ = state.select(GridSpan(colStart: 0, colEnd: Int.max, rowStart: 0, rowEnd: 0))
        XCTAssertFalse(state.step(.right, extending: false, metrics: grid.metrics))
    }
}
