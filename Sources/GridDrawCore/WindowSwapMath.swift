public enum WindowSwapMath {
    /// GridSpan ends are inclusive. Keep the pair's outer edges fixed and
    /// shift each member by exactly the other member's cell count.
    public static func swap(_ a: GridSpan, _ b: GridSpan) -> (first: GridSpan, second: GridSpan) {
        // Both inclusive ends must have a representable successor.
        guard a.fits(columns: Int.max, rows: Int.max), b.fits(columns: Int.max, rows: Int.max) else {
            return (a, b)
        }
        var first = a
        var second = b
        if a.rowStart == b.rowStart, a.rowEnd == b.rowEnd,
           a.colEnd + 1 == b.colStart || b.colEnd + 1 == a.colStart {
            let sign = a.colStart < b.colStart ? 1 : -1
            first.colStart += sign * b.columnCount
            first.colEnd += sign * b.columnCount
            second.colStart -= sign * a.columnCount
            second.colEnd -= sign * a.columnCount
        } else if a.colStart == b.colStart, a.colEnd == b.colEnd,
                  a.rowEnd + 1 == b.rowStart || b.rowEnd + 1 == a.rowStart {
            let sign = a.rowStart < b.rowStart ? 1 : -1
            first.rowStart += sign * b.rowCount
            first.rowEnd += sign * b.rowCount
            second.rowStart -= sign * a.rowCount
            second.rowEnd -= sign * a.rowCount
        } else {
            return (b, a)
        }
        return (first, second)
    }

    public static func moves(_ a: GhostWindow, _ b: GhostWindow, metrics: GridMetrics) -> [GhostMove] {
        guard a.isInteractive, b.isInteractive, metrics.contains(a.span), metrics.contains(b.span),
              a.window != b.window else { return [] }
        let result = swap(a.span, b.span)
        if result.first == b.span && result.second == a.span {
            func exchange(_ source: GhostWindow, _ target: GhostWindow) -> GhostMove {
                let raw = target.unclippedFrame
                let bounds = metrics.visibleFrame
                // Keep exact exchanges across a shared edge unless the title
                // bar would be unreachable or the frame exceeds this display.
                if raw.maxY > bounds.maxY || raw.width > bounds.width || raw.height > bounds.height {
                    return GhostMove(ghost: source, frame: raw.fitted(in: bounds))
                }
                return GhostMove(ghost: source, frame: target.localFrame, exactScreenRect: target.screenRect)
            }
            return [exchange(a, b), exchange(b, a)]
        }
        return [GhostMove(ghost: a, frame: metrics.spanRect(result.first)),
                GhostMove(ghost: b, frame: metrics.spanRect(result.second))]
    }
}
