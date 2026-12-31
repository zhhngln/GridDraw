import Foundation
import XCTest
import GridDrawCore

final class WorkspaceLayoutStoreTests: XCTestCase {
    private let suite = "GridDrawTests.\(UUID().uuidString)"
    private var defaults: UserDefaults!
    private let grid = GridConfig(columns: 8, rows: 4, margin: 16, gap: 0)
    private let span = GridSpan(colStart: 0, colEnd: 3, rowStart: 0, rowEnd: 3)

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    private func layout(_ name: String = "Coding") -> WorkspaceLayout {
        WorkspaceLayout(name: name, config: grid, slots: [
            .init(bundleID: "example.Editor", span: span, windowNumber: 41),
            .init(bundleID: "example.Editor", span: QuickLayout.rightHalf.span(columns: 8, rows: 4))
        ])
    }

    func testRoundTripKeepsIdentityOrderGridSpacingAndSiblingHints() throws {
        let store = WorkspaceLayoutStore(defaults: defaults)
        XCTAssertTrue(store.layouts.isEmpty)
        let first = layout()
        let second = layout("Meeting")
        XCTAssertEqual(store.save(first), first)
        XCTAssertEqual(store.save(second), second)
        let next = WorkspaceLayoutStore(defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        XCTAssertEqual(next.layouts, [first, second])
        XCTAssertNil(defaults.data(forKey: "workspaceLayoutsBackup"))
    }

    func testEmptyDuplicateAndMultilineNamesBecomeDistinctWithoutOverwriting() {
        let store = WorkspaceLayoutStore(defaults: defaults)
        for name in [" \n\t", "", "Coding", "  CODING ", "coding", "\tDesign  \n review "] {
            store.save(layout(name))
        }
        let reloaded = WorkspaceLayoutStore(defaults: defaults)
        XCTAssertEqual(reloaded.layouts.map(\.name),
                       ["Untitled", "Untitled 2", "Coding", "CODING 2", "coding 3", "Design review"])
        XCTAssertEqual(Set(reloaded.layouts.map(\.id)).count, 6)
    }

    func testLongUnicodeNamesLeaveRoomForSuffixAndStayStableOnReload() throws {
        let store = WorkspaceLayoutStore(defaults: defaults)
        let text = String(repeating: "窗", count: 100)
        let a = try XCTUnwrap(store.save(layout(text)))
        let b = try XCTUnwrap(store.save(layout(text)))
        XCTAssertEqual(a.name.count, 48)
        XCTAssertEqual(b.name, String(text.prefix(46)) + " 2")
        XCTAssertEqual(WorkspaceLayoutStore(defaults: defaults).layouts, [a, b])
    }

    func testRenameIgnoresOwnNameButResolvesCollisionsByID() throws {
        let store = WorkspaceLayoutStore(defaults: defaults)
        let coding = try XCTUnwrap(store.save(layout()))
        let meeting = try XCTUnwrap(store.save(layout("Meeting")))
        XCTAssertEqual(store.rename(id: coding.id, to: " coding ")?.name, "coding")
        let renamed = try XCTUnwrap(store.rename(id: coding.id, to: "Meeting"))
        XCTAssertEqual(renamed.name, "Meeting 2")
        XCTAssertEqual(renamed.id, coding.id)
        XCTAssertEqual(renamed.slots, coding.slots)
        XCTAssertEqual(renamed.config, coding.config)
        XCTAssertEqual(WorkspaceLayoutStore(defaults: defaults).layouts, [renamed, meeting])
        XCTAssertEqual(store.rename(id: meeting.id, to: " ")?.name, "Untitled")
    }

    func testDeleteOnlySelectedLayoutAndIgnoreStaleActions() throws {
        let store = WorkspaceLayoutStore(defaults: defaults)
        let first = try XCTUnwrap(store.save(layout()))
        let second = try XCTUnwrap(store.save(layout()))
        XCTAssertTrue(store.delete(id: first.id))
        XCTAssertFalse(store.delete(id: first.id))
        XCTAssertNil(store.rename(id: first.id, to: second.name))
        XCTAssertEqual(WorkspaceLayoutStore(defaults: defaults).layouts, [second])
        XCTAssertTrue(store.delete(id: second.id))
        XCTAssertTrue(WorkspaceLayoutStore(defaults: defaults).layouts.isEmpty)
    }

    func testInvalidGridSpansBundleOrDuplicateIdentityCannotReplaceGoodData() throws {
        let store = WorkspaceLayoutStore(defaults: defaults)
        let good = try XCTUnwrap(store.save(layout()))
        let original = defaults.data(forKey: "workspaceLayouts")
        XCTAssertNil(store.save(good))
        XCTAssertNil(store.save(WorkspaceLayout(name: "Empty", config: grid, slots: [])))
        for bundle in ["", "  ", "com. example", "broken\nbundle"] {
            let slot = WorkspaceLayout.Slot(bundleID: bundle, span: span)
            XCTAssertNil(store.save(WorkspaceLayout(name: "Bad", config: grid, slots: [slot])))
        }
        var invalid = span
        invalid.rowEnd = Int.max
        let slot = WorkspaceLayout.Slot(bundleID: "app", span: invalid)
        XCTAssertNil(store.save(WorkspaceLayout(name: "Bad", config: grid, slots: [slot])))
        for invalidGrid in [GridConfig(columns: 25), GridConfig(rows: 1), GridConfig(margin: .infinity)] {
            XCTAssertNil(store.save(WorkspaceLayout(name: "Bad", config: invalidGrid, slots: good.slots)))
        }
        XCTAssertEqual(store.layouts, [good])
        XCTAssertEqual(defaults.data(forKey: "workspaceLayouts"), original)
    }

    func testCorruptJSONIsBackedUpOnceAndNextSaveRecovers() throws {
        let corrupt = Data([0xff, 0xfe, 0xfd])
        defaults.set(corrupt, forKey: "workspaceLayouts")
        XCTAssertTrue(WorkspaceLayoutStore(defaults: defaults).layouts.isEmpty)
        defaults.set(Data("{}".utf8), forKey: "workspaceLayouts")
        let store = WorkspaceLayoutStore(defaults: defaults)
        XCTAssertTrue(store.layouts.isEmpty)
        let saved = try XCTUnwrap(store.save(layout()))
        XCTAssertEqual(WorkspaceLayoutStore(defaults: defaults).layouts, [saved])
        XCTAssertEqual(defaults.data(forKey: "workspaceLayoutsBackup"), corrupt)
    }

    func testMixedJSONSkipsBrokenRecordsAndDuplicateIDsButKeepsValidNeighbors() throws {
        let first = layout()
        let last = layout(" coding ")
        let bytes = try JSONEncoder().encode([first, first, layout("Damaged"), last])
        var rows = try XCTUnwrap(JSONSerialization.jsonObject(with: bytes) as? [[String: Any]])
        rows[2]["slots"] = [["bundleID": "missing.span"]]
        rows.insert(["id": "garbage"], at: 1)
        let mixed = try JSONSerialization.data(withJSONObject: rows)
        defaults.set(mixed, forKey: "workspaceLayouts")
        let store = WorkspaceLayoutStore(defaults: defaults)
        XCTAssertEqual(store.layouts.map(\.id), [first.id, last.id])
        XCTAssertEqual(store.layouts.map(\.name), ["Coding", "coding 2"])
        XCTAssertEqual(defaults.data(forKey: "workspaceLayoutsBackup"), mixed)
        XCTAssertTrue(store.delete(id: first.id))
        XCTAssertEqual(WorkspaceLayoutStore(defaults: defaults).layouts.map(\.id), [last.id])
    }

    func testDecodedReversedSpansAndOutOfRangeSpacingAreRejected() throws {
        var reversed = span
        reversed.colStart = 4
        let invalidSlot = WorkspaceLayout.Slot(bundleID: "app", span: reversed)
        let invalidLayout = WorkspaceLayout(name: "Reversed", config: grid, slots: [invalidSlot])
        let tooWide = WorkspaceLayout(name: "Wide", config: GridConfig(gap: 25), slots: layout().slots)
        let good = layout()
        defaults.set(try JSONEncoder().encode([invalidLayout, good, tooWide]), forKey: "workspaceLayouts")
        XCTAssertEqual(WorkspaceLayoutStore(defaults: defaults).layouts, [good])
    }
}
