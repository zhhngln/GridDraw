import XCTest
import GridDrawCore

final class GhostGestureTests: XCTestCase {
    private let grid = GhostGrid()
    private var left: GhostWindow { grid.ghost(1, 0...1, 0...3) }
    private var right: GhostWindow { grid.ghost(2, 2...3, 0...3) }
    private var pair: GhostLayout {
        GhostLayout(ghosts: [left, right], metrics: grid.metrics, activeWindow: left.window)
    }

    func testFocusedPillAndDividerInterceptButBodyStartsGridDrawing() throws {
        let layout = pair
        let divider = try XCTUnwrap(layout.dividers.first)
        XCTAssertEqual(layout.handle(x: 30, y: 420), .pill(left))
        XCTAssertEqual(layout.handle(x: 225, y: 300), .divider(divider))
        XCTAssertNil(layout.handle(x: 160, y: 300))
        XCTAssertNil(GhostGesture(in: layout, x: 160, y: 300))
        var selection = GridInteraction()
        XCTAssertTrue(selection.begin(at: grid.metrics.cell(atX: 160, y: 300)))
        XCTAssertTrue(selection.end(at: grid.metrics.cell(atX: 300, y: 150)))
        XCTAssertEqual(selection.selection, grid.ghost(3, 1...2, 1...2).span)
    }

    func testFocusedPillTakesPriorityWhereItOverlapsAnotherDivider() throws {
        let a = grid.ghost(3, frame: ScreenRect(x: 205, y: 130, width: 100, height: 100))
        let layout = GhostLayout(ghosts: [left, right, a], metrics: grid.metrics, activeWindow: a.window)
        let divider = try XCTUnwrap(layout.dividers.first)
        XCTAssertEqual(layout.handle(x: 225, y: 210), .pill(a))
        XCTAssertEqual(layout.handle(x: 225, y: 300), .divider(divider))
    }

    func testClickActivePillDoesNothingAndNeverPreviewsSwap() throws {
        var press = try XCTUnwrap(GhostGesture(in: pair, x: 30, y: 420))
        XCTAssertFalse(press.isDragging)
        press.update(x: 33, y: 424)
        XCTAssertFalse(press.isDragging)
        XCTAssertNil(press.destination)
        XCTAssertTrue(press.preview.isEmpty)
        XCTAssertEqual(press.finish(x: 33, y: 424), .none)
    }

    func testMovementBelowSixPointsStillClicksTheOtherPill() throws {
        var press = try XCTUnwrap(GhostGesture(in: pair, x: 250, y: 420))
        press.update(x: 244.01, y: 420)
        press.update(x: 255.99, y: 420)
        XCTAssertFalse(press.isDragging)
        XCTAssertTrue(press.preview.isEmpty)
        XCTAssertEqual(press.finish(x: 255.99, y: 420), .switchTarget(OverlayTarget(window: right.window)))
    }

    func testExactlySixPointsStartsDragAndReturningCannotClick() throws {
        var press = try XCTUnwrap(GhostGesture(in: pair, x: 250, y: 420))
        press.update(x: 250, y: 414)
        XCTAssertTrue(press.isDragging)
        XCTAssertTrue(press.preview.isEmpty)
        XCTAssertEqual(press.finish(x: 250, y: 420), .none)
    }

    func testDiagonalDistanceCountsEvenOverToolbar() throws {
        var press = try XCTUnwrap(GhostGesture(in: pair, x: 250, y: 420))
        press.update(x: 246, y: 425, overControl: true)
        XCTAssertTrue(press.isDragging)
        XCTAssertNil(press.destination)
        XCTAssertEqual(press.finish(x: 250, y: 420), .none)
    }

    func testPendingReleaseOverToolbarOrJustOutsidePillCannotSwitch() throws {
        var toolbar = try XCTUnwrap(GhostGesture(in: pair, x: 250, y: 420))
        XCTAssertEqual(toolbar.finish(x: 251, y: 420, overControl: true), .none)
        var outside = try XCTUnwrap(GhostGesture(in: pair, x: 239, y: 420))
        XCTAssertEqual(outside.finish(x: 237, y: 420), .none)
        XCTAssertFalse(outside.isDragging)
    }

    func testReleaseWithoutDestinationDiscardsEvenAnExistingSwapPreview() throws {
        for (x, blocked) in [(225.0, false), (500.0, false), (120.0, false), (300.0, true)] {
            var press = try XCTUnwrap(GhostGesture(in: pair, x: 30, y: 420))
            press.update(x: 300, y: 300)
            XCTAssertEqual(press.destination, right)
            XCTAssertEqual(press.preview.count, 2)
            XCTAssertEqual(press.finish(x: x, y: 300, overControl: blocked), .none)
            XCTAssertNil(press.destination)
            XCTAssertTrue(press.preview.isEmpty)
        }
    }

    func testFocusedWindowSwapsWithAlignedNeighborKeepingWidthsAndGap() throws {
        let a = grid.ghost(1, 0...0, 0...3)
        let b = grid.ghost(2, 1...3, 0...3)
        let layout = GhostLayout(ghosts: [a, b], metrics: grid.metrics, activeWindow: a.window)
        var press = try XCTUnwrap(GhostGesture(in: layout, x: 30, y: 420))
        press.update(x: 300, y: 300)
        let preview = press.preview
        XCTAssertEqual(preview.map(\.ghost), [a, b])
        XCTAssertEqual(preview.map(\.frame), [grid.ghost(1, 3...3, 0...3).localFrame,
                                              grid.ghost(2, 0...2, 0...3).localFrame])
        XCTAssertEqual(press.finish(x: 300, y: 300), .swap(preview))
    }

    func testReleaseAloneCanCrossThresholdAndExchangeExactArbitraryFrames() throws {
        let a = grid.ghost(1, frame: ScreenRect(x: 25, y: 44, width: 96, height: 93))
        let b = grid.ghost(2, frame: ScreenRect(x: 260, y: 207, width: 142, height: 183))
        let layout = GhostLayout(ghosts: [a, b], metrics: grid.metrics, activeWindow: a.window)
        var press = try XCTUnwrap(GhostGesture(in: layout, x: 45, y: 117))
        let expected = [GhostMove(ghost: a, frame: b.localFrame, exactScreenRect: b.screenRect),
                        GhostMove(ghost: b, frame: a.localFrame, exactScreenRect: a.screenRect)]
        XCTAssertEqual(press.finish(x: 300, y: 300), .swap(expected))
        XCTAssertTrue(press.isDragging)
    }

    func testFocusedWindowCanAlsoReceiveASwapOnItsPill() throws {
        var press = try XCTUnwrap(GhostGesture(in: pair, x: 250, y: 420))
        let expected = WindowSwapMath.moves(right, left, metrics: grid.metrics)
        XCTAssertEqual(press.finish(x: 30, y: 420), .swap(expected))
    }

    func testLinkedResizeWithFocusOnEitherSideOfVerticalDivider() throws {
        for active in [left, right] {
            let layout = GhostLayout(ghosts: [left, right], metrics: grid.metrics, activeWindow: active.window)
            var drag = try XCTUnwrap(GhostGesture(in: layout, x: 225, y: 300))
            XCTAssertTrue(drag.isDragging)
            drag.update(x: 115, y: 300)
            let expected = [GhostMove(ghost: left, frame: grid.ghost(1, 0...0, 0...3).localFrame),
                            GhostMove(ghost: right, frame: grid.ghost(2, 1...3, 0...3).localFrame)]
            XCTAssertEqual(drag.preview, expected)
            XCTAssertTrue(drag.preview.contains { layout.isTarget($0.ghost) })
            XCTAssertEqual(drag.finish(x: 115, y: 300), .resize(expected))
        }
    }

    func testHorizontalDividerResizesFocusedLowerWindowAndHonorsBlockedRelease() throws {
        let upper = grid.ghost(1, 0...3, 0...1)
        let lower = grid.ghost(2, 0...3, 2...3)
        let layout = GhostLayout(ghosts: [upper, lower], metrics: grid.metrics, activeWindow: lower.window)
        var drag = try XCTUnwrap(GhostGesture(in: layout, x: 300, y: 225))
        drag.update(x: 300, y: 115)
        XCTAssertEqual(drag.preview.map(\.frame), [grid.ghost(1, 0...3, 0...2).localFrame,
                                                   grid.ghost(2, 0...3, 3...3).localFrame])
        var blocked = drag
        XCTAssertEqual(blocked.finish(x: 300, y: 115, overControl: true), .none)
        let preview = drag.preview
        XCTAssertEqual(drag.finish(x: 300, y: 115), .resize(preview))
    }
}
