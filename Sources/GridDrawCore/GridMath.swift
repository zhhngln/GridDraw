import Foundation

public enum GridMath {
    public static func metrics(config: GridConfig, visibleFrame: ScreenRect) -> GridMetrics {
        let columns = max(1, config.columns)
        let rows = max(1, config.rows)
        let grid = OverlayLayout.gridFrame(visibleFrame: visibleFrame, margin: config.margin)
        // Keep even a miniature preview inside its canvas.
        let gap = min(max(0, config.gap), grid.width / Double(columns), grid.height / Double(rows))
        return GridMetrics(
            visibleFrame: visibleFrame,
            originX: grid.x, originY: grid.y,
            usableWidth: grid.width, usableHeight: grid.height,
            cellWidth: (grid.width - gap * Double(columns - 1)) / Double(columns),
            cellHeight: (grid.height - gap * Double(rows - 1)) / Double(rows),
            columns: columns, rows: rows, gap: gap
        )
    }

    public static func cellRect(config: GridConfig, visibleFrame: ScreenRect, column: Int, row: Int) -> ScreenRect {
        metrics(config: config, visibleFrame: visibleFrame).cellRect(column: column, row: row)
    }

    public static func spanRect(config: GridConfig, visibleFrame: ScreenRect, span: GridSpan) -> ScreenRect {
        metrics(config: config, visibleFrame: visibleFrame).spanRect(span)
    }

    public static func span(fromColumn: Int, fromRow: Int, toColumn: Int, toRow: Int) -> GridSpan {
        GridSpan(colStart: fromColumn, colEnd: toColumn, rowStart: fromRow, rowEnd: toRow)
    }

    public static func cell(atX x: Double, y: Double, config: GridConfig, visibleFrame: ScreenRect) -> (column: Int, row: Int) {
        let cell = metrics(config: config, visibleFrame: visibleFrame).cell(atX: x, y: y)
        return (cell.column, cell.row)
    }
}

public extension GridMetrics {
    func cellRect(column: Int, row: Int) -> ScreenRect {
        let col = min(max(0, column), columns - 1)
        let rowIndex = min(max(0, row), rows - 1)
        let x = originX + Double(col) * (cellWidth + gap)
        let y = originY + usableHeight - Double(rowIndex) * (cellHeight + gap) - cellHeight
        return ScreenRect(x: x, y: y, width: cellWidth, height: cellHeight)
    }

    func spanRect(_ span: GridSpan) -> ScreenRect {
        let first = cellRect(column: span.colStart, row: span.rowStart)
        let last = cellRect(column: span.colEnd, row: span.rowEnd)
        let x = min(first.x, last.x)
        let y = min(first.y, last.y)
        return ScreenRect(x: x, y: y, width: max(first.maxX, last.maxX) - x, height: max(first.maxY, last.maxY) - y)
    }

    /// Rows start at the top. A gap belongs to the nearer cell, matching the hairline.
    func cell(atX x: Double, y: Double) -> GridCell {
        let col = floor((x - originX + gap / 2) / (cellWidth + gap))
        let row = floor((originY + usableHeight - y + gap / 2) / (cellHeight + gap))
        return GridCell(
            column: Int(min(max(0, col), Double(columns - 1))),
            row: Int(min(max(0, row), Double(rows - 1)))
        )
    }
}
