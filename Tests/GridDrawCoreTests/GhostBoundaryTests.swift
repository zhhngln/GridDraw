import XCTest
import GridDrawCore

final class GhostBoundaryTests: XCTestCase {
    private let grid = GhostGrid()

    private func clipped(_ bounds: ScreenRect) throws -> GhostWindow {
        let window = OccupiedCells.Window(pid: 7, bounds: bounds, windowNumber: 55)
        let snapshot = OccupiedCells(windows: [window], primaryMaxY: 450,
                                     overlayFrame: grid.frame, metrics: grid.metrics)
        return try XCTUnwrap(snapshot.ghosts().first)
    }

    func testSliverRemainsAnOutlineWithoutADropTargetOrDivider() throws {
        let sliver = try clipped(ScreenRect(x: -500, y: 10, width: 610, height: 430))
        let right = grid.ghost(2, 1...3, 0...3)
        let layout = GhostLayout(ghosts: [sliver, right], metrics: grid.metrics)
        XCTAssertNil(sliver.pill)
        XCTAssertEqual(layout.windows, [right])
        XCTAssertNil(layout.target(x: 80, y: 180, excluding: right))
        XCTAssertTrue(layout.dividers.isEmpty)
        XCTAssertTrue(WindowSwapMath.moves(sliver, right, metrics: grid.metrics).isEmpty)
    }

    func testExactlyAQuarterVisibleStillHasAHandle() throws {
        let ghost = try clipped(ScreenRect(x: -300, y: 100, width: 400, height: 200))
        XCTAssertNotNil(ghost.pill)
        XCTAssertTrue(GhostLayout(ghosts: [ghost], metrics: grid.metrics).pills.contains(ghost))
    }

    func testDirectExchangeFitsAnUnreachableTitleBarAndUsesThePreviewForAX() throws {
        let upper = try clipped(ScreenRect(x: 20, y: -40, width: 125, height: 180))
        let lower = grid.ghost(2, 2...3, 2...3)
        let moves = WindowSwapMath.moves(upper, lower, metrics: grid.metrics)
        let move = try XCTUnwrap(moves.last)
        XCTAssertNil(move.exactScreenRect)
        XCTAssertEqual(move.frame, ScreenRect(x: 20, y: 270, width: 125, height: 180))
        XCTAssertEqual(move.destination(overlayFrame: grid.frame, primaryMaxY: 450),
                       ScreenRect(x: 20, y: 0, width: 125, height: 180))
    }

    func testOversizeDirectExchangeFitsVisibleBounds() throws {
        let wide = try clipped(ScreenRect(x: -100, y: 30, width: 640, height: 200))
        let lower = grid.ghost(2, 3...3, 3...3)
        let move = try XCTUnwrap(WindowSwapMath.moves(wide, lower, metrics: grid.metrics).last)
        XCTAssertEqual(move.frame, ScreenRect(x: 0, y: 220, width: 450, height: 200))
        XCTAssertNil(move.exactScreenRect)
    }

    func testInvalidAndDuplicateTargetsDoNotGenerateMoves() {
        let ghost = grid.ghost(1, 0...1, 0...3)
        let span = GridSpan(colStart: 0, colEnd: Int.max, rowStart: 0, rowEnd: 1)
        let other = grid.ghost(2, 2...3, 0...3)
        let invalid = GhostWindow(window: other.window, localFrame: other.localFrame, span: span)
        XCTAssertTrue(WindowSwapMath.moves(ghost, ghost, metrics: grid.metrics).isEmpty)
        XCTAssertTrue(WindowSwapMath.moves(ghost, invalid, metrics: grid.metrics).isEmpty)
        XCTAssertTrue(LinkedDividerMath.dividers(in: [ghost, invalid], metrics: grid.metrics).isEmpty)
    }

    func testMalformedSpanCannotOverflowTheInclusiveSwapOrSnapIndex() {
        let invalid = GridSpan(colStart: 0, colEnd: Int.max, rowStart: 0, rowEnd: 1)
        let other = grid.ghost(1, 0...1, 0...1).span
        let result = WindowSwapMath.swap(invalid, other)
        XCTAssertEqual(result.first, invalid)
        XCTAssertEqual(result.second, other)
        let unknown = ScreenRect(x: .nan, y: .nan, width: 100, height: 100)
        XCTAssertEqual(grid.metrics.snappedSpan(for: unknown), grid.ghost(1, 0...0, 0...0).span)
    }

    func testExtremePointerCoordinatesClampBeforeIntegerConversion() throws {
        let left = grid.ghost(1, 0...1, 0...3)
        let right = grid.ghost(2, 2...3, 0...3)
        let divider = try XCTUnwrap(LinkedDividerMath.dividers(in: [left, right], metrics: grid.metrics).first)
        XCTAssertEqual(divider.snappedLine(x: -Double.infinity, y: 0, metrics: grid.metrics), 1)
        XCTAssertEqual(divider.snappedLine(x: .greatestFiniteMagnitude, y: 0, metrics: grid.metrics), 3)
        XCTAssertEqual(divider.snappedLine(x: .nan, y: 0, metrics: grid.metrics), divider.line)
        XCTAssertEqual(divider.moves(to: Int.min, metrics: grid.metrics).first?.frame.width, 100)
        XCTAssertEqual(divider.moves(to: Int.max, metrics: grid.metrics).last?.frame.width, 100)
        let far = ScreenRect(x: .greatestFiniteMagnitude, y: -Double.greatestFiniteMagnitude, width: 100, height: 100)
        XCTAssertEqual(grid.metrics.snappedSpan(for: far), grid.ghost(1, 3...3, 3...3).span)
    }

    func testFixedDividerDoesNotInterceptDrawingBetweenSingleCells() {
        let pair = [grid.ghost(1, 1...1, 0...0), grid.ghost(2, 2...2, 0...0)]
        let layout = GhostLayout(ghosts: pair, metrics: grid.metrics)
        XCTAssertTrue(layout.dividers.isEmpty)
        XCTAssertNil(layout.handle(x: 225, y: 365))
    }

    func testHorizontalLinkedResizeRemainsInsideFractionalMargins() throws {
        let frame = ScreenRect(x: 0, y: 0, width: 913.5, height: 711.5)
        let metrics = GridMath.metrics(config: GridConfig(columns: 7, rows: 5, margin: 13, gap: 7), visibleFrame: frame)
        let spans = [GridSpan(colStart: 0, colEnd: 6, rowStart: 0, rowEnd: 1),
                     GridSpan(colStart: 0, colEnd: 6, rowStart: 2, rowEnd: 4)]
        let windows = spans.enumerated().map { index, span -> OccupiedCells.Window in
            let bounds = ScreenCoordinates.appKitToAccessibility(metrics.spanRect(span), primaryMaxY: frame.height)
            return OccupiedCells.Window(pid: 7, bounds: bounds, windowNumber: UInt32(index + 1))
        }
        let ghosts = OccupiedCells(windows: windows, primaryMaxY: frame.height, overlayFrame: frame, metrics: metrics).ghosts()
        let divider = try XCTUnwrap(LinkedDividerMath.dividers(in: ghosts, metrics: metrics).first)
        XCTAssertEqual(divider.axis, .horizontal)
        for line in [Int.min, 1, 3, 4, Int.max] {
            let moves = divider.moves(to: line, metrics: metrics)
            let top = try XCTUnwrap(moves.first?.frame)
            let bottom = try XCTUnwrap(moves.last?.frame)
            XCTAssertEqual(top.maxY, frame.maxY - 13, accuracy: 0.001)
            XCTAssertEqual(bottom.y, 13, accuracy: 0.001)
            XCTAssertEqual(top.y - bottom.maxY, 7, accuracy: 0.001)
            XCTAssertGreaterThanOrEqual(min(top.height, bottom.height), metrics.cellHeight - 0.001)
        }
    }
}
