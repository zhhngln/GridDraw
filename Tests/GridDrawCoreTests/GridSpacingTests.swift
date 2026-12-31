import XCTest
import GridDrawCore

final class GridSpacingTests: XCTestCase {
    private let displays = [
        ScreenRect(x: 0, y: 76, width: 1512, height: 869),
        ScreenRect(x: -1920, y: -217, width: 1920, height: 1013),
        ScreenRect(x: 218, y: 982, width: 1031, height: 1877),
        ScreenRect(x: 1537.5, y: -975.5, width: 1727.5, height: 951.5)
    ]

    func testFullGridMatchesVisibleFrameAtZeroSpacing() {
        let config = GridConfig(columns: 7, rows: 5, margin: 0, gap: 0)
        for frame in displays {
            let full = QuickLayout.fullGrid.span(columns: config.columns, rows: config.rows)
            assertRect(GridMath.spanRect(config: config, visibleFrame: frame, span: full), equals: frame)
        }
    }

    func testOuterInsetIsAppliedOnceRegardlessOfGapOrDisplayOrigin() {
        for frame in displays {
            for margin in GridConfig.marginPresets + [48] {
                for gap in [0.0, 4, 24] {
                    let config = GridConfig(columns: 7, rows: 5, margin: Double(margin), gap: gap)
                    let full = QuickLayout.fullGrid.span(columns: 7, rows: 5)
                    let rect = GridMath.spanRect(config: config, visibleFrame: frame, span: full)
                    XCTAssertEqual(rect.x - frame.x, config.margin, accuracy: 0.0001)
                    XCTAssertEqual(rect.y - frame.y, config.margin, accuracy: 0.0001)
                    XCTAssertEqual(frame.maxX - rect.maxX, config.margin, accuracy: 0.0001)
                    XCTAssertEqual(frame.maxY - rect.maxY, config.margin, accuracy: 0.0001)
                }
            }
        }
    }

    func testInnerGapSeparatesAdjacentCellsAndIsIncludedInSpans() {
        let config = GridConfig(columns: 5, rows: 4, margin: 48, gap: 24)
        for frame in displays {
            let metrics = GridMath.metrics(config: config, visibleFrame: frame)
            let a = metrics.cellRect(column: 1, row: 1)
            let b = metrics.cellRect(column: 2, row: 2)
            XCTAssertEqual(b.x - a.maxX, 24, accuracy: 0.001)
            XCTAssertEqual(a.y - b.maxY, 24, accuracy: 0.001)
            let region = metrics.spanRect(GridSpan(colStart: 2, colEnd: 1, rowStart: 2, rowEnd: 1))
            XCTAssertEqual(region.width, a.width * 2 + 24, accuracy: 0.001)
            XCTAssertEqual(region.height, a.height * 2 + 24, accuracy: 0.001)
        }
    }

    func testLocalOverlayMatchesGlobalSnapOnEveryDisplay() {
        let config = GridConfig(columns: 9, rows: 6, margin: 16, gap: 7)
        for frame in displays {
            let local = ScreenRect(x: 0, y: 0, width: frame.width, height: frame.height)
            let metrics = GridMath.metrics(config: config, visibleFrame: local)
            for row in 0..<config.rows {
                for col in 0..<config.columns {
                    var rect = metrics.cellRect(column: col, row: row)
                    rect.x += frame.x
                    rect.y += frame.y
                    assertRect(rect, equals: GridMath.cellRect(config: config, visibleFrame: frame, column: col, row: row))
                    let hit = GridMath.cell(atX: rect.x + rect.width / 2, y: rect.y + rect.height / 2,
                                            config: config, visibleFrame: frame)
                    XCTAssertEqual(hit.column, col)
                    XCTAssertEqual(hit.row, row)
                }
            }
        }
    }

    func testDifferentDisplayLimitsKeepIndependentSpacing() {
        let requested = GridConfig(columns: 24, rows: 16, margin: 48, gap: 24)
        let wide = GridLimits.clamp(requested, visibleFrame: displays[1])
        let tall = GridLimits.clamp(requested, visibleFrame: displays[2])
        XCTAssertEqual(wide, GridConfig(columns: 17, rows: 9, margin: 48, gap: 24))
        XCTAssertEqual(tall, GridConfig(columns: 9, rows: 16, margin: 48, gap: 24))
    }

    func testSpacingIsClampedBeforeDimensionLimits() {
        var request = GridConfig(columns: 24, rows: 16, margin: 1000, gap: 800)
        let saturated = GridLimits.clamp(request, visibleFrame: displays[1])
        XCTAssertEqual(saturated, GridConfig(columns: 17, rows: 9, margin: 48, gap: 24))
        request.margin = -6
        request.gap = -2
        let flush = GridLimits.clamp(request, visibleFrame: displays[1])
        XCTAssertEqual(flush, GridConfig(columns: 24, rows: 12, margin: 0, gap: 0))
    }

    func testTinyCanvasDoesNotOverflowWithLargeSpacing() {
        let frame = ScreenRect(x: -40, y: 100, width: 40, height: 23)
        let metrics = GridMath.metrics(config: GridConfig(columns: 6, rows: 4, margin: 48, gap: 24), visibleFrame: frame)
        let rect = metrics.spanRect(QuickLayout.fullGrid.span(columns: 6, rows: 4))
        XCTAssertGreaterThan(metrics.cellHeight, 0)
        XCTAssertGreaterThan(metrics.cellWidth, 0)
        assertRect(rect, equals: ScreenRect(x: -29, y: 111, width: 18, height: 1))
    }

    private func assertRect(_ rect: ScreenRect, equals expected: ScreenRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(rect.x, expected.x, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(rect.y, expected.y, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(rect.width, expected.width, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(rect.height, expected.height, accuracy: 0.001, file: file, line: line)
    }
}
