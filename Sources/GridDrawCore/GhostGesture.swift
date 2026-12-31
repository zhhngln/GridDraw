/// A press owns its original layout until release or cancellation. A pill
/// can still be a click, while a divider starts resizing immediately.
public struct GhostGesture: Sendable {
    public enum Outcome: Equatable, Sendable {
        case none
        case switchTarget(OverlayTarget)
        case swap([GhostMove])
        case resize([GhostMove])
    }

    private static let dragThreshold = 6.0
    private let layout: GhostLayout
    private let startX: Double
    private let startY: Double
    public let handle: GhostLayout.Handle
    public private(set) var isDragging: Bool
    public private(set) var destination: GhostWindow?
    public private(set) var preview: [GhostMove] = []

    public init?(in layout: GhostLayout, x: Double, y: Double) {
        guard let handle = layout.handle(x: x, y: y) else { return nil }
        self.layout = layout
        self.handle = handle
        startX = x
        startY = y
        switch handle {
        case .pill: isDragging = false
        case .divider: isDragging = true
        }
    }

    /// Count motion over controls too, but never use them as drop targets.
    /// Once the threshold is crossed, returning to the pill cannot click it.
    public mutating func update(x: Double, y: Double, overControl: Bool = false) {
        let metrics = layout.metrics
        switch handle {
        case .pill(let source):
            if !isDragging {
                let dx = x - startX
                let dy = y - startY
                guard dx * dx + dy * dy >= Self.dragThreshold * Self.dragThreshold else { return }
                isDragging = true
            }
            destination = overControl ? nil : layout.target(x: x, y: y, excluding: source)
            preview = destination.map { WindowSwapMath.moves(source, $0, metrics: metrics) } ?? []
        case .divider(let divider):
            let line = overControl ? divider.line : divider.snappedLine(x: x, y: y, metrics: metrics)
            preview = divider.moves(to: line, metrics: metrics)
        }
    }

    public mutating func finish(x: Double, y: Double, overControl: Bool = false) -> Outcome {
        // Mouse up may be the first event beyond the threshold, or may
        // invalidate the last preview by landing outside both windows.
        update(x: x, y: y, overControl: overControl)
        switch handle {
        case .pill(let source):
            if isDragging { return preview.isEmpty ? .none : .swap(preview) }
            guard !overControl, layout.handle(x: x, y: y) == handle,
                  !layout.isTarget(source) else { return .none }
            return .switchTarget(OverlayTarget(window: source.window))
        case .divider:
            return preview.isEmpty ? .none : .resize(preview)
        }
    }
}
