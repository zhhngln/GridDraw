public struct GhostWindow: Equatable, Sendable {
    public let window: OccupiedCells.Window
    public let localFrame: ScreenRect
    let unclippedFrame: ScreenRect
    public let span: GridSpan
    public var screenRect: ScreenRect { window.bounds }
    public var windowNumber: UInt32 { window.windowNumber }

    public init(window: OccupiedCells.Window, localFrame: ScreenRect, span: GridSpan,
                unclippedFrame: ScreenRect? = nil) {
        self.window = window
        self.localFrame = localFrame
        self.unclippedFrame = unclippedFrame ?? localFrame
        self.span = span
    }

    /// Very small fragments on another display are outlines only.
    var isInteractive: Bool {
        localFrame.isUsable && screenRect.isUsable && localFrame.width >= 42 && localFrame.height >= 40
            && localFrame.width * localFrame.height >= screenRect.width * screenRect.height * 0.25
    }

    public var pill: ScreenRect? {
        guard isInteractive else { return nil }
        return ScreenRect(x: localFrame.x.rounded() + 8, y: localFrame.maxY.rounded() - 32,
                          width: 24, height: 24)
    }
}

/// A proposed destination in bottom-left overlay coordinates. The same
/// positions drive the dashed preview and the AX commit.
public struct GhostMove: Equatable, Sendable {
    public let ghost: GhostWindow
    public let frame: ScreenRect
    /// A direct exchange can extend past the visible area. Only the preview
    /// is clipped, so an offscreen edge won't shrink the exchanged window.
    public let exactScreenRect: ScreenRect?

    public init(ghost: GhostWindow, frame: ScreenRect, exactScreenRect: ScreenRect? = nil) {
        self.ghost = ghost
        self.frame = frame
        self.exactScreenRect = exactScreenRect
    }

    public func destination(overlayFrame: ScreenRect, primaryMaxY: Double) -> ScreenRect {
        if let exactScreenRect { return exactScreenRect }
        var global = frame
        global.x += overlayFrame.x
        global.y += overlayFrame.y
        return ScreenCoordinates.appKitToAccessibility(global, primaryMaxY: primaryMaxY)
    }
}

public extension ScreenRect {
    func matches(_ other: ScreenRect, tolerance: Double = 2) -> Bool {
        abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance
            && abs(width - other.width) <= tolerance && abs(height - other.height) <= tolerance
    }
}

public extension GridMetrics {
    /// Round the two edges to grid lines, counting rows down from the top.
    /// A narrow window whose edges round to one line takes its center cell.
    func snappedSpan(for frame: ScreenRect) -> GridSpan {
        func indices(start: Double, end: Double, pitch: Double, count: Int) -> (Int, Int) {
            func bounded(_ value: Double) -> Int {
                guard !value.isNaN else { return 0 }
                return Int(min(Double(count - 1), max(0, value)))
            }
            let first = bounded(((start + gap / 2) / pitch).rounded())
            let last = bounded(((end + gap / 2) / pitch).rounded() - 1)
            if first <= last { return (first, last) }
            let index = bounded(((start + end + gap) / (2 * pitch)).rounded(.down))
            return (index, index)
        }
        let top = originY + usableHeight
        let cols = indices(start: frame.x - originX, end: frame.maxX - originX,
                           pitch: cellWidth + gap, count: columns)
        let lines = indices(start: top - frame.maxY, end: top - frame.y,
                            pitch: cellHeight + gap, count: rows)
        return GridSpan(colStart: cols.0, colEnd: cols.1, rowStart: lines.0, rowEnd: lines.1)
    }
}

/// Hit testing uses the same front-to-back order and bounds as rendering.
public struct GhostLayout: Sendable {
    public enum Handle: Equatable, Sendable {
        case pill(GhostWindow)
        case divider(LinkedDivider)
    }

    public let windows: [GhostWindow]
    public let pills: [GhostWindow]
    public let dividers: [LinkedDivider]
    public let activeTarget: GhostWindow?
    let metrics: GridMetrics

    public init(ghosts: [GhostWindow], metrics: GridMetrics, activeWindow: OccupiedCells.Window? = nil,
                hasIcon: (Int32) -> Bool = { _ in true }) {
        self.metrics = metrics
        windows = ghosts.filter { $0.isInteractive && metrics.contains($0.span) }
        dividers = LinkedDividerMath.dividers(in: windows, metrics: metrics).filter { $0.limits.count > 1 }
        let active = windows.first { $0.window == activeWindow }
        activeTarget = active
        // Reserve the active pill even if a sibling shares its top-left corner.
        // Preserve front-to-back order for all body hits and other pills.
        let reserved = active.flatMap { hasIcon($0.window.pid) ? $0.pill : nil }
        var handles: [GhostWindow] = []
        for ghost in windows {
            guard let rect = ghost.pill, hasIcon(ghost.window.pid),
                  ghost == active || reserved?.intersects(rect) != true,
                  !handles.contains(where: { $0.pill?.intersects(rect) == true }) else { continue }
            handles.append(ghost)
        }
        pills = handles
    }

    public func isTarget(_ ghost: GhostWindow) -> Bool { ghost == activeTarget }

    public func handle(x: Double, y: Double) -> Handle? {
        if let ghost = pill(x: x, y: y) { return .pill(ghost) }
        if let divider = dividers.first(where: { $0.hitStrip.contains(x: x, y: y) }) {
            return .divider(divider)
        }
        return nil
    }

    public func target(x: Double, y: Double, excluding source: GhostWindow) -> GhostWindow? {
        let hit = pill(x: x, y: y) ?? windows.first { $0.localFrame.contains(x: x, y: y) }
        return hit == source ? nil : hit
    }

    private func pill(x: Double, y: Double) -> GhostWindow? {
        pills.first { $0.pill?.contains(x: x, y: y) == true }
    }
}

private extension ScreenRect {
    func contains(x: Double, y: Double) -> Bool {
        x >= self.x && x < maxX && y >= self.y && y < maxY
    }

    func intersects(_ other: ScreenRect) -> Bool {
        x < other.maxX && maxX > other.x && y < other.maxY && maxY > other.y
    }
}
