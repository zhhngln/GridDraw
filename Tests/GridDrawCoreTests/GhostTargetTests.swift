import XCTest
import GridDrawCore

final class GhostTargetTests: XCTestCase {
    private let grid = GhostGrid()
    private let editor = OverlayTarget(pid: 42, bundleIdentifier: "example.editor", name: "Editor")

    private func window(_ number: UInt32, _ columns: ClosedRange<Int>, pid: Int32 = 42) -> OccupiedCells.Window {
        let bounds = grid.ghost(number, columns, 0...3).screenRect
        return OccupiedCells.Window(pid: pid, bounds: bounds, windowNumber: number,
                                    appName: pid == 42 ? "Editor" : "Maps",
                                    bundleID: pid == 42 ? "example.editor" : "example.maps")
    }

    private func snapshot(_ windows: [OccupiedCells.Window]) -> OccupiedCells {
        OccupiedCells(windows: windows, primaryMaxY: grid.frame.height,
                      overlayFrame: grid.frame, metrics: grid.metrics)
    }

    private func layout(_ snapshot: OccupiedCells, _ target: OverlayTarget) -> GhostLayout {
        GhostLayout(ghosts: snapshot.ghosts(), metrics: grid.metrics,
                    activeWindow: snapshot.targetWindow(for: target))
    }

    func testSoleWindowOfTargetAppKeepsPillAndSharedEdge() throws {
        let a = window(1, 0...1)
        let b = window(2, 2...3, pid: 57)
        let scene = snapshot([b, a])
        let active = scene.targetWindow(for: editor) {
            XCTFail("A single window needs no focus lookup")
            return (nil, nil)
        }
        let layout = GhostLayout(ghosts: scene.ghosts(), metrics: grid.metrics, activeWindow: active)
        XCTAssertEqual(layout.windows.map(\.window), [b, a])
        XCTAssertEqual(layout.pills.map(\.window), [b, a])
        XCTAssertEqual(layout.pills.filter { layout.isTarget($0) }.map(\.window), [a])
        let divider = try XCTUnwrap(layout.dividers.first)
        XCTAssertEqual(divider.before.first, layout.activeTarget)
        XCTAssertEqual(divider.after.first?.window, b)
    }

    func testExactNumberBeatsSiblingOrderAndConflictingBounds() {
        let a = window(1, 0...1)
        let b = window(2, 2...3)
        let scene = snapshot([a, b])
        let active = scene.targetWindow(for: editor) { (2, a.bounds) }
        let layout = GhostLayout(ghosts: scene.ghosts(), metrics: grid.metrics, activeWindow: active)
        XCTAssertEqual(layout.activeTarget?.window, b)
        XCTAssertEqual(layout.pills.map(\.window), [a, b])
        XCTAssertEqual(layout.pills.filter { layout.isTarget($0) }.count, 1)
    }

    func testActivePillRemainsReachableAtIdenticalSiblingBounds() throws {
        let front = window(1, 0...1)
        let focused = window(2, 0...1)
        let scene = snapshot([front, focused])
        let active = scene.targetWindow(for: editor) { (2, nil) }
        let layout = GhostLayout(ghosts: scene.ghosts(), metrics: grid.metrics, activeWindow: active)
        XCTAssertEqual(layout.windows.map(\.window), [front, focused])
        XCTAssertEqual(layout.pills.map(\.window), [focused])
        let pill = try XCTUnwrap(layout.activeTarget)
        XCTAssertEqual(layout.handle(x: 30, y: 420), .pill(pill))
    }

    func testMissingNumberMatchesOriginalUnclippedBoundsThenFallsBackToFront() {
        let front = window(1, 2...3)
        let frame = ScreenRect(x: -15, y: 38, width: 178, height: 180)
        let other = OccupiedCells.Window(pid: 42, bounds: frame, windowNumber: 2)
        let scene = snapshot([front, other])
        var bounds = frame
        bounds.x += 2
        let active = scene.targetWindow(for: editor) { (nil, bounds) }
        let layout = GhostLayout(ghosts: scene.ghosts(), metrics: grid.metrics, activeWindow: active)
        XCTAssertEqual(layout.activeTarget?.window, other)
        XCTAssertEqual(layout.activeTarget?.localFrame.x, 0)
        bounds.x += 0.01
        XCTAssertEqual(scene.targetWindow(for: editor) { (nil, bounds) }, front)
    }

    func testOffDisplayOrUnknownNumberDoesNotLightALocalSibling() {
        let local = window(1, 0...1)
        let remote = OccupiedCells.Window(pid: 42, bounds: ScreenRect(x: 600, y: 10, width: 200, height: 200),
                                          windowNumber: 2)
        let scene = snapshot([local, remote, window(3, 2...3, pid: 57)])
        for number: UInt32 in [2, 3, 99] {
            let active = scene.targetWindow(for: editor) { (number, nil) }
            let layout = GhostLayout(ghosts: scene.ghosts(), metrics: grid.metrics, activeWindow: active)
            XCTAssertNil(layout.activeTarget)
            XCTAssertEqual(layout.pills.map(\.windowNumber), [1, 3])
        }
    }

    func testClickDifferentAppUpdatesMetadataAndMovesOnlyTheRing() throws {
        let a = window(1, 0...1)
        let b = window(2, 2...3, pid: 57)
        let scene = snapshot([a, b])
        let before = layout(scene, editor)
        var press = try XCTUnwrap(GhostGesture(in: before, x: 250, y: 420))
        guard case .switchTarget(let target) = press.finish(x: 250, y: 420) else {
            return XCTFail("Expected a target change")
        }
        XCTAssertEqual(target.pid, 57)
        XCTAssertEqual(target.bundleIdentifier, "example.maps")
        XCTAssertEqual(target.name, "Maps")
        XCTAssertEqual(target.chosenWindow, b)
        let after = layout(scene, target)
        XCTAssertEqual(after.activeTarget?.window, b)
        XCTAssertEqual(before.pills, after.pills)
        XCTAssertEqual(before.dividers, after.dividers)
    }

    func testSameAppClickPinsSpecificWindowAcrossRefreshUntilPickerChoosesApp() throws {
        let a = window(1, 0...1)
        let b = window(2, 2...3)
        let scene = snapshot([a, b])
        var press = try XCTUnwrap(GhostGesture(in: layout(scene, editor), x: 250, y: 420))
        guard case .switchTarget(let target) = press.finish(x: 250, y: 420) else {
            return XCTFail("A sibling is a different target")
        }
        XCTAssertEqual(target.pid, editor.pid)
        XCTAssertEqual(target.chosenWindow?.windowNumber, 2)
        XCTAssertEqual(layout(scene, target).activeTarget?.window, b)
        let moved = window(2, 3...3)
        let refreshed = snapshot([a, moved])
        XCTAssertEqual(refreshed.targetWindow(for: target) {
            XCTFail("Explicit selection must win over the app's focus")
            return (1, nil)
        }, moved)
        XCTAssertNil(editor.chosenWindow)
        XCTAssertEqual(refreshed.targetWindow(for: editor) { (1, nil) }, a)
    }

    func testClosedChoiceResolvesCurrentFocusInsteadOfReusingOldBounds() {
        let chosen = OverlayTarget(window: window(1, 0...1))
        let replacement = window(2, 0...1)
        let focused = window(3, 2...3)
        let scene = snapshot([replacement, focused])
        XCTAssertEqual(scene.targetWindow(for: chosen) { (3, nil) }, focused)
        XCTAssertNil(snapshot([]).targetWindow(for: chosen))
    }
}
