import Foundation

public enum GridLimits {
    public static let minimumColumns = 2
    public static let minimumRows = 2
    public static let maximumColumns = 24
    public static let maximumRows = 16
    public static let minimumCellSize = 80.0

    public static func maximumColumns(visibleWidth: Double, margin: Double, gap: Double) -> Int {
        cappedCount(usable: visibleWidth - margin * 2, gap: gap, hardCap: maximumColumns, minimum: minimumColumns)
    }

    public static func maximumRows(visibleHeight: Double, margin: Double, gap: Double) -> Int {
        cappedCount(usable: visibleHeight - margin * 2, gap: gap, hardCap: maximumRows, minimum: minimumRows)
    }

    public static func clamp(_ config: GridConfig, visibleFrame: ScreenRect) -> GridConfig {
        var next = config
        next.margin = min(Double(GridConfig.marginRange.upperBound), max(0, config.margin))
        next.gap = min(Double(GridConfig.gapRange.upperBound), max(0, config.gap))
        let maxColumns = maximumColumns(visibleWidth: visibleFrame.width, margin: next.margin, gap: next.gap)
        let maxRows = maximumRows(visibleHeight: visibleFrame.height, margin: next.margin, gap: next.gap)
        next.columns = min(max(config.columns, minimumColumns), maxColumns)
        next.rows = min(max(config.rows, minimumRows), maxRows)
        return next
    }

    private static func cappedCount(usable: Double, gap: Double, hardCap: Int, minimum: Int) -> Int {
        let safeUsable = max(1, usable)
        let safeGap = max(0, gap)
        let raw = floor((safeUsable + safeGap) / (minimumCellSize + safeGap))
        return Int(min(Double(hardCap), max(Double(minimum), raw)))
    }
}

public enum OverlayLayout {
    /// The overlay window sits exactly on the screen's visible frame, so the
    /// menu bar and Dock stay outside the grid with no second inset.
    public static func overlayFrame(visibleFrame: ScreenRect) -> ScreenRect {
        visibleFrame
    }

    public static func gridFrame(visibleFrame: ScreenRect, margin: Double) -> ScreenRect {
        let inset = max(0, min(margin, (min(visibleFrame.width, visibleFrame.height) - 1) / 2))
        return ScreenRect(
            x: visibleFrame.x + inset,
            y: visibleFrame.y + inset,
            width: max(1, visibleFrame.width - inset * 2),
            height: max(1, visibleFrame.height - inset * 2)
        )
    }

    /// Keep the controls near the top without covering the icon of a tiled
    /// window starting in the middle of the first row. Positions are local.
    public static func workspaceBarFrame(width: Double, height: Double, in canvas: ScreenRect,
                                         avoiding pills: [ScreenRect]) -> ScreenRect {
        var frame = ScreenRect(x: canvas.x + (canvas.width - width) / 2, y: canvas.maxY - height - 12,
                               width: width, height: height)
        for pill in pills.sorted(by: { $0.y > $1.y }) where frame.intersection(pill) != nil {
            let below = pill.y - height - 6
            guard below >= canvas.y + canvas.height / 2 else { break }
            frame.y = below
        }
        return frame
    }
}

public enum QuickLayout: String, CaseIterable, Sendable {
    case leftHalf
    case rightHalf
    case centerTwoThirds
    case fullGrid

    public func span(columns: Int, rows: Int) -> GridSpan {
        let cols = max(1, columns)
        let rowCount = max(1, rows)
        switch self {
        case .leftHalf:
            let end = max(0, (cols / 2) - 1)
            return GridSpan(colStart: 0, colEnd: end, rowStart: 0, rowEnd: rowCount - 1)
        case .rightHalf:
            let start = cols / 2
            return GridSpan(colStart: start, colEnd: cols - 1, rowStart: 0, rowEnd: rowCount - 1)
        case .centerTwoThirds:
            let width = max(1, Int((Double(cols) * 2.0 / 3.0).rounded()))
            let start = max(0, (cols - width) / 2)
            return GridSpan(colStart: start, colEnd: min(cols - 1, start + width - 1), rowStart: 0, rowEnd: rowCount - 1)
        case .fullGrid:
            return GridSpan(colStart: 0, colEnd: cols - 1, rowStart: 0, rowEnd: rowCount - 1)
        }
    }
}

public struct WindowSnapshot: Equatable, Sendable {
    public let pid: Int32
    public let windowNumber: UInt32?
    public let frame: ScreenRect
    public let display: DisplayArea?
    public let movedFrame: ScreenRect?
    public let movedDisplay: DisplayArea?
    public let title: String?
    /// Associates a retained AX reference with this snapshot outside the core.
    public let referenceID: UUID?

    public init(pid: Int32, windowNumber: UInt32? = nil, frame: ScreenRect,
                movedFrame: ScreenRect? = nil, title: String? = nil, referenceID: UUID? = nil,
                display: DisplayArea? = nil, movedDisplay: DisplayArea? = nil) {
        self.pid = pid
        self.windowNumber = windowNumber
        self.frame = frame
        self.display = display
        self.movedFrame = movedFrame
        self.movedDisplay = movedDisplay
        self.title = title
        self.referenceID = referenceID
    }

    /// Only called after confirming the retained AX object is still in the
    /// original process. Without a window ID also check the last known state.
    public func accepts(number: UInt32?, current: ScreenRect, currentTitle: String?,
                        destination: ScreenRect, retryFrame: ScreenRect?, displays: [DisplayArea]) -> Bool {
        if let windowNumber { return number == windowNumber }
        if current.matches(destination, tolerance: 0.5) { return true }
        if let title, currentTitle != title { return false }
        if let retryFrame { return current.matches(retryFrame) }
        guard let movedFrame else { return true }
        if current.matches(movedFrame) { return true }
        return movedDisplay?.restore(movedFrame, on: displays)?.matches(current) == true
    }
}

public struct SnapUndoRecord: Equatable, Sendable {
    public let windows: [WindowSnapshot]

    public init(windows: [WindowSnapshot]) {
        precondition(!windows.isEmpty)
        self.windows = windows
    }

    // Preserve the single-snap API.
    public init(pid: Int32, frame: ScreenRect) {
        self.init(windows: [WindowSnapshot(pid: pid, frame: frame)])
    }

    public var pid: Int32 { windows[0].pid }
    public var frame: ScreenRect { windows[0].frame }

    /// Only a confirmed closure can leave the batch. A missing display or
    /// failed liveness check aborts planning before any window is touched.
    public func restorationTargets(on displays: [DisplayArea], isClosed: (WindowSnapshot) throws -> Bool)
        throws -> [(window: WindowSnapshot, destination: ScreenRect)] {
        try windows.compactMap { window in
            if try isClosed(window) { return nil }
            guard let destination = window.display?.restore(window.frame, on: displays) else {
                throw WindowIssue.displayUnavailable
            }
            return (window, destination)
        }
    }
}

public final class SnapUndoStack {
    private var records: [SnapUndoRecord] = []
    private let capacity: Int

    public init(capacity: Int = 32) {
        self.capacity = max(1, capacity)
    }

    public var canUndo: Bool { !records.isEmpty }

    /// Return evicted snapshots so the app can release retained AX objects.
    @discardableResult
    public func push(_ record: SnapUndoRecord) -> SnapUndoRecord? {
        records.append(record)
        return records.count > capacity ? records.removeFirst() : nil
    }

    public func peek() -> SnapUndoRecord? { records.last }

    public func pop() -> SnapUndoRecord? {
        records.popLast()
    }

    @discardableResult
    public func restoreLast(using restore: (SnapUndoRecord) -> Bool) -> Bool {
        guard let record = peek(), restore(record) else { return false }
        _ = pop()
        return true
    }
}
