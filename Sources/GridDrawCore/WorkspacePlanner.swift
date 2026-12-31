import Foundation

public struct WorkspacePlan: Equatable, Sendable {
    public struct Placement: Equatable, Sendable {
        public let window: OccupiedCells.Window
        public let span: GridSpan
        /// Global top-left AX points, ready for the same mover used by snaps.
        public let destination: ScreenRect
    }

    public let config: GridConfig
    public let placements: [Placement]
    public let unmatched: [WorkspaceLayout.Slot]
}

public enum WorkspacePlanner {
    private typealias Window = OccupiedCells.Window

    private static func candidates(_ windows: [Window]) -> [Window] {
        var numbers = Set<UInt32>()
        return windows.sorted { $0.zOrder < $1.zOrder }.filter { window in
            guard window.pid > 0, window.windowNumber != 0, window.bounds.isUsable,
                  let bundle = window.bundleID, WorkspaceLayout.Slot.validBundle(bundle) else { return false }
            return numbers.insert(window.windowNumber).inserted
        }
    }

    private static func localFrame(of window: Window, on display: DisplayArea) -> ScreenRect? {
        guard let projected = WindowFootprint(bounds: window.bounds, displayBounds: display.bounds) else { return nil }
        let frame = projected.localFrame
        // Don't save a sliver of a window belonging to a neighboring display.
        guard frame.width * frame.height >= window.bounds.width * window.bounds.height * 0.5 else { return nil }
        return frame
    }

    private static func metrics(_ config: GridConfig, on display: DisplayArea) -> GridMetrics {
        let bounds = display.bounds
        return GridMath.metrics(config: config, visibleFrame: ScreenRect(x: 0, y: 0,
                                                                       width: bounds.width, height: bounds.height))
    }

    public static func capture(name: String, config: GridConfig, on display: DisplayArea,
                               windows: [OccupiedCells.Window]) -> WorkspaceLayout? {
        guard display.id != 0, display.bounds.isUsable, config.isValid else { return nil }
        let grid = GridLimits.clamp(config, visibleFrame: display.bounds)
        let geometry = metrics(grid, on: display)
        let slots = candidates(windows).compactMap { window -> WorkspaceLayout.Slot? in
            guard let frame = localFrame(of: window, on: display), let bundle = window.bundleID else { return nil }
            return WorkspaceLayout.Slot(bundleID: bundle, span: geometry.snappedSpan(for: frame),
                                        windowNumber: window.windowNumber)
        }
        guard !slots.isEmpty else { return nil }
        return WorkspaceLayout(name: name, config: grid, slots: slots)
    }

    public static func plan(_ layout: WorkspaceLayout, on display: DisplayArea,
                            windows: [OccupiedCells.Window]) -> WorkspacePlan? {
        guard display.id != 0, display.bounds.isUsable, layout.isValid else { return nil }
        let grid = GridLimits.clamp(layout.config, visibleFrame: display.bounds)
        let geometry = metrics(grid, on: display)
        var available = candidates(windows)
        var matches: [Int: Window] = [:]

        // Reserve all surviving hints before a missing or relaunched sibling
        // can take a later slot's exact match. Never trust a number alone.
        for (index, slot) in layout.slots.enumerated() {
            guard let number = slot.windowNumber, let match = available.firstIndex(where: {
                $0.windowNumber == number && $0.bundleID?.lowercased() == slot.bundleID.lowercased()
            }) else { continue }
            matches[index] = available.remove(at: match)
        }

        var placements: [WorkspacePlan.Placement] = []
        var unmatched: [WorkspaceLayout.Slot] = []
        for (index, slot) in layout.slots.enumerated() {
            if matches[index] == nil {
                let bundle = slot.bundleID.lowercased()
                let siblings = available.indices.filter { available[$0].bundleID?.lowercased() == bundle }
                let local = siblings.filter { localFrame(of: available[$0], on: display) != nil }
                let choices = local.isEmpty ? siblings : local
                // Use front-to-back order within an app, never guess between
                // multiple running copies with the same bundle identifier.
                if let first = choices.first, choices.allSatisfy({ available[$0].pid == available[first].pid }) {
                    matches[index] = available.remove(at: first)
                }
            }
            guard let window = matches[index] else {
                unmatched.append(slot)
                continue
            }
            let span = remap(slot.span, from: layout.config, to: grid)
            let destination = WindowFootprint.globalFrame(geometry.spanRect(span), displayBounds: display.bounds)
            placements.append(.init(window: window, span: span, destination: destination))
        }
        return WorkspacePlan(config: grid, placements: placements, unmatched: unmatched)
    }

    // Scale shared edges identically. Inclusive ends become exclusive grid
    // lines first so the right and bottom edges stay flush on smaller grids.
    private static func remap(_ span: GridSpan, from source: GridConfig, to target: GridConfig) -> GridSpan {
        func scale(_ start: Int, _ end: Int, _ old: Int, _ new: Int) -> (Int, Int) {
            let first = min(new - 1, (start * new + old / 2) / old)
            let last = ((end + 1) * new + old / 2) / old - 1
            return (first, max(first, last))
        }
        let x = scale(span.colStart, span.colEnd, source.columns, target.columns)
        let y = scale(span.rowStart, span.rowEnd, source.rows, target.rows)
        return GridSpan(colStart: x.0, colEnd: x.1, rowStart: y.0, rowEnd: y.1)
    }
}
