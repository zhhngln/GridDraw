import Foundation
import XCTest
import GridDrawCore

final class WorkspacePlannerTests: XCTestCase {
    private let display = DisplayArea(id: 9, bounds: ScreenRect(x: -450, y: 20, width: 450, height: 340))
    private let grid = GridConfig(columns: 4, rows: 3, margin: 10, gap: 10)
    private let left = GridSpan(colStart: 0, colEnd: 1, rowStart: 0, rowEnd: 2)
    private let right = GridSpan(colStart: 2, colEnd: 3, rowStart: 0, rowEnd: 2)
    private let leftFrame = ScreenRect(x: -440, y: 30, width: 210, height: 320)
    private let rightFrame = ScreenRect(x: -220, y: 30, width: 210, height: 320)

    private func window(_ number: UInt32, _ bundle: String? = "com.Editor", pid: Int32 = 2,
                        frame: ScreenRect? = nil, z: Int = 0) -> OccupiedCells.Window {
        OccupiedCells.Window(pid: pid, bounds: frame ?? leftFrame, windowNumber: number,
                             appName: "Editor", bundleID: bundle, zOrder: z)
    }

    private func layout(_ slots: [WorkspaceLayout.Slot]) -> WorkspaceLayout {
        WorkspaceLayout(name: "Coding", config: grid, slots: slots)
    }

    func testCaptureIncludesFocusedWindowAndRoundsNearGridLinesInFrontToBackOrder() throws {
        let front = window(7, frame: ScreenRect(x: -219.5, y: 31, width: 209, height: 318))
        let back = window(8, "com.Reader", pid: 3, z: 1)
        let saved = try XCTUnwrap(WorkspacePlanner.capture(name: "Coding", config: grid, on: display,
                                                          windows: [back, front]))
        XCTAssertEqual(saved.config, grid)
        XCTAssertEqual(saved.slots, [
            .init(bundleID: "com.Editor", span: right, windowNumber: 7),
            .init(bundleID: "com.Reader", span: left, windowNumber: 8)
        ])
        let plan = try XCTUnwrap(WorkspacePlanner.plan(saved, on: display, windows: [front, back]))
        XCTAssertEqual(plan.placements.map(\.destination), [rightFrame, leftFrame])
        XCTAssertTrue(plan.unmatched.isEmpty)
    }

    func testCaptureExcludesOtherScreensSliversMissingIDsAndDuplicateWindows() throws {
        let other = window(1, frame: ScreenRect(x: 30, y: 20, width: 200, height: 100))
        let sliver = window(2, frame: ScreenRect(x: -15, y: 30, width: 200, height: 100))
        let invalid = window(3, frame: ScreenRect(x: .nan, y: 30, width: 200, height: 100))
        let skipped = [other, sliver, invalid, window(4, nil), window(5, " "), window(6, pid: 0), window(0)]
        XCTAssertNil(WorkspacePlanner.capture(name: "Empty", config: grid, on: display, windows: skipped))
        let saved = try XCTUnwrap(WorkspacePlanner.capture(name: "One", config: grid, on: display,
                                                          windows: skipped + [window(7), window(7)]))
        XCTAssertEqual(saved.slots.count, 1)
        XCTAssertEqual(saved.slots.first?.windowNumber, 7)
    }

    func testPartiallyVisibleWindowCapturesOnlyItsLocalCells() throws {
        let crossing = window(8, frame: ScreenRect(x: -500, y: 30, width: 270, height: 320))
        let saved = try XCTUnwrap(WorkspacePlanner.capture(name: "Split", config: grid,
                                                          on: display, windows: [crossing]))
        XCTAssertEqual(saved.slots.first?.span, left)
    }

    func testReserveExactHintsBeforeFallbackEvenWhenZOrderChanged() throws {
        let saved = layout([.init(bundleID: "COM.EDITOR", span: left, windowNumber: 99),
                            .init(bundleID: "com.Editor", span: right, windowNumber: 8)])
        let plan = try XCTUnwrap(WorkspacePlanner.plan(saved, on: display, windows: [window(8), window(9, z: 1)]))
        XCTAssertEqual(plan.placements.map(\.window.windowNumber), [9, 8])
        XCTAssertEqual(plan.placements.map(\.destination), [leftFrame, rightFrame])
        XCTAssertTrue(plan.unmatched.isEmpty)
    }

    func testMissingFirstSiblingCannotTakeOnlySurvivingHint() throws {
        let missing = WorkspaceLayout.Slot(bundleID: "com.Editor", span: left, windowNumber: 1)
        let saved = layout([missing, .init(bundleID: "com.Editor", span: right, windowNumber: 2)])
        let plan = try XCTUnwrap(WorkspacePlanner.plan(saved, on: display, windows: [window(2), window(2)]))
        XCTAssertEqual(plan.placements.map(\.destination), [rightFrame])
        XCTAssertEqual(plan.unmatched, [missing])
    }

    func testFallbackWithoutHintsUsesEachSiblingOnceInZOrder() throws {
        let saved = layout([.init(bundleID: "com.Editor", span: left), .init(bundleID: "com.Editor", span: right)])
        let windows = [window(4, z: 3), window(5, z: 1), window(6, z: 2)]
        let plan = try XCTUnwrap(WorkspacePlanner.plan(saved, on: display, windows: windows))
        XCTAssertEqual(plan.placements.map(\.window.windowNumber), [5, 6])
        XCTAssertEqual(plan.placements.map(\.span), [left, right])
    }

    func testReusedNumberNeverMatchesWrongBundleEvenWithSameAppName() throws {
        let missing = WorkspaceLayout.Slot(bundleID: "com.Missing", span: left, windowNumber: 8)
        let saved = layout([missing, .init(bundleID: "com.Editor", span: right, windowNumber: 6)])
        let plan = try XCTUnwrap(WorkspacePlanner.plan(saved, on: display, windows: [window(6, "com.Other"), window(8)]))
        XCTAssertEqual(plan.unmatched, [missing])
        XCTAssertEqual(plan.placements.map(\.window.windowNumber), [8])
        XCTAssertEqual(plan.placements.map(\.destination), [rightFrame])
    }

    func testUnavailableOrAmbiguousAppsProduceNoWrites() throws {
        let saved = layout([.init(bundleID: "com.Editor", span: left)])
        let cases: [[OccupiedCells.Window]] = [[], [window(2, pid: 4), window(3, pid: 5)]]
        for windows in cases {
            let plan = try XCTUnwrap(WorkspacePlanner.plan(saved, on: display, windows: windows))
            XCTAssertTrue(plan.placements.isEmpty)
            XCTAssertEqual(plan.unmatched, saved.slots)
        }
    }

    func testFallbackPrefersLocalWindowButExactHintFollowsWindowAcrossDisplays() throws {
        let local = window(4, z: 2)
        let distant = window(5, frame: ScreenRect(x: 500, y: -100, width: 700, height: 600))
        let hints: [UInt32?] = [nil, 5]
        for hint in hints {
            let saved = layout([.init(bundleID: "com.Editor", span: left, windowNumber: hint)])
            let plan = try XCTUnwrap(WorkspacePlanner.plan(saved, on: display, windows: [distant, local]))
            XCTAssertEqual(plan.placements.first?.window, hint == nil ? local : distant)
            XCTAssertEqual(plan.placements.first?.destination, leftFrame)
        }
    }

    func testNewDisplayOriginAndSizeUseTargetVisibleAreaAndOriginalSpacing() throws {
        let above = DisplayArea(id: 10, bounds: ScreenRect(x: 120, y: -850, width: 850, height: 640))
        let saved = layout([.init(bundleID: "com.Editor", span: GridSpan(colStart: 2, colEnd: 3, rowStart: 0, rowEnd: 0))])
        let plan = try XCTUnwrap(WorkspacePlanner.plan(saved, on: above, windows: [window(3)]))
        XCTAssertEqual(plan.config, grid)
        XCTAssertEqual(plan.placements.first?.destination, ScreenRect(x: 550, y: -840, width: 410, height: 200))
    }

    func testClampedDensitySharesRoundedEdgesAndPreservesBottomRightCell() throws {
        let small = DisplayArea(id: 3, bounds: ScreenRect(x: -400, y: 100, width: 400, height: 320))
        let dense = GridConfig(columns: 12, rows: 8, margin: 0, gap: 0)
        let saved = WorkspaceLayout(name: "Dense", config: dense, slots: [
            .init(bundleID: "com.Editor", span: QuickLayout.leftHalf.span(columns: 12, rows: 8)),
            .init(bundleID: "com.Editor", span: QuickLayout.rightHalf.span(columns: 12, rows: 8)),
            .init(bundleID: "com.Editor", span: GridSpan(colStart: 11, colEnd: 11, rowStart: 7, rowEnd: 7))
        ])
        let plan = try XCTUnwrap(WorkspacePlanner.plan(saved, on: small, windows: [window(1), window(2), window(3)]))
        XCTAssertEqual(plan.config, GridConfig(columns: 5, rows: 4, margin: 0, gap: 0))
        XCTAssertEqual(plan.placements.map(\.destination), [
            ScreenRect(x: -400, y: 100, width: 240, height: 320),
            ScreenRect(x: -160, y: 100, width: 160, height: 320),
            ScreenRect(x: -80, y: 340, width: 80, height: 80)
        ])
        XCTAssertTrue(plan.placements.allSatisfy { $0.span.fits(plan.config) })
        XCTAssertEqual(saved.config, dense)
    }

    func testInvalidDisplayOrMalformedLayoutCannotPlanOrOverflow() {
        let saved = layout([.init(bundleID: "com.Editor", span: left)])
        let badSize = ScreenRect(x: 0, y: 0, width: .infinity, height: 500)
        for screen in [DisplayArea(id: 0, bounds: display.bounds), DisplayArea(id: 2, bounds: badSize)] {
            XCTAssertNil(WorkspacePlanner.capture(name: "Invalid", config: grid, on: screen, windows: [window(1)]))
            XCTAssertNil(WorkspacePlanner.plan(saved, on: screen, windows: [window(1)]))
        }
        let invalid = GridSpan(colStart: 0, colEnd: Int.max, rowStart: 0, rowEnd: 1)
        let bad = layout([.init(bundleID: "com.Editor", span: invalid)])
        XCTAssertNil(WorkspacePlanner.plan(bad, on: display, windows: [window(1)]))
        XCTAssertNil(WorkspacePlanner.plan(layout([]), on: display, windows: [window(1)]))
    }
}
