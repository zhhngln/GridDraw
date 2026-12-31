public struct GridCell: Hashable, Sendable {
    public let column: Int
    public let row: Int

    public init(column: Int, row: Int) {
        self.column = column
        self.row = row
    }

    fileprivate func span(to other: GridCell) -> GridSpan {
        GridSpan(colStart: column, colEnd: other.column, rowStart: row, rowEnd: other.row)
    }
}

/// Boolean transitions return true only when the visible preview needs updating.
/// Finishing a gesture still commits its selection even when the last cell is unchanged.
public struct GridInteraction: Sendable {
    public enum Direction: Equatable, Sendable { case left, right, up, down }

    public enum Key: Equatable, Sendable {
        case arrow(Direction, extending: Bool)
        case density(Int)
        case apply
        case escape
    }

    public enum KeyAction: Equatable, Sendable {
        case none
        case preview
        case apply(GridSpan)
        case changeDensity(GridConfig)
        case densityUnavailable
        case cancelDrag
        case dismiss
    }

    public private(set) var hover: GridCell?
    public private(set) var selection: GridSpan?
    private var anchor: GridCell?
    private var keyboardAnchor: GridCell?
    public var isDragging: Bool { anchor != nil }

    public init() {}

    public mutating func move(to cell: GridCell?) -> Bool {
        guard !isDragging, cell != hover else { return false }
        hover = cell
        return true
    }

    public mutating func begin(at cell: GridCell) -> Bool {
        keyboardAnchor = nil
        anchor = cell
        return update(cell.span(to: cell))
    }

    public mutating func drag(to cell: GridCell) -> Bool {
        guard let anchor else { return false }
        return update(anchor.span(to: cell))
    }

    public mutating func end(at cell: GridCell) -> Bool {
        defer { anchor = nil }
        return drag(to: cell)
    }

    public mutating func select(_ span: GridSpan) -> Bool {
        anchor = nil
        keyboardAnchor = nil
        return update(span)
    }

    /// A swap or linked resize owns the pointer just like a grid drag.
    /// Only arrows repeat, so holding Escape cannot also dismiss the grid.
    public mutating func handle(_ key: Key, config: GridConfig, visibleFrame: ScreenRect,
                                windowDrag: Bool = false, isRepeat: Bool = false) -> KeyAction {
        if isDragging || windowDrag {
            guard key == .escape, !isRepeat else { return .none }
            self = GridInteraction()
            return .cancelDrag
        }
        switch key {
        case let .arrow(direction, extending):
            return step(direction, extending: extending, columns: config.columns, rows: config.rows)
                ? .preview : .none
        case _ where isRepeat:
            return .none
        case .escape:
            return .dismiss
        case .apply:
            let active = selection ?? hover.map { $0.span(to: $0) }
            guard let active, active.fits(config) else { return .none }
            return .apply(active)
        case .density(let number):
            guard number > 0, number <= GridConfig.presets.count else { return .none }
            let preset = GridConfig.presets[number - 1]
            guard let next = config.withDensity(columns: preset.columns, rows: preset.rows, in: visibleFrame)
            else { return .densityUnavailable }
            guard next != config else { return .none }
            fit(to: next)
            return .changeDensity(next)
        }
    }

    /// Clamp both inclusive ends and the fixed corner together. This keeps a
    /// reversed Shift selection reversible after switching to a smaller grid.
    public mutating func fit(to config: GridConfig) {
        guard !isDragging, config.isValid else { return }
        func clamp(_ cell: GridCell) -> GridCell {
            GridCell(column: min(config.columns - 1, max(0, cell.column)),
                     row: min(config.rows - 1, max(0, cell.row)))
        }
        if let span = selection {
            let first = clamp(GridCell(column: span.colStart, row: span.rowStart))
            let last = clamp(GridCell(column: span.colEnd, row: span.rowEnd))
            selection = first.span(to: last)
            keyboardAnchor = keyboardAnchor.map(clamp)
            hover = nil
        } else {
            hover = hover.map(clamp)
        }
    }

    /// Plain arrows translate the entire selection. Shift keeps the opposite
    /// corner fixed so reversing direction contracts before expanding again.
    public mutating func step(_ direction: Direction, extending: Bool, metrics: GridMetrics) -> Bool {
        step(direction, extending: extending, columns: metrics.columns, rows: metrics.rows)
    }

    private mutating func step(_ direction: Direction, extending: Bool, columns: Int, rows: Int) -> Bool {
        guard !isDragging else { return false }
        let origin = hover ?? GridCell(column: 0, row: 0)
        let span = selection ?? origin.span(to: origin)
        guard span.fits(columns: columns, rows: rows) else { return false }
        let dx = direction == .left ? -1 : direction == .right ? 1 : 0
        let dy = direction == .up ? -1 : direction == .down ? 1 : 0
        if extending {
            let fixed = keyboardAnchor ?? GridCell(column: dx < 0 ? span.colEnd : span.colStart,
                                                   row: dy < 0 ? span.rowEnd : span.rowStart)
            keyboardAnchor = fixed
            let column = fixed.column == span.colStart ? span.colEnd : span.colStart
            let row = fixed.row == span.rowStart ? span.rowEnd : span.rowStart
            let cursor = GridCell(column: min(columns - 1, max(0, column + dx)),
                                  row: min(rows - 1, max(0, row + dy)))
            return update(fixed.span(to: cursor))
        }
        let x = min(columns - span.columnCount, max(0, span.colStart + dx))
        let y = min(rows - span.rowCount, max(0, span.rowStart + dy))
        return select(GridSpan(colStart: x, colEnd: x + span.columnCount - 1,
                               rowStart: y, rowEnd: y + span.rowCount - 1))
    }

    private mutating func update(_ span: GridSpan) -> Bool {
        guard selection != span || hover != nil else { return false }
        hover = nil
        selection = span
        return true
    }
}

/// Position-independent so moving an equally sized preview can reuse its text.
public struct SelectionReadout: Equatable, Sendable {
    public let columns: Int
    public let rows: Int
    public let width: Int
    public let height: Int

    public init(span: GridSpan, rect: ScreenRect) {
        columns = span.columnCount
        rows = span.rowCount
        width = Int(rect.width.rounded())
        height = Int(rect.height.rounded())
    }
}
