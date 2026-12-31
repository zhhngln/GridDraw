import Foundation

/// Top-left coordinates for a miniature of the saved grid. Display margins
/// and gaps are in desktop points, so only cell proportions carry over.
public struct WorkspaceThumbnail: Equatable, Sendable {
    public let columnLines: [Double]
    public let rowLines: [Double]
    /// Same front-to-back order as the saved slots.
    public let regions: [ScreenRect]

    public init(layout: WorkspaceLayout, in bounds: ScreenRect, pixelScale: Double? = nil) {
        let grid = layout.config
        guard bounds.isUsable, grid.isValid else {
            columnLines = []
            rowLines = []
            regions = []
            return
        }

        // Project shared edges once. On a tiny canvas keep fractional cells
        // instead of rounding two adjacent edges onto the same pixel.
        func edges(_ start: Double, _ length: Double, _ count: Int) -> [Double] {
            (0...count).map { index in
                let edge = start + length * (Double(index) / Double(count))
                guard index > 0, index < count, let scale = pixelScale, scale.isFinite,
                      length * scale >= Double(count), (edge * scale).isFinite else { return edge }
                return (edge * scale).rounded() / scale
            }
        }
        let x = edges(bounds.x, bounds.width, grid.columns)
        let y = edges(bounds.y, bounds.height, grid.rows)
        columnLines = Array(x.dropFirst().dropLast())
        rowLines = Array(y.dropFirst().dropLast())
        regions = layout.slots.compactMap { slot in
            let span = slot.span
            guard span.fits(grid) else { return nil }
            let left = x[span.colStart]
            let top = y[span.rowStart]
            let rect = ScreenRect(x: left, y: top, width: x[span.colEnd + 1] - left,
                                  height: y[span.rowEnd + 1] - top)
            return rect.isUsable ? rect : nil
        }
    }
}
