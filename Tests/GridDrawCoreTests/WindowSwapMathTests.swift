import XCTest
import GridDrawCore

final class WindowSwapMathTests: XCTestCase {
    private let grid = GhostGrid()

    func testHorizontalOnePlusThreeFlipsWithoutOverlap() {
        let a = grid.ghost(1, 0...0, 1...2)
        let b = grid.ghost(2, 1...3, 1...2)
        let result = WindowSwapMath.swap(a.span, b.span)
        XCTAssertEqual(result.first, grid.ghost(1, 3...3, 1...2).span)
        XCTAssertEqual(result.second, grid.ghost(2, 0...2, 1...2).span)
        XCTAssertEqual(result.second.colEnd + 1, result.first.colStart)
        let reverse = WindowSwapMath.swap(result.first, result.second)
        XCTAssertEqual(reverse.first, a.span)
        XCTAssertEqual(reverse.second, b.span)
    }

    func testVerticalReverseOrderAndOffsetPreserveHeights() {
        let lower = grid.ghost(2, 1...3, 2...3)
        let upper = grid.ghost(1, 1...3, 1...1)
        let result = WindowSwapMath.swap(lower.span, upper.span)
        XCTAssertEqual(result.first, grid.ghost(2, 1...3, 1...2).span)
        XCTAssertEqual(result.second, grid.ghost(1, 1...3, 3...3).span)
        let reverse = WindowSwapMath.swap(result.first, result.second)
        XCTAssertEqual(reverse.first, lower.span)
        XCTAssertEqual(reverse.second, upper.span)
    }

    func testKeepsConfiguredGapAndOwnWidths() throws {
        let a = grid.ghost(1, 0...0, 0...3)
        let b = grid.ghost(2, 1...3, 0...3)
        let moves = WindowSwapMath.moves(a, b, metrics: grid.metrics)
        let right = try XCTUnwrap(moves.first)
        let left = try XCTUnwrap(moves.last)
        XCTAssertEqual(right.frame.x - left.frame.maxX, 10)
        XCTAssertEqual(right.frame.width, a.localFrame.width)
        XCTAssertEqual(left.frame.width, b.localFrame.width)
        XCTAssertEqual(left.frame.x, a.localFrame.x)
        XCTAssertEqual(right.frame.maxX, b.localFrame.maxX)
    }

    func testWholeEmptyColumnForcesDirectExchange() {
        let a = grid.ghost(1, 0...0, 0...3)
        let b = grid.ghost(2, 2...3, 0...3)
        let result = WindowSwapMath.swap(a.span, b.span)
        XCTAssertEqual(result.first, b.span)
        XCTAssertEqual(result.second, a.span)
    }

    func testAsymmetricAndOverlappingPairsExchangeSpans() {
        let a = grid.ghost(1, 0...1, 0...1)
        for b in [grid.ghost(2, 2...2, 0...3), grid.ghost(3, 1...3, 1...2)] {
            let result = WindowSwapMath.swap(a.span, b.span)
            XCTAssertEqual(result.first, b.span)
            XCTAssertEqual(result.second, a.span)
        }
    }

    func testClippedPreviewExchangesFullGlobalFrames() throws {
        let raw = ScreenRect(x: -65, y: 310, width: 240, height: 150)
        let snapshot = OccupiedCells(windows: [.init(pid: 42, bounds: raw, windowNumber: 1)],
                                     primaryMaxY: 450, overlayFrame: grid.frame, metrics: grid.metrics)
        let a = try XCTUnwrap(snapshot.ghosts().first)
        let b = grid.ghost(2, 2...3, 0...0)
        let moves = WindowSwapMath.moves(a, b, metrics: grid.metrics)
        let move = try XCTUnwrap(moves.last)
        XCTAssertEqual(move.frame, ScreenRect(x: 0, y: 0, width: 175, height: 140))
        XCTAssertEqual(move.destination(overlayFrame: grid.frame, primaryMaxY: 450), raw)
    }

    func testGridMoveConvertsBackToAXOnOffsetScreen() throws {
        let a = grid.ghost(1, 0...0, 0...3)
        let b = grid.ghost(2, 1...3, 0...3)
        let move = try XCTUnwrap(WindowSwapMath.moves(a, b, metrics: grid.metrics).first)
        let overlay = ScreenRect(x: -640, y: 860, width: 450, height: 450)
        XCTAssertEqual(move.destination(overlayFrame: overlay, primaryMaxY: 800),
                       ScreenRect(x: -300, y: -500, width: 100, height: 430))
    }

    func testDirectExchangePreservesOffGridFrames() {
        let a = grid.ghost(1, frame: ScreenRect(x: 25, y: 44, width: 96, height: 93))
        let b = grid.ghost(2, frame: ScreenRect(x: 260, y: 207, width: 142, height: 183))
        let moves = WindowSwapMath.moves(a, b, metrics: grid.metrics)
        XCTAssertEqual(moves.map(\.ghost), [a, b])
        XCTAssertEqual(moves.map(\.frame), [b.localFrame, a.localFrame])
    }
}
