import Foundation
import XCTest
import GridDrawCore

final class WindowCompatibilityTests: XCTestCase {
    private let frame = ScreenRect(x: 40, y: 60, width: 800, height: 600)

    func testOptionalMetadataErrorsAreAbsentRatherThanLocked() {
        let absent: [AXCallStatus] = [
            .failure, .illegalArgument, .actionUnsupported, .attributeUnsupported, .noValue, .notImplemented, .other
        ]
        for status in absent {
            XCTAssertEqual(WindowCompatibility.optionalProbe(status), .absent, status.rawValue)
        }
        XCTAssertEqual(WindowCompatibility.optionalProbe(.success), .present)
        XCTAssertEqual(WindowCompatibility.optionalProbe(.apiDisabled), .abort(.permission))
        XCTAssertEqual(WindowCompatibility.optionalProbe(.cannotComplete), .abort(.unresponsive))
        XCTAssertEqual(WindowCompatibility.optionalProbe(.invalidUIElement), .abort(.changed))
    }

    func testMissingOrCustomSubroleIsNotAModalDialog() {
        XCTAssertFalse(WindowCompatibility.isModal(role: "AXWindow", subrole: nil, modalFlag: false))
        XCTAssertFalse(WindowCompatibility.isModal(role: nil, subrole: nil, modalFlag: false))
        XCTAssertFalse(WindowCompatibility.isModal(role: "AXWindow", subrole: "AXStandardWindow", modalFlag: false))
        XCTAssertFalse(WindowCompatibility.isModal(role: "AXWindow", subrole: "AXBlueStacksWindow", modalFlag: false))
        XCTAssertTrue(WindowCompatibility.isModal(role: "AXWindow", subrole: "AXDialog", modalFlag: false))
        XCTAssertTrue(WindowCompatibility.isModal(role: "AXWindow", subrole: "AXSystemDialog", modalFlag: false))
        XCTAssertTrue(WindowCompatibility.isModal(role: "AXSheet", subrole: nil, modalFlag: false))
        XCTAssertTrue(WindowCompatibility.isModal(role: "AXWindow", subrole: "AXStandardWindow", modalFlag: true))
    }

    func testInaccurateSettableFlagsDoNotBlockTheWrite() {
        XCTAssertTrue(WindowCompatibility.shouldAttemptWrite(settableProbe: false))
        XCTAssertTrue(WindowCompatibility.shouldAttemptWrite(settableProbe: nil))
        XCTAssertTrue(WindowCompatibility.shouldAttemptWrite(settableProbe: true))
    }

    func testFailedSizeWriteStillAttemptsPosition() {
        XCTAssertTrue(WindowCompatibility.shouldContinueWriting(after: .failure))
        XCTAssertTrue(WindowCompatibility.shouldContinueWriting(after: .illegalArgument))
        XCTAssertTrue(WindowCompatibility.shouldContinueWriting(after: .attributeUnsupported))
        XCTAssertTrue(WindowCompatibility.shouldContinueWriting(after: .actionUnsupported))
        XCTAssertTrue(WindowCompatibility.shouldContinueWriting(after: .success))
        XCTAssertFalse(WindowCompatibility.shouldContinueWriting(after: .apiDisabled))
        XCTAssertFalse(WindowCompatibility.shouldContinueWriting(after: .cannotComplete))
        XCTAssertFalse(WindowCompatibility.shouldContinueWriting(after: .invalidUIElement))
    }

    func testLockOrFixedSizeRequiresAFailedWriteAndAnUnchangedFrame() {
        var moved = frame
        moved.x += 120
        let move = WindowAdjustment(original: frame, destination: moved)
        XCTAssertEqual(
            WindowCompatibility.writeOutcome(change: move, readback: frame, writeFailed: true, tolerance: 1),
            .constrained
        )
        XCTAssertEqual(
            WindowCompatibility.writeOutcome(change: move, readback: frame, writeFailed: true, tolerance: 1, modal: true),
            .protectedWindow
        )
        XCTAssertNil(WindowCompatibility.writeOutcome(change: move, readback: moved, writeFailed: false, tolerance: 1, modal: true))
        XCTAssertNil(WindowCompatibility.writeOutcome(change: move, readback: moved, writeFailed: false, tolerance: 1))
        XCTAssertEqual(
            WindowCompatibility.writeOutcome(change: move, readback: moved, writeFailed: true, tolerance: 1),
            nil
        )

        var resized = frame
        resized.width += 80
        let resize = WindowAdjustment(original: frame, destination: resized)
        XCTAssertEqual(
            WindowCompatibility.writeOutcome(change: resize, readback: frame, writeFailed: true, tolerance: 1),
            .fixedSize
        )
        var partial = frame
        partial.x += 40
        XCTAssertEqual(
            WindowCompatibility.writeOutcome(change: move, readback: partial, writeFailed: true, tolerance: 1),
            .constrained
        )
    }

    func testFailedFrameReadsAreNotReportedAsLocked() {
        XCTAssertEqual(WindowCompatibility.frameReadIssue(.failure), .changed)
        XCTAssertEqual(WindowCompatibility.frameReadIssue(.illegalArgument), .changed)
        XCTAssertEqual(WindowCompatibility.frameReadIssue(.noValue), .changed)
        XCTAssertEqual(WindowCompatibility.frameReadIssue(.apiDisabled), .permission)
        XCTAssertEqual(WindowCompatibility.frameReadIssue(.cannotComplete), .unresponsive)
        XCTAssertEqual(WindowCompatibility.frameReadIssue(.invalidUIElement), .changed)
    }
}
