import XCTest
import GridDrawCore

final class GridKeyboardTests: XCTestCase {
    private let desktop = ScreenRect(x: -2400, y: 100, width: 2400, height: 1500)
    private let grid = GridConfig(columns: 6, rows: 4, margin: 21, gap: 7)

    private func span(_ columns: ClosedRange<Int>, _ rows: ClosedRange<Int>) -> GridSpan {
        GridSpan(colStart: columns.lowerBound, colEnd: columns.upperBound,
                 rowStart: rows.lowerBound, rowEnd: rows.upperBound)
    }

    @discardableResult
    private func press(_ key: GridInteraction.Key, on state: inout GridInteraction,
                       grid: GridConfig? = nil, windowDrag: Bool = false,
                       repeating: Bool = false) -> GridInteraction.KeyAction {
        state.handle(key, config: grid ?? self.grid, visibleFrame: desktop,
                     windowDrag: windowDrag, isRepeat: repeating)
    }

    func testFirstArrowStartsAtTopLeftOrAtHoveredCell() {
        var state = GridInteraction()
        XCTAssertEqual(press(.arrow(.left, extending: false), on: &state), .preview)
        XCTAssertEqual(state.selection, span(0...0, 0...0))
        state = GridInteraction()
        _ = state.move(to: GridCell(column: 4, row: 2))
        XCTAssertEqual(press(.arrow(.up, extending: false), on: &state), .preview)
        XCTAssertEqual(state.selection, span(4...4, 1...1))
        XCTAssertNil(state.hover)
    }

    func testPlainArrowRepeatsTranslateTheFullSpanAndStopOnAllFourEdges() {
        var state = GridInteraction()
        _ = state.select(span(1...3, 1...2))
        let steps: [(GridInteraction.Direction, GridSpan)] = [
            (.right, span(3...5, 1...2)), (.down, span(3...5, 2...3)),
            (.left, span(0...2, 2...3)), (.up, span(0...2, 0...1))
        ]
        for (direction, expected) in steps {
            let key = GridInteraction.Key.arrow(direction, extending: false)
            for _ in 0..<10 { press(key, on: &state, repeating: true) }
            XCTAssertEqual(state.selection, expected)
            XCTAssertEqual(press(key, on: &state), .none)
        }
    }

    func testShiftResizesBothAxesIndependentlyAndCrossesTheAnchor() {
        var state = GridInteraction()
        _ = state.move(to: GridCell(column: 2, row: 1))
        let steps: [(GridInteraction.Direction, GridSpan)] = [
            (.right, span(2...3, 1...1)), (.down, span(2...3, 1...2)),
            (.left, span(2...2, 1...2)), (.left, span(1...2, 1...2)),
            (.up, span(1...2, 1...1)), (.up, span(1...2, 0...1)),
            (.right, span(2...2, 0...1)), (.down, span(2...2, 1...1))
        ]
        for (direction, expected) in steps {
            XCTAssertEqual(press(.arrow(direction, extending: true), on: &state), .preview)
            XCTAssertEqual(state.selection, expected)
        }
    }

    func testRepeatedShiftStopsAtEachBoundaryAndReversesImmediately() {
        let pairs: [(GridInteraction.Direction, GridInteraction.Direction)] = [
            (.up, .down), (.down, .up), (.left, .right), (.right, .left)
        ]
        for (outward, inward) in pairs {
            var state = GridInteraction()
            _ = state.select(span(2...2, 1...1))
            let key = GridInteraction.Key.arrow(outward, extending: true)
            for _ in 0..<10 { press(key, on: &state, repeating: true) }
            XCTAssertEqual(press(key, on: &state), .none)
            let previous = state.selection
            XCTAssertEqual(press(.arrow(inward, extending: true), on: &state), .preview)
            XCTAssertNotEqual(state.selection, previous)
            XCTAssertTrue(state.selection?.fits(grid) == true)
        }
    }

    func testTranslationStartsANewShiftAnchorEvenAtAnEdge() {
        var state = GridInteraction()
        _ = state.select(span(2...2, 1...1))
        press(.arrow(.left, extending: true), on: &state)
        press(.arrow(.left, extending: true), on: &state)
        XCTAssertEqual(press(.arrow(.left, extending: false), on: &state), .none)
        press(.arrow(.right, extending: true), on: &state)
        XCTAssertEqual(state.selection, span(0...3, 1...1))
    }

    func testApplyRequiresAnActiveInBoundsRegionAndPrefersSelectionToHover() {
        var state = GridInteraction()
        XCTAssertEqual(press(.apply, on: &state), .none)
        _ = state.move(to: GridCell(column: 4, row: 3))
        XCTAssertEqual(press(.apply, on: &state), .apply(span(4...4, 3...3)))
        _ = state.select(span(0...2, 1...3))
        _ = state.move(to: GridCell(column: 5, row: 0))
        XCTAssertEqual(press(.apply, on: &state), .apply(span(0...2, 1...3)))
        _ = state.select(span(0...Int.max, 0...0))
        XCTAssertEqual(press(.apply, on: &state), .none)
        XCTAssertEqual(press(.arrow(.down, extending: true), on: &state), .none)
    }

    func testDigitsOneThroughSixChooseExactDensitiesAndKeepSpacing() {
        let expected = [(4, 3), (6, 4), (8, 4), (8, 6), (12, 8), (16, 10)]
        var current = GridConfig(columns: 7, rows: 5, margin: 19, gap: 11)
        var state = GridInteraction()
        for (index, size) in expected.enumerated() {
            let next = GridConfig(columns: size.0, rows: size.1, margin: 19, gap: 11)
            XCTAssertEqual(press(.density(index + 1), on: &state, grid: current), .changeDensity(next))
            XCTAssertNil(state.selection)
            current = next
        }
    }

    func testInvalidNumbersAndAlreadySelectedPresetAreInert() {
        var state = GridInteraction()
        _ = state.select(span(1...4, 0...3))
        for digit in [Int.min, -1, 0, 2, 7, 9, Int.max] {
            XCTAssertEqual(press(.density(digit), on: &state), .none)
            XCTAssertEqual(state.selection, span(1...4, 0...3))
        }
    }

    func testUnavailableDensitiesRespectDisplayAndSpacingAndLeavePreviewIntact() {
        var state = GridInteraction()
        let selected = span(2...5, 2...3)
        _ = state.select(selected)
        for frame in [ScreenRect(x: 0, y: 0, width: 640, height: 500),
                      ScreenRect(x: 0, y: 0, width: 1600, height: 340),
                      ScreenRect(x: 0, y: 0, width: .nan, height: 1200)] {
            XCTAssertEqual(state.handle(.density(3), config: grid, visibleFrame: frame), .densityUnavailable)
            XCTAssertEqual(state.selection, selected)
        }
    }

    func testSmallerDensityClampsBothEndsAndLargerDensityKeepsTheSelection() {
        var state = GridInteraction()
        _ = state.select(span(2...5, 1...3))
        let small = GridConfig(columns: 4, rows: 3, margin: 21, gap: 7)
        XCTAssertEqual(press(.density(1), on: &state), .changeDensity(small))
        XCTAssertEqual(state.selection, span(2...3, 1...2))
        XCTAssertEqual(press(.apply, on: &state, grid: small), .apply(span(2...3, 1...2)))
        press(.density(6), on: &state, grid: small)
        XCTAssertEqual(state.selection, span(2...3, 1...2))
    }

    func testClampingPreservesTheFixedCornerOfAReversedShiftSelection() {
        var state = GridInteraction()
        _ = state.select(span(5...5, 3...3))
        for _ in 0..<4 { press(.arrow(.left, extending: true), on: &state) }
        for _ in 0..<2 { press(.arrow(.up, extending: true), on: &state) }
        let small = GridConfig(columns: 4, rows: 3, margin: 21, gap: 7)
        press(.density(1), on: &state)
        XCTAssertEqual(state.selection, span(1...3, 1...2))
        press(.arrow(.right, extending: true), on: &state, grid: small)
        press(.arrow(.down, extending: true), on: &state, grid: small)
        XCTAssertEqual(state.selection, span(2...3, 2...2))
    }

    func testDensityClampsHoverAndFullyOutOfBoundsSpansWithoutOverflow() {
        var state = GridInteraction()
        _ = state.move(to: GridCell(column: 5, row: 3))
        press(.density(1), on: &state)
        XCTAssertEqual(state.hover, GridCell(column: 3, row: 2))
        _ = state.select(span(4...5, 3...3))
        press(.density(1), on: &state)
        XCTAssertEqual(state.selection, span(3...3, 2...2))
        _ = state.select(span(Int.min...Int.max, Int.min...Int.max))
        state.fit(to: grid)
        XCTAssertEqual(state.selection, span(0...5, 0...3))
    }

    func testEscapeCancelsDragAndSwallowsItsReleaseBeforeAnotherEscapeDismisses() {
        var state = GridInteraction()
        let origin = GridCell(column: 1, row: 1)
        _ = state.begin(at: origin)
        _ = state.drag(to: GridCell(column: 5, row: 3))
        XCTAssertEqual(press(.escape, on: &state), .cancelDrag)
        XCTAssertFalse(state.isDragging)
        XCTAssertNil(state.selection)
        XCTAssertFalse(state.drag(to: origin))
        XCTAssertFalse(state.end(at: origin))
        XCTAssertEqual(press(.apply, on: &state), .none)
        XCTAssertEqual(press(.escape, on: &state, repeating: true), .none)
        XCTAssertEqual(press(.escape, on: &state), .dismiss)
    }

    func testSwapAndDividerDragsHaveEscapePriorityAndBlockOtherKeys() {
        var state = GridInteraction()
        let keys: [GridInteraction.Key] = [.apply, .density(1), .arrow(.right, extending: true)]
        for key in keys {
            XCTAssertEqual(press(key, on: &state, windowDrag: true), .none)
        }
        XCTAssertEqual(press(.escape, on: &state, windowDrag: true), .cancelDrag)
        XCTAssertEqual(press(.escape, on: &state), .dismiss)
    }

    func testKeyboardCannotStealAGridDragAndMouseCanRestartAfterEscape() {
        var state = GridInteraction()
        let origin = GridCell(column: 2, row: 1)
        _ = state.begin(at: origin)
        XCTAssertEqual(press(.density(1), on: &state), .none)
        XCTAssertEqual(press(.arrow(.up, extending: false), on: &state), .none)
        XCTAssertEqual(press(.apply, on: &state), .none)
        XCTAssertTrue(state.isDragging)
        XCTAssertEqual(press(.escape, on: &state), .cancelDrag)
        XCTAssertTrue(state.begin(at: origin))
        XCTAssertTrue(state.end(at: GridCell(column: 0, row: 2)))
        XCTAssertEqual(press(.apply, on: &state), .apply(span(0...2, 1...2)))
    }

    func testHeldApplyOrNumberKeyNeverTriggersASecondAction() {
        var state = GridInteraction()
        _ = state.select(span(5...5, 3...3))
        XCTAssertEqual(press(.apply, on: &state, repeating: true), .none)
        XCTAssertEqual(press(.density(1), on: &state, repeating: true), .none)
        XCTAssertEqual(state.selection, span(5...5, 3...3))
    }
}
