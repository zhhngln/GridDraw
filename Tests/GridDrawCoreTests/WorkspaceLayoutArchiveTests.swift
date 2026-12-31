import Foundation
import XCTest
import GridDrawCore

final class WorkspaceLayoutArchiveTests: XCTestCase {
    private typealias Archive = WorkspaceLayoutArchive
    private let grid = GridConfig(columns: 7, rows: 5, margin: 14, gap: 3)
    private let left = GridSpan(colStart: 0, colEnd: 2, rowStart: 0, rowEnd: 4)
    private let right = GridSpan(colStart: 3, colEnd: 6, rowStart: 0, rowEnd: 4)

    private func layout(_ name: String = "Writing", id: UUID = UUID(),
                        app: String = "example.Editor", hint: UInt32? = 17) -> WorkspaceLayout {
        WorkspaceLayout(id: id, name: name, config: grid, slots: [
            .init(bundleID: app, span: left, windowNumber: hint),
            .init(bundleID: app, span: right)
        ])
    }

    private func archive(_ layouts: [WorkspaceLayout]) throws -> Archive {
        try Archive(data: Archive.encode(layouts))
    }

    private func record(_ layout: WorkspaceLayout) throws -> [String: Any] {
        let data = try JSONEncoder().encode(layout)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func data(_ records: [Any]) throws -> Data {
        let file: [String: Any] = ["version": 1, "layouts": records]
        return try JSONSerialization.data(withJSONObject: file)
    }

    private func assertFailure(_ data: Data, _ expected: Archive.Failure,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try Archive(data: data), file: file, line: line) { error in
            XCTAssertEqual(error as? Archive.Failure, expected, file: file, line: line)
        }
    }

    func testVersionOneRoundTripKeepsUnicodeIdentityOrderSpacingAndHints() throws {
        let layouts = [layout("編輯 📝", hint: UInt32.max), layout("Review", hint: nil)]
        let encoded = try Archive.encode(layouts)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["version", "layouts"])
        XCTAssertEqual(json["version"] as? Int, 1)
        let decoded = try Archive(data: encoded)
        XCTAssertEqual(decoded.layouts, layouts)
        XCTAssertEqual(decoded.invalidCount, 0)
        XCTAssertEqual(try Archive.encode(decoded.layouts), encoded)
    }

    func testExportContainsOnlyLayoutFieldsAndOmitsAbsentHints() throws {
        let saved = try Archive.encode([layout()])
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: saved) as? [String: Any])
        let rows = try XCTUnwrap(json["layouts"] as? [[String: Any]])
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(Set(row.keys), ["id", "name", "config", "slots"])
        let slots = try XCTUnwrap(row["slots"] as? [[String: Any]])
        let first = try XCTUnwrap(slots.first)
        let last = try XCTUnwrap(slots.last)
        XCTAssertEqual(Set(first.keys), ["bundleID", "span", "windowNumber"])
        XCTAssertEqual(Set(last.keys), ["bundleID", "span"])
    }

    func testRejectsCorruptJSONAndMalformedEnvelopes() {
        assertFailure(Data([0xff, 0xfe, 0xfd]), .invalidFile)
        for json in ["", "{", "null", "[]", "{}", #"{"layouts":[]}"#, #"{"version":1}"#,
                     #"{"version":true,"layouts":[]}"#, #"{"version":"1","layouts":[]}"#,
                     #"{"version":1,"layouts":null}"#, #"{"version":1,"layouts":{}}"#] {
            assertFailure(Data(json.utf8), .invalidFile)
        }
    }

    func testChecksSchemaVersionBeforeAttemptingToReadTheLayouts() {
        for number in [-1, 0, 2, 100] {
            let json = #"{"version":\#(number),"layouts":"other format"}"#
            assertFailure(Data(json.utf8), .unsupportedVersion(number))
        }
    }

    func testRejectsOversizeDataBeforeParsing() {
        let bytes = Data(repeating: 0x20, count: Archive.maximumBytes + 1)
        assertFailure(bytes, .tooLarge)
    }

    func testEmptyOrEntirelyUnusableBackupIsAnError() throws {
        assertFailure(try data([]), .noValidLayouts)
        assertFailure(try data([NSNull(), "damaged", 1, ["id": "bad"]]), .noValidLayouts)
        XCTAssertThrowsError(try Archive.encode([])) { error in
            XCTAssertEqual(error as? Archive.Failure, .noValidLayouts)
        }
    }

    func testExportFailsAsAUnitWhenAnyLayoutIsInvalid() {
        let good = layout()
        let empty = WorkspaceLayout(name: "Empty", config: grid, slots: [])
        let infinite = WorkspaceLayout(name: "Infinite", config: GridConfig(gap: .infinity), slots: good.slots)
        for bad in [empty, infinite, layout(app: "bad bundle")] {
            XCTAssertThrowsError(try Archive.encode([good, bad])) { error in
                XCTAssertEqual(error as? Archive.Failure, .invalidFile)
            }
        }
    }

    func testSkipsMalformedRecordsWithoutLosingValidNeighbors() throws {
        let a = layout()
        let b = layout("Meeting")
        var invalidID = try record(a)
        invalidID["id"] = "wrong"
        var missingName = try record(b)
        missingName.removeValue(forKey: "name")
        let mixed: [Any] = [NSNull(), try record(a), invalidID, missingName, true, "oops", try record(b)]
        let decoded = try Archive(data: data(mixed))
        XCTAssertEqual(decoded.layouts, [a, b])
        XCTAssertEqual(decoded.invalidCount, 5)
        let result = decoded.merging(into: [b])
        XCTAssertEqual(result.layouts, [b, a])
        XCTAssertEqual(result.addedCount, 1)
        XCTAssertEqual(result.duplicateCount, 1)
        XCTAssertEqual(result.invalidCount, 5)
    }

    func testSingleBrokenSlotRejectsItsWholeLayoutBeforeDeduplication() throws {
        let good = layout()
        var bad = try record(good)
        var slots = try XCTUnwrap(bad["slots"] as? [[String: Any]])
        slots[1].removeValue(forKey: "span")
        bad["slots"] = slots
        let decoded = try Archive(data: data([bad, try record(good)]))
        XCTAssertEqual(decoded.layouts, [good])
        XCTAssertEqual(decoded.invalidCount, 1)
        XCTAssertEqual(decoded.merging(into: []).duplicateCount, 0)
    }

    func testRejectsBadGridDimensionsSpacingAndEmptySlotLists() throws {
        let good = layout()
        var empty = try record(good)
        empty["slots"] = []
        var bad: [[String: Any]] = [empty]
        for (key, value) in [("columns", 1), ("columns", 25), ("rows", 17), ("rows", -1),
                             ("margin", -1), ("margin", 49), ("gap", -1), ("gap", 25)] {
            var row = try record(good)
            var config = try XCTUnwrap(row["config"] as? [String: Any])
            config[key] = value
            row["config"] = config
            bad.append(row)
        }
        assertFailure(try data(bad), .noValidLayouts)
    }

    func testRejectsInvalidBundlesAndMissingReversedOrOutOfBoundsEdges() throws {
        var bad: [[String: Any]] = []
        for bundle in ["", "bad id", "a\nb", "a\u{0000}b"] {
            bad.append(try record(layout(app: bundle)))
        }
        let invalidEdges: [(String, Int?)] = [
            ("colStart", 3), ("colEnd", 7), ("rowStart", -1), ("rowEnd", Int.max), ("rowEnd", nil)
        ]
        for (key, value) in invalidEdges {
            var row = try record(layout())
            var slots = try XCTUnwrap(row["slots"] as? [[String: Any]])
            var span = try XCTUnwrap(slots[0]["span"] as? [String: Any])
            if let value {
                span[key] = value
            } else {
                span.removeValue(forKey: key)
            }
            slots[0]["span"] = span
            row["slots"] = slots
            bad.append(row)
        }
        assertFailure(try data(bad), .noValidLayouts)
    }

    func testRejectsNegativeOverflowingOrMistypedWindowNumbers() throws {
        let hints: [Any] = [-1, Int64(UInt32.max) + 1, "17"]
        for hint in hints {
            var row = try record(layout())
            var slots = try XCTUnwrap(row["slots"] as? [[String: Any]])
            slots[0]["windowNumber"] = hint
            row["slots"] = slots
            assertFailure(try data([row]), .noValidLayouts)
        }
    }

    func testLocalIDsWinAndFirstValidIncomingIDWinsWithinAFile() throws {
        let local = layout("Local")
        let conflict = layout("Changed", id: local.id, app: "other.App")
        let first = layout("First")
        let second = layout("Second", id: first.id)
        let result = try archive([conflict, first, second, first]).merging(into: [local])
        XCTAssertEqual(result.layouts, [local, first])
        XCTAssertEqual(result.duplicateCount, 3)
        XCTAssertEqual(result.addedCount, 1)
    }

    func testEquivalentCapturesIgnoreBundleCaseAndMachineSpecificHints() throws {
        let local = layout()
        let remote = layout("  WRITING\n", app: "EXAMPLE.editor", hint: 99)
        let incoming = layout("Design", hint: nil)
        let duplicate = layout("design", hint: 77)
        let result = try archive([remote, incoming, duplicate]).merging(into: [local])
        XCTAssertEqual(result.layouts, [local, incoming])
        XCTAssertEqual(result.duplicateCount, 2)
    }

    func testNameCollisionsKeepDistinctSpacingOrderAndApplications() throws {
        let local = layout()
        var config = grid
        config.gap += 1
        let spaced = WorkspaceLayout(name: "writing", config: config, slots: local.slots)
        let reversed = WorkspaceLayout(name: "WRITING", config: grid, slots: Array(local.slots.reversed()))
        let different = layout("Writing", app: "example.Other")
        let result = try archive([spaced, reversed, different]).merging(into: [local])
        XCTAssertEqual(result.layouts.map(\.name), ["Writing", "writing 2", "WRITING 3", "Writing 4"])
        XCTAssertEqual(result.layouts.map(\.id), [local.id, spaced.id, reversed.id, different.id])
        XCTAssertEqual(result.duplicateCount, 0)
    }

    func testNamesAreCleanedAndNumberedWithinTheUnicodeLengthLimit() throws {
        let long = String(repeating: "寫", count: 60)
        let incoming = [layout(" \n"), layout("  Live\t \n review "), layout(long), layout(long, app: "other")]
        let result = try archive(incoming).merging(into: [])
        XCTAssertEqual(result.layouts.map(\.name),
                       ["Untitled", "Live review", String(long.prefix(48)), String(long.prefix(46)) + " 2"])
    }

    func testImportAppendsToLatestStoreAndRepeatDoesNotRewriteDefaults() throws {
        let suite = "GridDrawTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = WorkspaceLayoutStore(defaults: defaults)
        let remote = layout("Planning")
        let decoded = try archive([remote])
        let local = try XCTUnwrap(store.save(layout()))
        let merged = try store.importLayouts(decoded)
        XCTAssertEqual(merged.layouts, [local, remote])
        XCTAssertEqual(WorkspaceLayoutStore(defaults: defaults).layouts, [local, remote])
        let saved = try XCTUnwrap(defaults.data(forKey: "workspaceLayouts"))
        let again = try store.importLayouts(decoded)
        XCTAssertEqual(again.addedCount, 0)
        XCTAssertEqual(again.duplicateCount, 1)
        XCTAssertEqual(defaults.data(forKey: "workspaceLayouts"), saved)
        XCTAssertNil(defaults.data(forKey: "workspaceLayoutsBackup"))
    }

    func testInvalidFileCannotMutateLocalLayoutsOrReplaceRecoveryData() throws {
        let suite = "GridDrawTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let recovery = Data([0xff])
        defaults.set(recovery, forKey: "workspaceLayouts")
        let store = WorkspaceLayoutStore(defaults: defaults)
        let local = try XCTUnwrap(store.save(layout()))
        let original = defaults.data(forKey: "workspaceLayouts")
        XCTAssertThrowsError(try store.importLayouts(Archive(data: Data("{}".utf8))))
        XCTAssertEqual(store.layouts, [local])
        XCTAssertEqual(defaults.data(forKey: "workspaceLayouts"), original)
        XCTAssertEqual(defaults.data(forKey: "workspaceLayoutsBackup"), recovery)
    }
}
