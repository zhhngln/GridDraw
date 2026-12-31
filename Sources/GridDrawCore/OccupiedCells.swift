/// One front-to-back snapshot. Keep raw CG bounds for AX matching, even when
/// only a small part of the window lies on the display being edited.
public struct OccupiedCells: Sendable {
    public struct Window: Equatable, Sendable {
        public let pid: Int32
        public let bounds: ScreenRect
        public let windowNumber: UInt32
        public let appName: String
        public let bundleID: String?
        public let zOrder: Int

        /// Global top-left coordinates, shared by Core Graphics and Accessibility.
        public init(pid: Int32, bounds: ScreenRect, windowNumber: UInt32 = 0,
                    appName: String = "", bundleID: String? = nil, zOrder: Int = 0) {
            self.pid = pid
            self.bounds = bounds
            self.windowNumber = windowNumber
            self.appName = appName
            self.bundleID = bundleID
            self.zOrder = zOrder
        }
    }

    private struct Entry: Sendable {
        let window: Window
        let ghost: GhostWindow?
        let cells: [GridCell]
    }

    private let entries: [Entry]

    /// The overlay frame is in AppKit screen coordinates. Its grid is local.
    public init(windows: [Window], primaryMaxY: Double, overlayFrame: ScreenRect, metrics: GridMetrics) {
        let display = ScreenCoordinates.appKitToAccessibility(overlayFrame, primaryMaxY: primaryMaxY)
        entries = windows.sorted { $0.zOrder < $1.zOrder }.map { window in
            guard let footprint = WindowFootprint(bounds: window.bounds, displayBounds: display) else {
                return Entry(window: window, ghost: nil, cells: [])
            }
            let frame = footprint.localFrame
            let ghost = GhostWindow(window: window, localFrame: frame, span: metrics.snappedSpan(for: frame),
                                    unclippedFrame: footprint.unclippedFrame)
            return Entry(window: window, ghost: ghost, cells: Self.coveredCells(in: frame, metrics: metrics))
        }
    }

    public func hasMultipleWindows(for pid: Int32) -> Bool {
        entries.lazy.filter { $0.window.pid == pid }.prefix(2).count == 2
    }

    /// Resolve identity before clipping to this display. A focused window on
    /// another display must not light up a local sibling.
    public func targetWindow(for target: OverlayTarget,
                             focusedWindow: () -> (number: UInt32?, bounds: ScreenRect?) = { (nil, nil) }) -> Window? {
        if let chosen = target.chosenWindow,
           let index = targetIndex(pid: target.pid, number: chosen.windowNumber, bounds: nil) {
            return entries[index].window
        }
        // Only ask for focus when siblings need disambiguating. This also
        // restores the app's normal behavior if the chosen window closed.
        let focus: (number: UInt32?, bounds: ScreenRect?) = hasMultipleWindows(for: target.pid)
            ? focusedWindow() : (nil, nil)
        return targetIndex(pid: target.pid, number: focus.number, bounds: focus.bounds).map { entries[$0].window }
    }

    public func ghosts(excludingPID pid: Int32? = nil, windowNumber: UInt32? = nil,
                       targetBounds: ScreenRect? = nil) -> [GhostWindow] {
        let target = targetIndex(pid: pid, number: windowNumber, bounds: targetBounds)
        return entries.indices.compactMap { $0 == target ? nil : entries[$0].ghost }
    }

    private func targetIndex(pid: Int32?, number: UInt32?, bounds: ScreenRect?) -> Int? {
        guard let pid else { return nil }
        if let number {
            return entries.firstIndex { $0.window.pid == pid && $0.window.windowNumber == number }
        }
        if let bounds, let match = entries.firstIndex(where: {
            $0.window.pid == pid && $0.window.bounds.matches(bounds)
        }) { return match }
        return entries.firstIndex { $0.window.pid == pid }
    }

    public func cells(excludingPID pid: Int32? = nil, targetBounds: ScreenRect? = nil) -> Set<GridCell> {
        let target = targetIndex(pid: pid, number: nil, bounds: targetBounds)
        var result = Set<GridCell>()
        for index in entries.indices where index != target {
            result.formUnion(entries[index].cells)
        }
        return result
    }

    private static func coveredCells(in rect: ScreenRect, metrics: GridMetrics) -> [GridCell] {
        guard rect.maxX > metrics.originX, rect.x < metrics.originX + metrics.usableWidth,
              rect.maxY > metrics.originY, rect.y < metrics.originY + metrics.usableHeight else { return [] }

        // Require one window to cover at least a quarter of the actual cell,
        // ignoring gaps, margins and slivers from adjacent windows.
        let minimumArea = metrics.cellWidth * metrics.cellHeight * 0.25
        var cells: [GridCell] = []
        for row in 0..<metrics.rows {
            for column in 0..<metrics.columns {
                let cell = metrics.cellRect(column: column, row: row)
                let width = min(rect.maxX, cell.maxX) - max(rect.x, cell.x)
                let height = min(rect.maxY, cell.maxY) - max(rect.y, cell.y)
                if width > 0, height > 0, width * height >= minimumArea {
                    cells.append(GridCell(column: column, row: row))
                }
            }
        }
        return cells
    }
}
