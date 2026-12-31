import XCTest
import GridDrawCore

final class WorkspaceThumbnailTests: XCTestCase {
    private let bounds = ScreenRect(x: 3, y: 5, width: 80, height: 36)
    private let grid = GridConfig(columns: 4, rows: 3, margin: 48, gap: 24)
    private let first = GridSpan(colStart: 0, colEnd: 0, rowStart: 0, rowEnd: 0)
    private let last = GridSpan(colStart: 3, colEnd: 3, rowStart: 2, rowEnd: 2)

    private func layout(_ spans: [GridSpan], config: GridConfig? = nil) -> WorkspaceLayout {
        WorkspaceLayout(name: "Preview", config: config ?? grid,
                        slots: spans.map { .init(bundleID: "app", span: $0) })
    }

    func testProjectsFromTopLeftWithSavedGridAndOffset() {
        let card = WorkspaceThumbnail(layout: layout([first, last]), in: bounds)
        XCTAssertEqual(card.columnLines, [23, 43, 63])
        XCTAssertEqual(card.rowLines, [17, 29])
        XCTAssertEqual(card.regions, [
            ScreenRect(x: 3, y: 5, width: 20, height: 12),
            ScreenRect(x: 63, y: 29, width: 20, height: 12)
        ])
    }

    func testInclusiveSpansAndOverlappingWindowsKeepFrontToBackOrder() {
        let middle = GridSpan(colStart: 2, colEnd: 1, rowStart: 2, rowEnd: 1)
        let full = QuickLayout.fullGrid.span(columns: 4, rows: 3)
        let card = WorkspaceThumbnail(layout: layout([middle, full, middle]), in: bounds)
        let expected = ScreenRect(x: 23, y: 17, width: 40, height: 24)
        XCTAssertEqual(card.regions, [expected, bounds, expected])
    }

    func testProjectionsUseDensityWithoutApplyingDesktopSpacingToTinyCards() {
        let flush = GridConfig(columns: 4, rows: 3, margin: 0, gap: 0)
        let dense = GridConfig(columns: 8, rows: 6)
        let spaced = WorkspaceThumbnail(layout: layout([first]), in: bounds)
        XCTAssertEqual(spaced, WorkspaceThumbnail(layout: layout([first], config: flush), in: bounds))
        let smaller = WorkspaceThumbnail(layout: layout([first], config: dense), in: bounds)
        XCTAssertEqual(smaller.regions, [ScreenRect(x: 3, y: 5, width: 10, height: 6)])
    }

    func testFractionalSharedEdgesMeetAndFillTheCanvas() throws {
        let config = GridConfig(columns: 7, rows: 5)
        let left = GridSpan(colStart: 0, colEnd: 1, rowStart: 0, rowEnd: 4)
        let right = GridSpan(colStart: 2, colEnd: 6, rowStart: 0, rowEnd: 4)
        let card = WorkspaceThumbnail(layout: layout([left, right], config: config), in: bounds)
        let a = try XCTUnwrap(card.regions.first)
        let b = try XCTUnwrap(card.regions.last)
        XCTAssertEqual(a.width, 160.0 / 7, accuracy: 0.0001)
        XCTAssertEqual(a.maxX, b.x, accuracy: 0.0001)
        XCTAssertEqual(b.maxX, bounds.maxX, accuracy: 0.0001)
        XCTAssertEqual(b.height, bounds.height)
    }

    func testPixelSnappingAlignsGridAndRegionEdgesAtBothScales() throws {
        let canvas = ScreenRect(x: 0, y: 0, width: 51, height: 31)
        let config = GridConfig(columns: 24, rows: 16)
        let slots = (0..<16).flatMap { row in
            (0..<24).map { GridSpan(colStart: $0, colEnd: $0, rowStart: row, rowEnd: row) }
        }
        let saved = layout(slots, config: config)
        for scale in [1.0, 2.0] {
            let card = WorkspaceThumbnail(layout: saved, in: canvas, pixelScale: scale)
            XCTAssertEqual(card.regions.count, 384)
            for edge in card.columnLines + card.rowLines {
                XCTAssertEqual(edge * scale, (edge * scale).rounded())
            }
            let columns = [0.0] + card.columnLines
            let rows = [0.0] + card.rowLines
            for (slot, rect) in zip(slots, card.regions) {
                XCTAssertTrue(rect.isUsable)
                XCTAssertEqual(rect.x, columns[slot.colStart])
                XCTAssertEqual(rect.y, rows[slot.rowStart])
            }
            let finalCell = try XCTUnwrap(card.regions.last)
            XCTAssertEqual(finalCell.maxX, canvas.maxX)
            XCTAssertEqual(finalCell.maxY, canvas.maxY)
        }
    }

    func testSubpixelCellsAndInvalidScalesStayProportional() {
        let small = ScreenRect(x: 0, y: 0, width: 1, height: 1)
        let saved = layout([first, last])
        let exact = WorkspaceThumbnail(layout: saved, in: small)
        XCTAssertTrue(exact.regions.allSatisfy(\.isUsable))
        for scale: Double in [1, 0, -1, .nan, .infinity] {
            XCTAssertEqual(WorkspaceThumbnail(layout: saved, in: small, pixelScale: scale), exact)
        }
    }

    func testSkipsBadSpansBeforeIndexingOrAddingToInclusiveEnds() {
        var reversed = first
        reversed.colStart = 2
        let huge = GridSpan(colStart: 1, colEnd: Int.max, rowStart: 0, rowEnd: 1)
        let negative = GridSpan(colStart: 1, colEnd: 2, rowStart: Int.min, rowEnd: 1)
        let mixed = layout([reversed, last, huge, negative])
        XCTAssertEqual(WorkspaceThumbnail(layout: mixed, in: bounds),
                       WorkspaceThumbnail(layout: layout([last]), in: bounds))
        XCTAssertTrue(WorkspaceThumbnail(layout: layout([]), in: bounds).regions.isEmpty)
    }

    func testRejectsInvalidCanvasAndGridBeforeGeneratingLines() {
        for canvas in [ScreenRect(x: .nan, y: 0, width: 20, height: 10),
                       ScreenRect(x: 0, y: 0, width: .infinity, height: 10),
                       ScreenRect(x: 0, y: 0, width: 20, height: 0),
                       ScreenRect(x: 0, y: 0, width: -20, height: 10)] {
            XCTAssertTrue(WorkspaceThumbnail(layout: layout([first]), in: canvas).regions.isEmpty)
        }
        let saved = layout([first], config: GridConfig(columns: Int.max))
        let card = WorkspaceThumbnail(layout: saved, in: bounds)
        XCTAssertTrue(card.columnLines.isEmpty)
        XCTAssertTrue(card.rowLines.isEmpty)
        XCTAssertTrue(card.regions.isEmpty)
    }
}
