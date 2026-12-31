import AppKit
import QuartzCore
import SwiftUI
import GridDrawCore

@MainActor
final class GridOverlayController {
    private var window: OverlayWindow?
    private var canvas: GridCanvasView?
    private var refreshTask: Task<Void, Never>?
    private unowned let state: AppState

    init(state: AppState) {
        self.state = state
    }

    var isVisible: Bool { window?.isVisible == true }

    func showIssue(_ text: String) {
        canvas?.toolbar.showIssue(text)
    }

    func show(target: OverlayTarget, screen: NSScreen, demoSpan: GridSpan?, holdOpen: Bool) {
        present(target: target, screen: screen, demoSpan: demoSpan, holdOpen: holdOpen,
                session: VisibleWindows(demo: holdOpen))
    }

    private func present(target: OverlayTarget, screen: NSScreen, demoSpan: GridSpan?,
                         holdOpen: Bool, session: VisibleWindows, rebuilding: Bool = false) {
        // Keep the key window in place while replacing the grid's geometry.
        let existingWindow = rebuilding ? self.window : nil
        let previous = rebuilding ? self.canvas?.interaction : nil
        let remember = rebuilding && self.canvas?.toolbar.saveForApp == true
        if rebuilding {
            refreshTask?.cancel()
        } else {
            dismiss(animated: false)
        }
        let canvas = GridCanvasView(state: state, target: target, screen: screen, holdOpen: holdOpen,
                                    session: session)
        if remember { canvas.toolbar.toggleRemember() }
        let overlayFrame = screen.visibleFrame
        let window = existingWindow ?? OverlayWindow(
            contentRect: overlayFrame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isOpaque = false
        window.backgroundColor = .clear
        window.level = NSWindow.Level(rawValue: Int(CGShieldingWindowLevel()))
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.acceptsMouseMovedEvents = true
        window.ignoresMouseEvents = false
        window.hasShadow = false
        let container = NSView(frame: NSRect(origin: .zero, size: overlayFrame.size))
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            window.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 1)
        } else {
            let effect = NSVisualEffectView(frame: container.bounds)
            effect.autoresizingMask = [.width, .height]
            effect.appearance = NSAppearance(named: .darkAqua)
            effect.material = .fullScreenUI
            effect.blendingMode = .behindWindow
            effect.state = .active
            container.addSubview(effect)
        }
        let snapshot = session.snapshot(frame: overlayFrame, metrics: canvas.metrics)
        let blueprint = BlueprintView(frame: container.bounds, config: canvas.config,
                                      metrics: canvas.metrics, snapshot: snapshot)
        canvas.toolbar.onTargetChange = { [weak blueprint, weak canvas] in
            guard let blueprint, let canvas else { return }
            canvas.configureGhosts(from: blueprint)
        }
        canvas.configureGhosts(from: blueprint)
        container.addSubview(blueprint)
        canvas.frame = container.bounds
        canvas.autoresizingMask = [.width, .height]
        container.addSubview(canvas)
        container.addSubview(canvas.toolbar)
        if !holdOpen {
            let bar = NSHostingView(rootView: OverlayWorkspaceBar(state: state, display: ScreenLookup.area(for: screen),
                                                                 config: canvas.config, layouts: state.workspaces))
            container.addSubview(bar)
            let size = bar.fittingSize
            let bounds = ScreenRect(x: 0, y: 0, width: overlayFrame.width, height: overlayFrame.height)
            bar.frame = OverlayLayout.workspaceBarFrame(width: size.width, height: size.height, in: bounds,
                                                        avoiding: blueprint.footprints.compactMap(\.pill)).cgRect
            canvas.workspaceBar = bar
        }
        if let previous { canvas.restore(previous) }
        if let demoSpan { canvas.select(demoSpan) }
        window.contentView = container
        window.setFrame(overlayFrame, display: true)
        let animate = !rebuilding && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        window.alphaValue = animate ? 0 : 1
        if !rebuilding {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
        window.makeFirstResponder(canvas)
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                window.animator().alphaValue = 1
            }
        }
        if !holdOpen {
            window.onResign = { [weak self] in self?.dismiss(animated: false) }
            // Keep polling out of the pointer path. Never replace the ghost
            // identities or geometry underneath a swap or linked resize.
            refreshTask = Task { @MainActor [weak canvas, weak blueprint] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 750_000_000)
                    guard !Task.isCancelled, let canvas, let blueprint else { return }
                    guard !canvas.ghosts.isTracking, canvas.session.refresh() else { continue }
                    let next = canvas.session.snapshot(frame: overlayFrame, metrics: canvas.metrics)
                    blueprint.refresh(next)
                    canvas.configureGhosts(from: blueprint)
                }
            }
        }
        self.window = window
        self.canvas = canvas
    }

    func configurationChanged(for displayID: UInt32) {
        guard let canvas, ScreenLookup.displayID(for: canvas.screen) == displayID else { return }
        present(target: canvas.toolbar.target, screen: canvas.screen, demoSpan: nil,
                holdOpen: canvas.holdOpen, session: canvas.session, rebuilding: true)
    }

    func dismiss(animated: Bool) {
        refreshTask?.cancel()
        refreshTask = nil
        guard let window else { return }
        window.onResign = nil
        canvas?.cancelGestures()
        self.window = nil
        self.canvas = nil
        window.ignoresMouseEvents = true
        window.makeFirstResponder(nil)
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup({ context in
                context.duration = 0.10
                window.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    window.orderOut(nil)
                    window.contentView = nil
                }
            })
        } else {
            window.orderOut(nil)
            window.contentView = nil
        }
    }
}

private final class OverlayWindow: NSWindow {
    var onResign: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func resignKey() {
        super.resignKey()
        onResign?()
    }
}

/// The overlay and all its layers use local, bottom-left coordinates.
@MainActor
private final class GridCanvasView: NSView {
    private unowned let state: AppState
    let screen: NSScreen
    private let displayArea: DisplayArea
    let holdOpen: Bool
    let config: GridConfig
    let metrics: GridMetrics
    let toolbar: OverlayToolbar
    weak var workspaceBar: NSView?
    let session: VisibleWindows
    let ghosts: GhostInteraction
    private let hover = CALayer()
    private let glass = CAGradientLayer()
    private let badge = CALayer()
    private let readout = CATextLayer()
    private var lastReadout: SelectionReadout?
    private(set) var interaction = GridInteraction()
    private var tracking: NSTrackingArea?
    private var hoverPoint: NSPoint?

    init(state: AppState, target: OverlayTarget, screen: NSScreen, holdOpen: Bool, session: VisibleWindows) {
        self.state = state
        self.screen = screen
        self.holdOpen = holdOpen
        self.session = session
        let size = screen.visibleFrame.size
        displayArea = ScreenLookup.area(for: screen)
        toolbar = OverlayToolbar(target: target, session: session, width: size.width)
        config = state.config(for: screen)
        metrics = GridMath.metrics(config: config, visibleFrame: ScreenRect(x: 0, y: 0, width: size.width, height: size.height))
        let surface = CALayer()
        surface.frame = NSRect(origin: .zero, size: size)
        ghosts = GhostInteraction(session: session, metrics: metrics, surface: surface,
                                  scale: screen.backingScaleFactor)
        super.init(frame: NSRect(origin: .zero, size: size))
        // Host the composited layers explicitly, independent of AppKit's backing-store lifecycle.
        layer = surface
        wantsLayer = true
        hover.backgroundColor = NSColor.white.withAlphaComponent(0.08).cgColor
        glass.colors = [
            NSColor(calibratedWhite: 1, alpha: 0.20).cgColor,
            NSColor(calibratedWhite: 1, alpha: 0.35).cgColor
        ]
        glass.cornerRadius = 12
        glass.cornerCurve = .continuous
        glass.borderWidth = 1.5
        glass.borderColor = NSColor.white.withAlphaComponent(0.9).cgColor
        badge.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 0.82).cgColor
        badge.cornerRadius = 14
        badge.borderWidth = 0.5
        badge.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
        readout.contentsScale = screen.backingScaleFactor
        readout.alignmentMode = .center
        badge.addSublayer(readout)
        for component in [hover, glass, badge] {
            component.isHidden = true
            surface.addSublayer(component)
        }
        toolbar.setFrameOrigin(NSPoint(x: (bounds.width - toolbar.frame.width) / 2, y: 0))
    }

    required init?(coder: NSCoder) { nil }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func cancelGestures() {
        ghosts.reset()
        interaction = GridInteraction()
    }

    func configureGhosts(from blueprint: BlueprintView) {
        ghosts.configure(blueprint.footprints, activeWindow: blueprint.activeWindow(for: toolbar.target))
        // A refresh can move a handle under (or away from) a stationary pointer.
        if let hoverPoint { showHover(at: hoverPoint) }
    }

    private func hidePreview() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glass.isHidden = true
        badge.isHidden = true
        hover.isHidden = true
        CATransaction.commit()
    }

    func restore(_ previous: GridInteraction) {
        guard !previous.isDragging else { return }
        interaction = previous
        interaction.fit(to: config)
        if interaction.selection != nil {
            toolbar.selectionChanged(keyboard: true)
            renderSelection()
        } else {
            renderHover()
        }
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    private func cell(at point: NSPoint) -> GridCell {
        metrics.cell(atX: point.x, y: point.y)
    }

    override func mouseMoved(with event: NSEvent) {
        showHover(at: convert(event.locationInWindow, from: nil))
    }

    private func overControl(at point: NSPoint) -> Bool {
        if toolbar.containsControl(at: toolbar.convert(point, from: self)) { return true }
        guard let bar = workspaceBar, !bar.isHidden else { return false }
        return bar.frame.contains(point)
    }

    private func showHover(at point: NSPoint?) {
        hoverPoint = point
        guard let point else {
            _ = ghosts.hover(at: nil)
            updateHover(nil)
            return
        }
        toolbar.hover(at: toolbar.convert(point, from: self))
        let overToolbar = overControl(at: point)
        let overHandle = ghosts.hover(at: overToolbar ? nil : point)
        updateHover(overToolbar || overHandle ? nil : cell(at: point))
    }

    override func mouseExited(with event: NSEvent) {
        showHover(at: nil)
    }

    private func updateHover(_ cell: GridCell?) {
        guard interaction.move(to: cell) else { return }
        renderHover()
    }

    private func renderHover() {
        let cell = interaction.hover
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        hover.isHidden = cell == nil
        if let cell {
            hover.frame = metrics.cellRect(column: cell.column, row: cell.row).cgRect
        }
        CATransaction.commit()
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        hoverPoint = nil
        window?.makeFirstResponder(self)
        let local = toolbar.convert(point, from: self)
        if toolbar.isCancel(at: local) {
            state.dismissOverlay(animated: true)
            return
        }
        if toolbar.handleClick(at: local, targets: state.runningTargets) {
            showHover(at: nil)
            return
        }
        if ghosts.begin(at: point) {
            // A click can retarget an existing keyboard selection.
            updateHover(nil)
            if ghosts.isDragging { beginWindowDrag() }
            return
        }
        toolbar.selectionChanged(keyboard: false)
        workspaceBar?.isHidden = true
        let start = cell(at: point)
        if interaction.begin(at: start) { renderSelection() }
    }

    private func beginWindowDrag() {
        toolbar.selectionChanged(keyboard: false)
        workspaceBar?.isHidden = true
        interaction = GridInteraction()
        hidePreview()
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if ghosts.isTracking {
            let wasDragging = ghosts.isDragging
            ghosts.update(at: point, overControl: overControl(at: point))
            if !wasDragging && ghosts.isDragging { beginWindowDrag() }
            return
        }
        guard interaction.drag(to: cell(at: point)) else { return }
        renderSelection()
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if ghosts.isTracking {
            let outcome = ghosts.finish(at: point, overControl: overControl(at: point))
            workspaceBar?.isHidden = false
            switch outcome {
            case .none: break
            case .switchTarget(let target):
                toolbar.selectTarget(target)
            case .swap(let moves), .resize(let moves):
                if !holdOpen { state.commit(moves: moves, display: displayArea) }
                return
            }
            if bounds.contains(point) { showHover(at: point) }
            return
        }
        workspaceBar?.isHidden = false
        guard interaction.isDragging else { return }
        if interaction.end(at: cell(at: point)) { renderSelection() }
        if let selection = interaction.selection {
            snap(selection, remember: event.modifierFlags.contains(.shift))
        }
    }

    override func keyDown(with event: NSEvent) {
        // Keep shortcuts local to the canvas. The picker owns text, digits
        // and navigation until it closes. A drag always gets Escape first.
        let dragging = ghosts.isTracking || interaction.isDragging
        guard window?.firstResponder === self else {
            super.keyDown(with: event)
            return
        }
        if !dragging {
            guard event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
                super.keyDown(with: event)
                return
            }
            if toolbar.handleKey(event, targets: state.runningTargets) {
                showHover(at: nil)
                return
            }
        }
        let shift = event.modifierFlags.contains(.shift)
        let key: GridInteraction.Key
        switch event.keyCode {
        case 123: key = .arrow(.left, extending: shift)
        case 124: key = .arrow(.right, extending: shift)
        case 125: key = .arrow(.down, extending: shift)
        case 126: key = .arrow(.up, extending: shift)
        case 53: key = .escape
        case 36, 76: key = .apply
        default:
            if let text = event.characters, let digit = Int(text) {
                key = .density(digit)
            } else {
                guard !dragging, !event.isARepeat else { return }
                if event.charactersIgnoringModifiers?.lowercased() == "r" {
                    toolbar.toggleRemember()
                } else {
                    super.keyDown(with: event)
                }
                return
            }
        }
        // Cancelling an uncommitted pill press leaves the keyboard preview intact.
        if ghosts.isTracking && !ghosts.isDragging {
            if key == .escape && !event.isARepeat { ghosts.reset() }
            return
        }
        switch interaction.handle(key, config: config, visibleFrame: displayArea.bounds,
                                  windowDrag: ghosts.isTracking, isRepeat: event.isARepeat) {
        case .none: break
        case .preview:
            showHover(at: nil)
            toolbar.selectionChanged(keyboard: true)
            renderSelection()
        case .apply(let span):
            snap(span, remember: shift)
        case .changeDensity(let next):
            state.updateConfig(next, on: displayArea)
        case .densityUnavailable:
            toolbar.showIssue("That grid is too dense for this display and spacing.")
        case .cancelDrag:
            ghosts.reset()
            workspaceBar?.isHidden = false
            toolbar.selectionChanged(keyboard: false)
            hidePreview()
        case .dismiss:
            state.dismissOverlay(animated: true)
        }
    }

    func select(_ span: GridSpan) {
        _ = interaction.select(span)
        interaction.fit(to: config)
        renderSelection()
    }

    private func snap(_ selection: GridSpan, remember: Bool) {
        guard !holdOpen else { return }
        state.commit(selection: selection, target: toolbar.target, display: displayArea, saveRule: remember || toolbar.saveForApp)
    }

    private func renderSelection() {
        guard let span = interaction.selection else { return }
        let selection = metrics.spanRect(span)
        let rect = selection.cgRect
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        hover.isHidden = true
        glass.isHidden = false
        glass.frame = rect
        badge.isHidden = false

        let value = SelectionReadout(span: span, rect: selection)
        if value != lastReadout {
            lastReadout = value
            let text = NSMutableAttributedString(string: "\(value.columns) × \(value.rows)   ", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: NSColor.white
            ])
            text.append(NSAttributedString(string: "\(value.width) × \(value.height) pt", attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
                .foregroundColor: NSColor(calibratedWhite: 0.84, alpha: 1)
            ]))
            let width = ceil(text.size().width) + 24
            badge.bounds = CGRect(x: 0, y: 0, width: width, height: 28)
            readout.frame = CGRect(x: 0, y: 5, width: width, height: 18)
            readout.string = text
        }
        let inset = badge.bounds.width / 2 + 4
        let x = max(inset, min(bounds.width - inset, rect.midX))
        let center = CGPoint(x: x.rounded(), y: rect.midY.rounded())
        let badgeRect = CGRect(x: center.x - badge.bounds.width / 2, y: center.y - 14,
                               width: badge.bounds.width, height: 28)
        let overlaps = toolbar.overlapsPill(toolbar.convert(badgeRect, from: self))
        if let bar = workspaceBar, !bar.isHidden, bar.frame.intersects(badgeRect) {
            badge.position = CGPoint(x: center.x, y: bar.frame.minY - 18)
        } else {
            badge.position = overlaps ? CGPoint(x: center.x, y: 78) : center
        }
    }
}

/// This view's backing store is independent of the pointer, toolbar and preview.
@MainActor
private final class BlueprintView: NSView {
    private let config: GridConfig
    private let metrics: GridMetrics
    private var snapshot: OccupiedCells
    private(set) var footprints: [GhostWindow]
    private let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

    init(frame: NSRect, config: GridConfig, metrics: GridMetrics, snapshot: OccupiedCells) {
        self.config = config
        self.metrics = metrics
        self.snapshot = snapshot
        footprints = snapshot.ghosts()
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { nil }

    func activeWindow(for target: OverlayTarget) -> OccupiedCells.Window? {
        snapshot.targetWindow(for: target) {
            guard let window = try? WindowMover.frontWindow(pid: target.pid) else { return (nil, nil) }
            if let number = WindowMover.windowNumber(of: window) { return (number, nil) }
            return (nil, try? WindowMover.currentFrame(of: window))
        }
    }

    func refresh(_ next: OccupiedCells) {
        snapshot = next
        footprints = next.ghosts()
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let backdrop = reduceTransparency ? NSColor(calibratedWhite: 0.09, alpha: 1)
                                          : NSColor(calibratedWhite: 0.03, alpha: 0.28)
        backdrop.setFill()
        bounds.fill()
        // Fill the combined path once so overlapping windows never wash out the grid.
        let outlines = NSBezierPath()
        for ghost in footprints {
            let rect = ghost.localFrame.cgRect
            guard rect.width >= 12, rect.height >= 12 else { continue }
            outlines.append(NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9))
        }
        let fill = reduceTransparency ? NSColor(calibratedWhite: 0.16, alpha: 1)
                                      : NSColor(calibratedWhite: 1, alpha: 0.065)
        let stroke = reduceTransparency ? NSColor(calibratedWhite: 0.47, alpha: 1)
                                        : NSColor(calibratedWhite: 1, alpha: 0.26)
        fill.setFill()
        outlines.fill()
        stroke.setStroke()
        outlines.lineWidth = 1
        outlines.stroke()
        let pixel = 1 / (window?.backingScaleFactor ?? 2)
        func snap(_ value: CGFloat) -> CGFloat { (floor(value / pixel) + 0.5) * pixel }
        let grid = CGRect(x: metrics.originX, y: metrics.originY, width: metrics.usableWidth, height: metrics.usableHeight)
        let outer = NSBezierPath(rect: grid.insetBy(dx: pixel / 2, dy: pixel / 2))
        outer.lineWidth = pixel
        NSColor(calibratedWhite: 1, alpha: 0.32).setStroke()
        outer.stroke()

        let lines = NSBezierPath()
        let ticks = NSBezierPath()
        for column in 1..<config.columns {
            let left = metrics.cellRect(column: column - 1, row: 0)
            let right = metrics.cellRect(column: column, row: 0)
            let x = snap((left.maxX + right.x) / 2)
            lines.move(to: CGPoint(x: x, y: grid.minY))
            lines.line(to: CGPoint(x: x, y: grid.maxY))
            for row in 1..<config.rows {
                let upper = metrics.cellRect(column: 0, row: row - 1)
                let lower = metrics.cellRect(column: 0, row: row)
                let y = snap((upper.y + lower.maxY) / 2)
                if column == 1 {
                    lines.move(to: CGPoint(x: grid.minX, y: y))
                    lines.line(to: CGPoint(x: grid.maxX, y: y))
                }
                ticks.move(to: CGPoint(x: x - 3, y: y))
                ticks.line(to: CGPoint(x: x + 3, y: y))
                ticks.move(to: CGPoint(x: x, y: y - 3))
                ticks.line(to: CGPoint(x: x, y: y + 3))
            }
        }
        lines.lineWidth = pixel
        NSColor(calibratedWhite: 1, alpha: 0.21).setStroke()
        lines.stroke()
        ticks.lineWidth = pixel
        NSColor(calibratedWhite: 1, alpha: 0.52).setStroke()
        ticks.stroke()
    }
}
