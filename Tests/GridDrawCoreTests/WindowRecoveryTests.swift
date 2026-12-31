import Foundation
import XCTest
import GridDrawCore

final class WindowRecoveryTests: XCTestCase {
    private let frame = ScreenRect(x: -400, y: 20, width: 300, height: 500)

    func testFirstLaunchAndRevocationAreDistinctAcrossLaunches() throws {
        let suite = "GridDrawTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = AppPreferences(defaults: defaults)
        let initial = AccessibilityStatus.required
        XCTAssertEqual(initial.checked(trusted: false, previouslyGranted: preferences.previouslyGrantedAccessibility,
                                       probe: .inconclusive), .required)
        preferences.previouslyGrantedAccessibility = true
        let next = AppPreferences(defaults: defaults)
        XCTAssertEqual(initial.checked(trusted: false, previouslyGranted: next.previouslyGrantedAccessibility,
                                       probe: .inconclusive), .revoked)
    }

    func testRevocationOverridesEvenAPreviousSuccessfulProbe() {
        let revoked = AccessibilityStatus.ready.checked(trusted: false, previouslyGranted: true, probe: .succeeded)
        XCTAssertEqual(revoked, .revoked)
        XCTAssertEqual(revoked.checked(trusted: true, previouslyGranted: true, probe: .succeeded), .ready)
    }

    func testTrustedFlagAloneCannotClearAConfirmedDenial() {
        let stale = AccessibilityStatus.ready.checked(trusted: true, previouslyGranted: true, probe: .denied)
        XCTAssertEqual(stale, .stale)
        XCTAssertEqual(stale.checked(trusted: true, previouslyGranted: true, probe: .inconclusive), .stale)
        XCTAssertEqual(stale.checked(trusted: false, previouslyGranted: true, probe: .denied), .revoked)
        XCTAssertEqual(stale.checked(trusted: true, previouslyGranted: true, probe: .succeeded), .ready)
    }

    func testInconclusiveProbeDoesNotBlamePermissionsForAHungApp() {
        XCTAssertEqual(AccessibilityStatus.required.checked(trusted: true, previouslyGranted: false,
                                                           probe: .inconclusive), .ready)
        XCTAssertEqual(AccessibilityStatus.ready.checked(trusted: true, previouslyGranted: true,
                                                        probe: .inconclusive), .ready)
    }

    func testWindowRestrictionsPreferTheRecoverableCause() {
        XCTAssertEqual(WindowIssue.restriction(fullScreen: true, minimized: true, modal: true), .fullScreen)
        XCTAssertEqual(WindowIssue.restriction(fullScreen: false, minimized: true, modal: true), .minimized)
        XCTAssertEqual(WindowIssue.restriction(fullScreen: false, minimized: false, modal: true), .protectedWindow)
        XCTAssertNil(WindowIssue.restriction(fullScreen: false, minimized: false, modal: false))
    }

    func testFixedSizeCanMoveButCannotResize() {
        var next = frame
        next.x += 100
        let move = WindowAdjustment(original: frame, destination: next)
        XCTAssertTrue(move.moves)
        XCTAssertFalse(move.resizes)
        XCTAssertNil(move.restriction(canMove: true, canResize: false))
        XCTAssertEqual(move.restriction(canMove: false, canResize: true), .protectedWindow)
        next.height += 50
        let both = WindowAdjustment(original: frame, destination: next)
        XCTAssertEqual(both.restriction(canMove: true, canResize: false), .fixedSize)
        XCTAssertNil(both.restriction(canMove: true, canResize: true))
    }

    func testResizeOnlyDoesNotRequirePositionAccess() {
        var next = frame
        next.width += 2
        let change = WindowAdjustment(original: frame, destination: next)
        XCTAssertFalse(change.moves)
        XCTAssertTrue(change.resizes)
        XCTAssertNil(change.restriction(canMove: false, canResize: true))
    }

    func testRoundingNoiseDoesNotCreateAutoSnapWrites() {
        var next = frame
        next.x -= 1
        next.height += 0.75
        let snap = WindowAdjustment(original: frame, destination: next)
        XCTAssertFalse(snap.moves)
        XCTAssertFalse(snap.resizes)
        XCTAssertNil(snap.restriction(canMove: false, canResize: false))
        let restore = WindowAdjustment(original: frame, destination: next, tolerance: 0.5)
        XCTAssertTrue(restore.moves)
        XCTAssertTrue(restore.resizes)
    }

    func testPartialChangesAndAcceptedWritesWithoutReadbackAreUndoable() {
        var next = frame
        next.x += 100
        next.width += 200
        let change = WindowAdjustment(original: frame, destination: next)
        var partial = next
        partial.width = frame.width
        XCTAssertTrue(change.changed(readback: partial, acceptedWrite: false))
        XCTAssertTrue(change.changed(readback: nil, acceptedWrite: true))
        XCTAssertFalse(change.changed(readback: nil, acceptedWrite: false))
        XCTAssertFalse(change.changed(readback: frame, acceptedWrite: true))
    }
}
