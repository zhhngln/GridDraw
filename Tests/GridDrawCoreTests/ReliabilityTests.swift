import XCTest
import GridDrawCore

final class ReliabilityTests: XCTestCase {
    private let left = ScreenRect(x: 10, y: 30, width: 300, height: 400)
    private let right = ScreenRect(x: 315, y: 30, width: 500, height: 400)

    func testBatchUndoKeepsSiblingIDsAndPopsOnlyOnSuccess() {
        let stack = SnapUndoStack()
        let single = SnapUndoRecord(pid: 7, frame: right)
        let batch = SnapUndoRecord(windows: [
            WindowSnapshot(pid: 11, windowNumber: 99, frame: left, movedFrame: right),
            WindowSnapshot(pid: 11, windowNumber: 100, frame: right, movedFrame: left)
        ])
        stack.push(single)
        stack.push(batch)
        XCTAssertEqual(stack.peek(), batch)
        XCTAssertFalse(stack.restoreLast { record in
            XCTAssertEqual(record.windows.map(\.windowNumber), [99, 100])
            return false
        })
        XCTAssertTrue(stack.canUndo)
        XCTAssertEqual(stack.peek(), batch)
        XCTAssertTrue(stack.restoreLast { $0 == batch })
        XCTAssertEqual(stack.peek(), single)
        XCTAssertEqual(stack.pop(), single)
        XCTAssertFalse(stack.canUndo)
        XCTAssertFalse(stack.restoreLast { _ in XCTFail("No batch available"); return true })
    }

    func testSnapshotKeepsOriginalAndFallbackIdentitySeparate() {
        let key = UUID()
        let snapshot = WindowSnapshot(pid: 5, frame: left, movedFrame: right, title: "Example", referenceID: key)
        let stack = SnapUndoStack()
        stack.push(SnapUndoRecord(windows: [snapshot]))
        XCTAssertNil(stack.peek()?.windows.first?.windowNumber)
        XCTAssertEqual(stack.peek()?.windows.first?.referenceID, key)
        XCTAssertEqual(stack.peek()?.windows.first?.movedFrame, right)
        XCTAssertEqual(stack.pop()?.frame, left)
    }

    func testRejectsUnmodifiedTypingAndShiftOnly() {
        let codes: [UInt32] = [0, 5, 18, 49, 36, 123]
        for code in codes {
            XCTAssertFalse(HotkeyChord(keyCode: code, command: false, option: false).hasRequiredModifiers)
            XCTAssertFalse(HotkeyChord(keyCode: code, command: false, option: false, shift: true).hasRequiredModifiers)
        }
    }

    func testCommandOptionOrControlAloneIsEnough() {
        XCTAssertTrue(HotkeyChord(keyCode: 0, option: false).hasRequiredModifiers)
        XCTAssertTrue(HotkeyChord(keyCode: 0, command: false).hasRequiredModifiers)
        XCTAssertTrue(HotkeyChord(keyCode: 0, command: false, option: false, control: true).hasRequiredModifiers)
    }

    func testF1ThroughF20WorkWithoutModifiers() {
        let codes: [UInt32] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
                               103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
        for (index, code) in codes.enumerated() {
            let chord = HotkeyChord(keyCode: code, command: false, option: false)
            XCTAssertTrue(chord.hasRequiredModifiers)
            XCTAssertEqual(chord.displayString, "F\(index + 1)")
        }
    }

    func testDuplicateRequiresSameKeyAndModifiers() {
        let reserved: [HotkeyChord] = [.drawDefault, .undoDefault]
        XCTAssertTrue(HotkeyChord(keyCode: 5).conflicts(with: reserved))
        XCTAssertTrue(HotkeyChord(keyCode: 6).conflicts(with: reserved))
        XCTAssertFalse(HotkeyChord(keyCode: 5, shift: true).conflicts(with: reserved))
        XCTAssertFalse(HotkeyChord.applyDefault.conflicts(with: reserved))
    }

    func testSavedRuleMustFitBothGridDimensions() {
        let grid = GridConfig(columns: 6, rows: 4)
        XCTAssertTrue(GridSpan(colStart: 0, colEnd: 5, rowStart: 0, rowEnd: 3).fits(grid))
        XCTAssertFalse(GridSpan(colStart: 6, colEnd: 11, rowStart: 0, rowEnd: 3).fits(grid))
        XCTAssertFalse(GridSpan(colStart: 0, colEnd: 5, rowStart: 2, rowEnd: 4).fits(grid))
        XCTAssertFalse(GridSpan(colStart: -1, colEnd: 3, rowStart: 2, rowEnd: 3).fits(grid))
    }
}
