import XCTest
import GridDrawCore

final class LinkedDividerMathTests: XCTestCase {
    private let grid = GhostGrid()

    private func seams(_ windows: [GhostWindow]) -> [LinkedDivider] {
        LinkedDividerMath.dividers(in: windows, metrics: grid.metrics)
    }

    func testVerticalHitStripAndNearestLine() throws {
        let left = grid.ghost(1, 0...1, 0...3)
        let right = grid.ghost(2, 2...3, 0...3)
        let divider = try XCTUnwrap(seams([right, left]).first)
        XCTAssertEqual(divider.axis, .vertical)
        XCTAssertEqual(divider.line, 2)
        XCTAssertEqual(divider.hitStrip, ScreenRect(x: 219, y: 10, width: 12, height: 430))
        XCTAssertEqual(divider.snappedLine(x: 169, y: 50, metrics: grid.metrics), 1)
        XCTAssertEqual(divider.snappedLine(x: 171, y: 50, metrics: grid.metrics), 2)
        XCTAssertTrue(divider.moves(to: 2, metrics: grid.metrics).isEmpty)
        let moves = divider.moves(to: 1, metrics: grid.metrics)
        XCTAssertEqual(moves.map(\.ghost), [left, right])
        XCTAssertEqual(moves.map(\.frame), [grid.ghost(1, 0...0, 0...3).localFrame,
                                             grid.ghost(2, 1...3, 0...3).localFrame])
    }

    func testHorizontalRowsSnapDownFromTopAndClamp() throws {
        let upper = grid.ghost(1, 1...2, 0...1)
        let lower = grid.ghost(2, 1...2, 2...3)
        let divider = try XCTUnwrap(seams([lower, upper]).first)
        XCTAssertEqual(divider.axis, .horizontal)
        XCTAssertEqual(divider.line, 2)
        XCTAssertEqual(divider.hitStrip, ScreenRect(x: 120, y: 219, width: 210, height: 12))
        XCTAssertEqual(divider.snappedLine(x: 200, y: 900, metrics: grid.metrics), 1)
        XCTAssertEqual(divider.snappedLine(x: 200, y: 171, metrics: grid.metrics), 2)
        XCTAssertEqual(divider.snappedLine(x: 200, y: 169, metrics: grid.metrics), 3)
        XCTAssertEqual(divider.snappedLine(x: 200, y: -900, metrics: grid.metrics), 3)
        let moves = divider.moves(to: 99, metrics: grid.metrics)
        XCTAssertEqual(moves.map(\.frame), [grid.ghost(1, 1...2, 0...2).localFrame,
                                             grid.ghost(2, 1...2, 3...3).localFrame])
    }

    func testTJunctionLinksBothNeighborsAndEnforcesShortestSpan() throws {
        let left = grid.ghost(1, 0...1, 0...3)
        let top = grid.ghost(2, 2...2, 0...0)
        let bottom = grid.ghost(3, 2...3, 1...3)
        let all = seams([left, top, bottom])
        let divider = try XCTUnwrap(all.first { $0.axis == .vertical })
        XCTAssertEqual(divider.before, [left])
        XCTAssertEqual(divider.after.count, 2)
        XCTAssertEqual(divider.limits, 1...2)
        XCTAssertTrue(divider.moves(to: 3, metrics: grid.metrics).isEmpty)
        let moves = divider.moves(to: -10, metrics: grid.metrics)
        XCTAssertEqual(moves.count, 3)
        XCTAssertEqual(moves.first { $0.ghost == left }?.frame.width, 100)
        XCTAssertEqual(moves.first { $0.ghost == top }?.frame.width, 210)
        XCTAssertEqual(moves.first { $0.ghost == bottom }?.frame.width, 320)
    }

    func testContinuousSeamsLinkFourWindowsOnBothAxes() throws {
        let windows = [grid.ghost(1, 0...1, 0...1), grid.ghost(2, 2...3, 0...1),
                       grid.ghost(3, 0...1, 2...3), grid.ghost(4, 2...3, 2...3)]
        let all = seams(windows)
        XCTAssertEqual(all.count, 2)
        for seam in all {
            XCTAssertEqual(seam.before.count, 2)
            XCTAssertEqual(seam.after.count, 2)
            let moves = seam.moves(to: 3, metrics: grid.metrics)
            XCTAssertEqual(moves.count, 4)
            for move in moves {
                let leading = seam.before.contains(move.ghost)
                let length = seam.axis == .vertical ? move.frame.width : move.frame.height
                XCTAssertEqual(length, leading ? 320 : 100)
            }
        }
    }

    func testOneLongWindowLinksEvenSeparatedNeighbors() throws {
        let windows = [grid.ghost(1, 0...1, 0...3), grid.ghost(2, 2...3, 0...0),
                       grid.ghost(3, 2...3, 3...3)]
        let all = seams(windows)
        XCTAssertEqual(all.count, 1)
        let divider = try XCTUnwrap(all.first)
        XCTAssertEqual(divider.moves(to: 3, metrics: grid.metrics).count, 3)
    }

    func testSeparatedRunsStayIndependent() {
        let windows = [grid.ghost(1, 0...1, 0...0), grid.ghost(2, 2...3, 0...0),
                       grid.ghost(3, 0...1, 2...3), grid.ghost(4, 2...3, 2...3)]
        let all = seams(windows)
        XCTAssertEqual(all.count, 2)
        XCTAssertTrue(all.allSatisfy { $0.axis == .vertical && $0.before.count == 1 && $0.after.count == 1 })
    }

    func testRejectsCornersOverlapsAndWidePhysicalGaps() {
        let a = grid.ghost(1, 0...1, 0...1)
        XCTAssertTrue(seams([a, grid.ghost(2, 2...3, 2...3)]).isEmpty)
        XCTAssertTrue(seams([a, grid.ghost(3, 1...2, 1...2)]).isEmpty)
        let offset = grid.ghost(4, frame: ScreenRect(x: 255, y: 230, width: 185, height: 210))
        XCTAssertEqual(offset.span.colStart, 2)
        XCTAssertTrue(seams([a, offset]).isEmpty)
    }

    func testTwoSingleCellNeighborsCannotCollapse() throws {
        let divider = try XCTUnwrap(seams([grid.ghost(1, 1...1, 0...0), grid.ghost(2, 2...2, 0...0)]).first)
        XCTAssertEqual(divider.limits, 2...2)
        XCTAssertTrue(divider.moves(to: 0, metrics: grid.metrics).isEmpty)
        XCTAssertTrue(divider.moves(to: 4, metrics: grid.metrics).isEmpty)
    }
}
