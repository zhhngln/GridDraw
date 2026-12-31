import AppKit
import QuartzCore
import GridDrawCore

/// Only cached geometry and composited layers are touched between mouse down
/// and mouse up. The original grid gesture stays entirely in GridCanvasView.
@MainActor
final class GhostInteraction {
    private let session: VisibleWindows
    private let metrics: GridMetrics
    private let scale: CGFloat
    private let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    private let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    private let root = CALayer()
    private let glow = CALayer()
    private let activeRing = CALayer()
    private let source = CALayer()
    private let target = CALayer()
    private let primary = CAShapeLayer()
    private let secondary = CAShapeLayer()
    private var layout: GhostLayout
    private var pills: [UInt32: CALayer] = [:]
    private var lit: CALayer?
    private var gesture: GhostGesture?
    private var preview: [GhostMove] = []

    // A pending click also owns Escape, mouse up and the current snapshot.
    var isTracking: Bool { gesture != nil }
    var isDragging: Bool { gesture?.isDragging == true }

    init(session: VisibleWindows, metrics: GridMetrics, surface: CALayer, scale: CGFloat) {
        self.session = session
        self.metrics = metrics
        self.layout = GhostLayout(ghosts: [], metrics: metrics)
        self.scale = scale
        root.frame = surface.bounds
        surface.addSublayer(root)
        let bright = NSColor.white
        let muted = NSColor(calibratedWhite: 0.73, alpha: 1)
        for (highlight, outline, color) in [(source, primary, bright), (target, secondary, muted)] {
            highlight.cornerRadius = 9
            highlight.borderWidth = 1.5
            highlight.borderColor = color.withAlphaComponent(0.8).cgColor
            highlight.backgroundColor = color.withAlphaComponent(0.11).cgColor
            highlight.isHidden = true
            root.addSublayer(highlight)
            outline.frame = root.bounds
            outline.contentsScale = scale
            outline.fillColor = color.withAlphaComponent(0.08).cgColor
            outline.strokeColor = color.cgColor
            outline.lineWidth = 2
            outline.lineDashPattern = [6, 4]
            outline.lineCap = .round
            root.addSublayer(outline)
        }
        glow.backgroundColor = bright.cgColor
        glow.cornerRadius = 1
        glow.shadowColor = bright.cgColor
        glow.shadowRadius = 6
        glow.shadowOpacity = 0.95
        glow.shadowOffset = .zero
        glow.isHidden = true
        root.addSublayer(glow)

        // A separate, stationary stroke stays bright through hover fades.
        activeRing.contentsScale = scale
        activeRing.cornerRadius = 12
        activeRing.borderWidth = reduceTransparency || scale < 2 ? 2 : 1.5
        activeRing.borderColor = bright.cgColor
        if !reduceTransparency {
            activeRing.shadowColor = bright.cgColor
            activeRing.shadowOpacity = 0.36
            activeRing.shadowRadius = 4
            activeRing.shadowOffset = .zero
        }
    }

    func configure(_ ghosts: [GhostWindow], activeWindow: OccupiedCells.Window?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        reset()
        activeRing.removeFromSuperlayer()
        for layer in pills.values { layer.removeFromSuperlayer() }
        pills.removeAll()
        layout = GhostLayout(ghosts: ghosts, metrics: metrics, activeWindow: activeWindow) { pid in
            session.bitmap(for: pid, scale: scale) != nil
        }
        let fill = NSColor(calibratedWhite: 0.08, alpha: reduceTransparency ? 1 : 0.76)
        let border = reduceTransparency ? NSColor.darkGray : NSColor.white.withAlphaComponent(0.32)
        for ghost in layout.pills {
            guard let rect = ghost.pill?.cgRect,
                  let bitmap = session.bitmap(for: ghost.window.pid, scale: scale) else { continue }
            let pill = CALayer()
            pill.frame = rect
            pill.contentsScale = scale
            pill.cornerRadius = 12
            pill.backgroundColor = fill.cgColor
            pill.borderWidth = 0.5
            pill.borderColor = border.cgColor
            pill.opacity = reduceTransparency ? 1 : 0.72
            pill.shadowColor = NSColor.white.cgColor
            pill.shadowOffset = .zero
            let icon = CALayer()
            icon.frame = pill.bounds.insetBy(dx: 4, dy: 4)
            icon.contentsScale = scale
            icon.contents = bitmap
            pill.addSublayer(icon)
            root.addSublayer(pill)
            pills[ghost.windowNumber] = pill
        }
        if let active = layout.activeTarget, let pill = pills[active.windowNumber] {
            activeRing.frame = pill.frame
            root.addSublayer(activeRing)
        }
    }

    private func illuminate(_ pill: CALayer?) {
        guard lit !== pill else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(reduceMotion)
        CATransaction.setAnimationDuration(0.12)
        if reduceTransparency {
            lit?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 1).cgColor
            pill?.backgroundColor = NSColor(calibratedWhite: 0.32, alpha: 1).cgColor
        } else {
            lit?.opacity = 0.72
            lit?.shadowOpacity = 0
            pill?.opacity = 1
            pill?.shadowOpacity = 0.6
        }
        lit = pill
        CATransaction.commit()
    }

    private func showDivider(_ divider: LinkedDivider?, moves: [GhostMove] = []) {
        glow.isHidden = divider == nil
        guard let divider else { return }
        let strip = divider.hitStrip.cgRect
        if divider.axis == .vertical {
            let x = moves.first.map { $0.frame.maxX + metrics.gap / 2 } ?? Double(strip.midX)
            glow.frame = CGRect(x: x - 1, y: strip.minY, width: 2, height: strip.height)
            NSCursor.resizeLeftRight.set()
        } else {
            let y = moves.first.map { $0.frame.y - metrics.gap / 2 } ?? Double(strip.midY)
            glow.frame = CGRect(x: strip.minX, y: y - 1, width: strip.width, height: 2)
            NSCursor.resizeUpDown.set()
        }
    }

    /// True when a handle owns this point and cell hover should be hidden.
    func hover(at point: NSPoint?) -> Bool {
        guard !isTracking else { return true }
        let handle = point.flatMap { layout.handle(x: $0.x, y: $0.y) }
        showHandle(handle)
        return handle != nil
    }

    private func showHandle(_ handle: GhostLayout.Handle?) {
        if case .pill(let ghost)? = handle {
            illuminate(pills[ghost.windowNumber])
        } else {
            illuminate(nil)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if case .divider(let divider)? = handle {
            showDivider(divider)
        } else {
            showDivider(nil)
            if handle == nil { NSCursor.arrow.set() }
            else { NSCursor.openHand.set() }
        }
    }

    func begin(at point: NSPoint) -> Bool {
        gesture = GhostGesture(in: layout, x: point.x, y: point.y)
        showHandle(gesture?.handle)
        if isDragging { update(at: point, overControl: false) }
        return isTracking
    }

    func update(at point: NSPoint, overControl: Bool) {
        gesture?.update(x: point.x, y: point.y, overControl: overControl)
        guard let gesture, gesture.isDragging else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        switch gesture.handle {
        case .pill(let a):
            NSCursor.closedHand.set()
            source.frame = a.localFrame.cgRect
            source.isHidden = false
            target.isHidden = gesture.destination == nil
            if let b = gesture.destination { target.frame = b.localFrame.cgRect }
        case .divider(let divider):
            showDivider(divider, moves: gesture.preview)
        }
        drawPreview(gesture.preview)
    }

    private func drawPreview(_ moves: [GhostMove]) {
        guard preview != moves else { return }
        preview = moves
        let first = CGMutablePath()
        let rest = CGMutablePath()
        for (index, move) in moves.enumerated() {
            let path = index == 0 || source.isHidden ? first : rest
            path.addRoundedRect(in: move.frame.cgRect.insetBy(dx: 2, dy: 2), cornerWidth: 8, cornerHeight: 8)
        }
        primary.path = first
        secondary.path = rest
    }

    func finish(at point: NSPoint, overControl: Bool) -> GhostGesture.Outcome {
        defer { reset() }
        return gesture?.finish(x: point.x, y: point.y, overControl: overControl) ?? .none
    }

    func reset() {
        gesture = nil
        illuminate(nil)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        source.isHidden = true
        target.isHidden = true
        showDivider(nil)
        drawPreview([])
        CATransaction.commit()
        NSCursor.arrow.set()
    }
}
