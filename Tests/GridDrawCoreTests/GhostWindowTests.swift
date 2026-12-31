import XCTest
import GridDrawCore

/// Four 100 pt cells on each axis, 10 pt margins and gaps.
struct GhostGrid {
    let frame = ScreenRect(x: 0, y: 0, width: 450, height: 450)
    var metrics: GridMetrics {
        GridMath.metrics(config: GridConfig(columns: 4, rows: 4, margin: 10, gap: 10), visibleFrame: frame)
    }

    func ghost(_ number: UInt32, _ columns: ClosedRange<Int>, _ rows: ClosedRange<Int>) -> GhostWindow {
        let span = GridSpan(colStart: columns.lowerBound, colEnd: columns.upperBound,
                            rowStart: rows.lowerBound, rowEnd: rows.upperBound)
        return ghost(number, frame: metrics.spanRect(span))
    }

    func ghost(_ number: UInt32, frame: ScreenRect) -> GhostWindow {
        let bounds = ScreenCoordinates.appKitToAccessibility(frame, primaryMaxY: self.frame.height)
        let window = OccupiedCells.Window(pid: 42, bounds: bounds, windowNumber: number)
        return GhostWindow(window: window, localFrame: frame, span: metrics.snappedSpan(for: frame))
    }
}

final class GhostWindowTests: XCTestCase {
    private let grid = GhostGrid()

    func testClipsToOffsetDisplayAndPreservesOriginalMetadata() throws {
        let display = ScreenRect(x: -640, y: 860, width: 450, height: 450)
        let rect = ScreenRect(x: -660, y: -530, width: 240, height: 130)
        let raw = OccupiedCells.Window(pid: 91, bounds: rect, windowNumber: 72,
                                       appName: "Maps", bundleID: "example.maps", zOrder: 7)
        let snapshot = OccupiedCells(windows: [raw], primaryMaxY: 800,
                                     overlayFrame: display, metrics: grid.metrics)
        let ghost = try XCTUnwrap(snapshot.ghosts().first)
        XCTAssertEqual(ghost.window, raw)
        XCTAssertEqual(ghost.screenRect, rect)
        XCTAssertEqual(ghost.localFrame, ScreenRect(x: 0, y: 340, width: 220, height: 110))
        XCTAssertEqual(ghost.span, GridSpan(colStart: 0, colEnd: 1, rowStart: 0, rowEnd: 0))
        XCTAssertEqual(ghost.pill, ScreenRect(x: 8, y: 418, width: 24, height: 24))
    }

    func testClampsBottomRightAndOmitsOffscreenWindows() throws {
        let corner = ScreenRect(x: 340, y: 340, width: 500, height: 500)
        let outside = ScreenRect(x: 450, y: 100, width: 100, height: 100)
        let snapshot = OccupiedCells(windows: [.init(pid: 3, bounds: corner), .init(pid: 4, bounds: outside)],
                                     primaryMaxY: 450, overlayFrame: grid.frame, metrics: grid.metrics)
        let ghosts = snapshot.ghosts()
        XCTAssertEqual(ghosts.count, 1)
        let ghost = try XCTUnwrap(ghosts.first)
        XCTAssertEqual(ghost.localFrame, ScreenRect(x: 340, y: 0, width: 110, height: 110))
        XCTAssertEqual(ghost.span, grid.ghost(1, 3...3, 3...3).span)
        XCTAssertNil(ghost.pill)
    }

    func testZOrderAndExactIDExclusionWithIdenticalSiblingFrames() {
        let bounds = grid.ghost(1, 0...1, 0...2).screenRect
        let windows: [OccupiedCells.Window] = [
            .init(pid: 5, bounds: bounds, windowNumber: 44, zOrder: 9),
            .init(pid: 5, bounds: bounds, windowNumber: 21, zOrder: 0),
            .init(pid: 6, bounds: bounds, windowNumber: 33, zOrder: 4)
        ]
        let snapshot = OccupiedCells(windows: windows, primaryMaxY: 450, overlayFrame: grid.frame, metrics: grid.metrics)
        XCTAssertEqual(snapshot.ghosts().map(\.windowNumber), [21, 33, 44])
        XCTAssertEqual(snapshot.ghosts(excludingPID: 5, windowNumber: 44).map(\.windowNumber), [21, 33])
        XCTAssertEqual(snapshot.ghosts(excludingPID: 5).map(\.windowNumber), [33, 44])
        XCTAssertEqual(snapshot.ghosts(excludingPID: 5, windowNumber: 99).count, 3)
    }

    func testFrameFallbackOmitsOneSiblingWithinTwoPoints() {
        let a = grid.ghost(1, 0...0, 0...3)
        let b = grid.ghost(2, 1...1, 0...3)
        let snapshot = OccupiedCells(windows: [a.window, b.window], primaryMaxY: 450,
                                     overlayFrame: grid.frame, metrics: grid.metrics)
        var bounds = b.screenRect
        bounds.x += 2
        XCTAssertEqual(snapshot.ghosts(excludingPID: 42, targetBounds: bounds), [a])
        bounds.x += 0.01
        XCTAssertEqual(snapshot.ghosts(excludingPID: 42, targetBounds: bounds), [b])
    }

    func testTinyWindowSnapsToOneCellWithoutAPill() {
        let tiny = grid.ghost(5, frame: ScreenRect(x: 124, y: 214, width: 10, height: 6))
        XCTAssertEqual(tiny.span, GridSpan(colStart: 1, colEnd: 1, rowStart: 2, rowEnd: 2))
        XCTAssertNil(tiny.pill)
    }

    func testOverlappingPillsAndTargetsPreferFrontWindow() {
        let front = grid.ghost(1, 0...1, 0...1)
        let back = grid.ghost(2, 0...2, 0...3)
        let source = grid.ghost(3, 3...3, 0...3)
        let layout = GhostLayout(ghosts: [front, back, source], metrics: grid.metrics)
        XCTAssertEqual(layout.pills, [front, source])
        XCTAssertEqual(layout.handle(x: 27, y: 420), .pill(front))
        XCTAssertEqual(layout.target(x: 100, y: 300, excluding: source), front)
        XCTAssertEqual(layout.target(x: 100, y: 100, excluding: source), back)
        XCTAssertNil(layout.target(x: 380, y: 200, excluding: source))
        XCTAssertNil(layout.target(x: 460, y: 200, excluding: source))
    }

    func testPillWinsOverDividerAndBodyStillDraws() throws {
        let a = grid.ghost(1, 0...1, 0...3)
        let b = grid.ghost(2, 2...3, 0...3)
        let c = grid.ghost(3, frame: ScreenRect(x: 205, y: 130, width: 100, height: 100))
        let layout = GhostLayout(ghosts: [c, a, b], metrics: grid.metrics)
        let divider = try XCTUnwrap(layout.dividers.first)
        XCTAssertEqual(layout.handle(x: 225, y: 210), .pill(c))
        XCTAssertEqual(layout.handle(x: 225, y: 300), .divider(divider))
        XCTAssertNil(layout.handle(x: 160, y: 300))
    }

    func testMissingIconHasNoInvisibleHitTarget() {
        let ghost = grid.ghost(1, 0...2, 0...2)
        let layout = GhostLayout(ghosts: [ghost], metrics: grid.metrics, hasIcon: { _ in false })
        XCTAssertTrue(layout.pills.isEmpty)
        XCTAssertNil(layout.handle(x: 27, y: 420))
    }

    func testEverySpanRoundTripsOnFractionalGrid() {
        let metrics = GridMath.metrics(config: GridConfig(columns: 7, rows: 5, margin: 13, gap: 7),
                                       visibleFrame: ScreenRect(x: 0, y: 0, width: 1000, height: 722))
        for left in 0..<7 {
            for right in left..<7 {
                for top in 0..<5 {
                    for bottom in top..<5 {
                        let span = GridSpan(colStart: left, colEnd: right, rowStart: top, rowEnd: bottom)
                        XCTAssertEqual(metrics.snappedSpan(for: metrics.spanRect(span)), span)
                    }
                }
            }
        }
    }
}
