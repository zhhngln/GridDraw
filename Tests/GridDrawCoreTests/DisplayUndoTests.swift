import Foundation
import XCTest
import GridDrawCore

final class DisplayUndoTests: XCTestCase {
    private let left = DisplayArea(id: 2, bounds: ScreenRect(x: -1200, y: -300, width: 1200, height: 800))
    private let right = DisplayArea(id: 1, bounds: ScreenRect(x: 0, y: 30, width: 1600, height: 900))
    private let old = ScreenRect(x: -900, y: -100, width: 600, height: 400)
    private let moved = ScreenRect(x: 100, y: 130, width: 800, height: 450)

    func testLargestOverlapWinsAcrossDisplaysAndTiesStayStable() {
        var frame = ScreenRect(x: -150, y: 100, width: 400, height: 250)
        XCTAssertEqual(DisplayArea.bestMatch(for: frame, in: [left, right]), right)
        frame.x = -200
        XCTAssertEqual(DisplayArea.bestMatch(for: frame, in: [left, right]), left)
        frame.x = -250
        XCTAssertEqual(DisplayArea.bestMatch(for: frame, in: [right, left]), left)
    }

    func testInvalidCoordinatesZeroAreaAndDisjointScreensNeverMatch() {
        for frame in [ScreenRect(x: 1600, y: 40, width: 100, height: 50),
                      ScreenRect(x: 0, y: 40, width: 0, height: 80),
                      ScreenRect(x: .nan, y: 40, width: 100, height: 50),
                      ScreenRect(x: 0, y: 50, width: 100, height: .infinity)] {
            XCTAssertNil(DisplayArea.bestMatch(for: frame, in: [left, right]))
            XCTAssertNil(right.restore(frame, on: [right]))
        }
        XCTAssertNil(DisplayArea.bestMatch(for: old, in: [DisplayArea(id: 0, bounds: left.bounds)]))
    }

    func testUnchangedPointSpacePreservesExactFractionalFrame() {
        let original = ScreenRect(x: -200.5, y: 123.5, width: 250.25, height: 200.125)
        XCTAssertEqual(left.restore(original, on: [right, left]), original)
    }

    func testPrimaryAndScaleChangePreservesRelativePlacementInPoints() {
        let above = DisplayArea(id: 2, bounds: ScreenRect(x: 125, y: -1600, width: 1800, height: 1600))
        XCTAssertEqual(left.restore(old, on: [right, above]),
                       ScreenRect(x: 575, y: -1200, width: 900, height: 800))
        let translated = DisplayArea(id: 2, bounds: ScreenRect(x: 1600, y: 80, width: 1200, height: 800))
        XCTAssertEqual(left.restore(old, on: [translated]),
                       ScreenRect(x: 1900, y: 280, width: 600, height: 400))
    }

    func testReconfiguredDisplayContainsOversizedAndPartiallyOffscreenWindows() {
        let small = DisplayArea(id: 2, bounds: ScreenRect(x: 100, y: 60, width: 600, height: 400))
        let large = ScreenRect(x: -1400, y: -600, width: 1600, height: 1500)
        XCTAssertEqual(left.restore(large, on: [small]), small.bounds)
        let clipped = ScreenRect(x: -100, y: 400, width: 400, height: 200)
        XCTAssertEqual(left.restore(clipped, on: [small]), ScreenRect(x: 500, y: 360, width: 200, height: 100))
    }

    func testDisconnectNeverSubstitutesADifferentDisplayAtTheSameOrigin() {
        XCTAssertNil(left.restore(old, on: [DisplayArea(id: 55, bounds: left.bounds)]))
        XCTAssertNil(left.restore(old, on: []))
        XCTAssertNil(left.restore(old, on: [DisplayArea(id: 2, bounds: ScreenRect(x: 0, y: 0, width: 0, height: 0))]))
    }

    private var batch: SnapUndoRecord {
        SnapUndoRecord(windows: [
            WindowSnapshot(pid: 7, windowNumber: 4, frame: moved, display: right),
            WindowSnapshot(pid: 7, windowNumber: 5, frame: old, display: left)
        ])
    }

    func testClosedSiblingIsSkippedBeforeCheckingItsOfflineDisplay() throws {
        let targets = try batch.restorationTargets(on: [right]) { $0.windowNumber == 5 }
        XCTAssertEqual(targets.count, 1)
        XCTAssertEqual(targets.first?.window.windowNumber, 4)
        XCTAssertEqual(targets.first?.destination, moved)
        XCTAssertTrue(try batch.restorationTargets(on: []) { _ in true }.isEmpty)
    }

    func testLiveOfflineSiblingKeepsEntireBatchUntilReconnect() {
        let stack = SnapUndoStack()
        stack.push(batch)
        XCTAssertThrowsError(try batch.restorationTargets(on: [right]) { _ in false }) { error in
            XCTAssertEqual(error as? WindowIssue, .displayUnavailable)
        }
        XCTAssertFalse(stack.restoreLast { record in
            (try? record.restorationTargets(on: [right]) { _ in false }) != nil
        })
        XCTAssertEqual(stack.peek(), batch)
        XCTAssertTrue(stack.restoreLast { record in
            let targets = try? record.restorationTargets(on: [right, left]) { _ in false }
            return targets?.count == 2
        })
        XCTAssertFalse(stack.canUndo)
    }

    func testTransientLivenessFailureDoesNotCountAsClosed() {
        XCTAssertThrowsError(try batch.restorationTargets(on: [left, right]) { snapshot in
            if snapshot.windowNumber == 5 { throw WindowIssue.unresponsive }
            return false
        }) { error in
            XCTAssertEqual(error as? WindowIssue, .unresponsive)
        }
    }

    func testKnownIDRejectsMissingAndDifferentSiblingsEvenAtDestination() {
        let snapshot = batch.windows[0]
        let numbers: [UInt32?] = [nil, 4, 9]
        for candidate in numbers {
            XCTAssertEqual(snapshot.accepts(number: candidate, current: moved, currentTitle: nil,
                                             destination: moved, retryFrame: nil, displays: [left, right]), candidate == 4)
        }
    }

    func testNoIDFallbackChecksTitleFrameAndPartialRetry() {
        let snapshot = WindowSnapshot(pid: 11, frame: old, movedFrame: moved, title: "Document",
                                      display: left, movedDisplay: right)
        func accepts(_ actual: ScreenRect, title: String = "Document", retry: ScreenRect? = nil) -> Bool {
            snapshot.accepts(number: nil, current: actual, currentTitle: title,
                             destination: old, retryFrame: retry, displays: [left, right])
        }
        XCTAssertTrue(accepts(moved))
        XCTAssertFalse(accepts(moved, title: "Other"))
        var intermediate = moved
        intermediate.x = old.x
        XCTAssertFalse(accepts(intermediate))
        XCTAssertTrue(accepts(intermediate, retry: intermediate))
        XCTAssertFalse(accepts(moved, retry: intermediate))
        XCTAssertTrue(accepts(old, retry: intermediate))
    }

    func testNoIDFallbackAcceptsRemappedFrameAfterOriginChange() {
        let snapshot = WindowSnapshot(pid: 11, frame: old, movedFrame: moved, display: left, movedDisplay: right)
        let screen = DisplayArea(id: 1, bounds: ScreenRect(x: 50, y: 70, width: 1600, height: 900))
        let current = ScreenRect(x: 150, y: 170, width: 800, height: 450)
        XCTAssertTrue(snapshot.accepts(number: nil, current: current, currentTitle: nil,
                                       destination: old, retryFrame: nil, displays: [left, screen]))
    }

    func testCapacityReturnsOnlyEvictedRecordsForReferenceCleanup() {
        let stack = SnapUndoStack(capacity: 2)
        let first = SnapUndoRecord(pid: 1, frame: old)
        let last = SnapUndoRecord(pid: 2, frame: moved)
        XCTAssertNil(stack.push(first))
        XCTAssertNil(stack.push(batch))
        XCTAssertEqual(stack.push(last), first)
        XCTAssertEqual(stack.pop(), last)
        XCTAssertEqual(stack.pop(), batch)
        XCTAssertFalse(stack.canUndo)
    }
}
