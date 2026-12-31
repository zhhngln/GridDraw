public struct LinkedDivider: Equatable, Sendable {
    public enum Axis: Equatable, Sendable { case vertical, horizontal }

    public let axis: Axis
    /// Number of columns to the left or rows above the seam.
    public let line: Int
    public let before: [GhostWindow]
    public let after: [GhostWindow]
    public let hitStrip: ScreenRect

    public var limits: ClosedRange<Int> {
        let lower = before.map { axis == .vertical ? $0.span.colStart : $0.span.rowStart }.max() ?? 0
        let upper = after.map { axis == .vertical ? $0.span.colEnd : $0.span.rowEnd }.min() ?? line
        return (lower + 1)...upper
    }

    public func snappedLine(x: Double, y: Double, metrics: GridMetrics) -> Int {
        let distance = axis == .vertical ? x - metrics.originX : metrics.originY + metrics.usableHeight - y
        let pitch = (axis == .vertical ? metrics.cellWidth : metrics.cellHeight) + metrics.gap
        let nearest = ((distance + metrics.gap / 2) / pitch).rounded()
        guard !nearest.isNaN else { return line }
        let range = limits
        return Int(min(Double(range.upperBound), max(Double(range.lowerBound), nearest)))
    }

    public func moves(to proposedLine: Int, metrics: GridMetrics) -> [GhostMove] {
        let next = min(limits.upperBound, max(limits.lowerBound, proposedLine))
        guard next != line else { return [] }
        func resize(_ ghost: GhostWindow, leading: Bool) -> GhostMove {
            var span = ghost.span
            switch axis {
            case .vertical:
                if leading { span.colEnd = next - 1 } else { span.colStart = next }
            case .horizontal:
                if leading { span.rowEnd = next - 1 } else { span.rowStart = next }
            }
            return GhostMove(ghost: ghost, frame: metrics.spanRect(span))
        }
        return before.map { resize($0, leading: true) } + after.map { resize($0, leading: false) }
    }
}

public enum LinkedDividerMath {
    private struct Contact {
        let line: Int
        let position: Double
        let start: Double
        let end: Double
        let before: GhostWindow
        let after: GhostWindow
    }

    public static func dividers(in windows: [GhostWindow], metrics: GridMetrics) -> [LinkedDivider] {
        let valid = windows.filter { $0.isInteractive && metrics.contains($0.span) }
        return seams(.vertical, valid, metrics) + seams(.horizontal, valid, metrics)
    }

    private static func seams(_ axis: LinkedDivider.Axis, _ windows: [GhostWindow],
                              _ metrics: GridMetrics) -> [LinkedDivider] {
        let gap = metrics.gap
        let vertical = axis == .vertical
        var contacts: [Contact] = []
        for a in windows {
            let line = (vertical ? a.span.colEnd : a.span.rowEnd) + 1
            let first = a.localFrame
            for b in windows where (vertical ? b.span.colStart : b.span.rowStart) == line {
                let second = b.localFrame
                let distance = vertical ? second.x - first.maxX : first.y - second.maxY
                let start = vertical ? max(first.y, second.y) : max(first.x, second.x)
                let end = vertical ? min(first.maxY, second.maxY) : min(first.maxX, second.maxX)
                // Allow native pixel rounding and the configured inter-window gap.
                guard distance >= -2, distance <= gap + 2, end - start > 2 else { continue }
                let position = vertical ? (first.maxX + second.x) / 2 : (first.y + second.maxY) / 2
                contacts.append(Contact(line: line, position: position, start: start, end: end,
                                        before: a, after: b))
            }
        }

        // Merge continuous runs (including T junctions). A blank cell between
        // two runs on the same grid line keeps them independently draggable.
        contacts.sort { $0.line == $1.line ? $0.start < $1.start : $0.line < $1.line }
        var result: [LinkedDivider] = []
        var index = 0
        while index < contacts.count {
            let first = contacts[index]
            var end = first.end
            var before = [first.before]
            var after = [first.after]
            index += 1
            while index < contacts.count {
                let next = contacts[index]
                let sharesBefore = before.contains(next.before)
                let sharesAfter = after.contains(next.after)
                // Two separated contacts still move together if a single
                // window spans the gap on either side.
                guard next.line == first.line,
                      sharesBefore || sharesAfter || next.start <= end + gap + 2,
                      abs(next.position - first.position) <= gap + 2 else { break }
                if !sharesBefore { before.append(next.before) }
                if !sharesAfter { after.append(next.after) }
                end = max(end, next.end)
                index += 1
            }
            let strip = vertical
                ? ScreenRect(x: first.position - 6, y: first.start, width: 12, height: end - first.start)
                : ScreenRect(x: first.start, y: first.position - 6, width: end - first.start, height: 12)
            if let clipped = strip.intersection(metrics.visibleFrame) {
                result.append(LinkedDivider(axis: axis, line: first.line, before: before, after: after,
                                            hitStrip: clipped))
            }
        }
        return result
    }
}
