public extension ScreenRect {
    var isUsable: Bool {
        x.isFinite && y.isFinite && width > 0 && height > 0 && maxX.isFinite && maxY.isFinite
    }

    func fitted(in bounds: ScreenRect) -> ScreenRect {
        let w = min(width, bounds.width)
        let h = min(height, bounds.height)
        return ScreenRect(x: min(max(x, bounds.x), bounds.maxX - w),
                          y: min(max(y, bounds.y), bounds.maxY - h), width: w, height: h)
    }

    func intersection(_ other: ScreenRect) -> ScreenRect? {
        guard isUsable, other.isUsable else { return nil }
        let left = max(x, other.x)
        let bottom = max(y, other.y)
        let w = min(maxX, other.maxX) - left
        let h = min(maxY, other.maxY) - bottom
        guard w > 0, h > 0 else { return nil }
        return ScreenRect(x: left, y: bottom, width: w, height: h)
    }
}

/// Visible display bounds and window frames in global, top-left AX points.
/// Backing pixels never enter the calculation, even across mixed scales.
public struct DisplayArea: Equatable, Sendable {
    public let id: UInt32
    public let bounds: ScreenRect

    public init(id: UInt32, bounds: ScreenRect) {
        self.id = id
        self.bounds = bounds
    }

    public static func bestMatch(for frame: ScreenRect, in displays: [Self]) -> Self? {
        var best: Self?
        var area = 0.0
        for display in displays where display.id != 0 {
            guard let overlap = frame.intersection(display.bounds) else { continue }
            let candidate = overlap.width * overlap.height
            if candidate > area {
                best = display
                area = candidate
            }
        }
        return best
    }

    public func restore(_ frame: ScreenRect, on displays: [Self]) -> ScreenRect? {
        guard id != 0, bounds.intersection(frame) != nil,
              let current = displays.first(where: { $0.id == id })?.bounds, current.isUsable else { return nil }
        // Preserve intentionally straddling frames on an unchanged desktop.
        if bounds == current { return frame }
        let sx = current.width / bounds.width
        let sy = current.height / bounds.height
        let next = ScreenRect(x: current.x + (frame.x - bounds.x) * sx,
                              y: current.y + (frame.y - bounds.y) * sy,
                              width: frame.width * sx, height: frame.height * sy)
        return next.isUsable ? next.fitted(in: current) : nil
    }
}
