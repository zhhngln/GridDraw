import AppKit
import GridDrawCore

/// A small, independently backed view. The canvas owns mouse tracking and keyboard focus.
@MainActor
final class OverlayToolbar: NSView {
    private(set) var target: OverlayTarget
    var onTargetChange: (@MainActor () -> Void)?
    private(set) var saveForApp = false
    private var picker: TargetPicker?
    private var candidates: [OverlayTarget] = []
    private let session: VisibleWindows
    private let rowHeight: CGFloat = 28
    private var issue: String?
    private var keyboardSelection = false
    private let reduceTransparency = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

    init(target: OverlayTarget, session: VisibleWindows, width: CGFloat) {
        self.session = session
        self.target = target
        super.init(frame: NSRect(x: 0, y: 0, width: min(636, width), height: 348))
        wantsLayer = true
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        drawPill()
        if let picker {
            drawPicker(picker)
        } else if let issue {
            let box = NSRect(x: pill.minX, y: pill.maxY + 8, width: pill.width, height: 44)
            NSColor(calibratedWhite: 0.09, alpha: 0.98).setFill()
            NSBezierPath(roundedRect: box, xRadius: 12, yRadius: 12).fill()
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: NSColor.white, .paragraphStyle: style
            ]
            let singleLine = (issue as NSString).size(withAttributes: attributes).width <= box.width - 24
            (issue as NSString).draw(in: box.insetBy(dx: 12, dy: singleLine ? 14 : 6), withAttributes: attributes)
        }
    }

    func showIssue(_ text: String) {
        issue = text
        needsDisplay = true
    }

    func selectionChanged(keyboard: Bool) {
        guard issue != nil || keyboard != keyboardSelection else { return }
        issue = nil
        keyboardSelection = keyboard
        needsDisplay = true
    }

    func containsControl(at point: NSPoint) -> Bool {
        pill.contains(point) || (picker != nil && pickerRect.contains(point))
    }

    func overlapsPill(_ rect: NSRect) -> Bool { pill.intersects(rect) }

    func isCancel(at point: NSPoint) -> Bool {
        picker == nil && pill.contains(point) && pill.maxX - toggle.maxX >= 94 && point.x >= pill.maxX - 90
    }

    func toggleRemember() {
        guard target.bundleIdentifier != nil else {
            showIssue("This app has no bundle identifier for saving a layout.")
            return
        }
        saveForApp.toggle()
        needsDisplay = true
    }

    private func togglePicker(_ targets: () -> [OverlayTarget]) {
        if picker == nil {
            candidates = targets()
            picker = TargetPicker(names: candidates.map(\.name))
        } else {
            picker = nil
        }
        needsDisplay = true
    }

    private func choose(_ index: Int?) {
        guard let index, candidates.indices.contains(index) else { return }
        // Picker entries always follow the app's front window, including
        // when choosing the same app after clicking one of its pills.
        selectTarget(candidates[index])
    }

    func selectTarget(_ next: OverlayTarget) {
        picker = nil
        issue = nil
        if next.pid != target.pid { saveForApp = false }
        target = next
        onTargetChange?()
        needsDisplay = true
    }

    func hover(at point: NSPoint) {
        guard let row = pickerRow(at: point), row != picker?.row else { return }
        picker?.highlight(row)
        needsDisplay = true
    }

    func handleClick(at point: NSPoint, targets: () -> [OverlayTarget]) -> Bool {
        if toggle.contains(point) {
            toggleRemember()
            return true
        }
        if pill.contains(point) {
            if point.x < toggle.minX || picker != nil { togglePicker(targets) }
            return true
        }
        guard picker != nil else { return false }
        if let row = pickerRow(at: point) {
            choose(picker?.candidate(number: row + 1))
        } else if !pickerRect.contains(point) {
            picker = nil
            needsDisplay = true
        }
        return true
    }

    func handleKey(_ event: NSEvent, targets: () -> [OverlayTarget]) -> Bool {
        if event.keyCode == 48 {
            if !event.isARepeat { togglePicker(targets) }
            return true
        }
        guard picker != nil else { return false }
        switch event.keyCode {
        case 53: picker = nil
        case 36, 76: choose(picker?.candidate())
        case 51: picker?.backspace()
        case 125, 126: picker?.advance(up: event.keyCode == 126)
        default:
            guard let text = event.characters else { return true }
            if let number = Int(text), (1...8).contains(number) {
                choose(picker?.candidate(number: number))
            } else if !event.modifierFlags.contains(.function) {
                picker?.type(text)
            }
        }
        needsDisplay = true
        return true
    }

    private var pill: NSRect {
        NSRect(x: 18, y: 18, width: max(0, bounds.width - 36), height: 40)
    }

    private var toggle: NSRect {
        let width: CGFloat = pill.width < 370 ? 88 : 172
        return NSRect(x: pill.minX + min(184, max(0, pill.width - width - 10)),
                      y: pill.minY + 8, width: width, height: 24)
    }

    private func drawPill() {
        let capsule = NSBezierPath(roundedRect: pill, xRadius: 20, yRadius: 20)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.38)
        shadow.shadowBlurRadius = 16
        shadow.shadowOffset = NSSize(width: 0, height: -3)
        shadow.set()
        NSColor(calibratedWhite: 0.105, alpha: reduceTransparency ? 1 : 0.88).setFill()
        capsule.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor(calibratedWhite: 1, alpha: 0.22).setStroke()
        capsule.lineWidth = 0.75
        capsule.stroke()

        AppIconDrawing.draw(session.icon(for: target.pid), in: NSRect(x: pill.minX + 12, y: pill.minY + 10, width: 20, height: 20))
        let tab = NSRect(x: toggle.minX - 40, y: pill.minY + 11, width: 28, height: 18)
        label(target.name, in: NSRect(x: pill.minX + 38, y: pill.minY, width: max(0, tab.minX - pill.minX - 44),
                                     height: pill.height), bold: true)
        drawKeycap("tab", in: tab, dark: false)

        NSColor(calibratedWhite: 1, alpha: saveForApp ? 0.96 : 0.11).setFill()
        NSBezierPath(roundedRect: toggle, xRadius: 12, yRadius: 12).fill()
        let text = toggle.width < 100 ? "Save" : "Remember for this app"
        label(text, in: NSRect(x: toggle.minX + 11, y: toggle.minY, width: toggle.width - 36, height: 24),
              color: saveForApp ? .black : .white, size: 11)
        drawKeycap("R", in: NSRect(x: toggle.maxX - 24, y: toggle.minY + 3, width: 18, height: 18), dark: saveForApp)

        let room = pill.maxX - toggle.maxX
        if room >= 218 {
            let cap = NSRect(x: toggle.maxX + 16, y: pill.minY + 11, width: 32, height: 18)
            drawKeycap(picker != nil ? "↑ ↓" : keyboardSelection ? "↩" : "1–6", in: cap, dark: false)
            label(picker != nil ? "Choose" : keyboardSelection ? "Snap" : "Grid density",
                  in: NSRect(x: cap.maxX + 6, y: pill.minY, width: 74, height: 40), size: 11)
        }
        if room >= 94 {
            let cap = NSRect(x: pill.maxX - 84, y: pill.minY + 11, width: 28, height: 18)
            drawKeycap("esc", in: cap, dark: false)
            label(picker == nil ? "Cancel" : "Back", in: NSRect(x: cap.maxX + 6, y: pill.minY, width: 42, height: 40), size: 11)
        }
    }

    private func label(_ text: String, in rect: NSRect, color: NSColor = .white,
                       size: CGFloat = 12, bold: Bool = false) {
        let style = NSMutableParagraphStyle()
        style.lineBreakMode = .byTruncatingTail
        let font = NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .medium)
        let height = ceil(font.ascender - font.descender + font.leading)
        let line = NSRect(x: rect.minX, y: (rect.midY - height / 2).rounded(), width: rect.width, height: height)
        (text as NSString).draw(in: line, withAttributes: [.font: font, .foregroundColor: color, .paragraphStyle: style])
    }

    private func drawKeycap(_ text: String, in rect: NSRect, dark: Bool) {
        NSColor(calibratedWhite: dark ? 0 : 1, alpha: dark ? 0.08 : 0.12).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 4, yRadius: 4).fill()
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: dark ? NSColor.black : NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        (text as NSString).draw(at: NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2),
                                withAttributes: attrs)
    }

    private var pickerRect: NSRect {
        let height = CGFloat(max(1, picker?.matches.count ?? 0)) * rowHeight + 44
        return NSRect(x: pill.minX, y: pill.maxY + 8, width: pill.width, height: height)
    }

    private func rowRect(_ index: Int) -> NSRect {
        NSRect(x: pickerRect.minX + 8, y: pickerRect.maxY - 36 - CGFloat(index + 1) * rowHeight,
               width: pickerRect.width - 16, height: rowHeight)
    }

    private func pickerRow(at point: NSPoint) -> Int? {
        guard let picker, pickerRect.contains(point) else { return nil }
        return picker.matches.indices.first { rowRect($0).contains(point) }
    }

    private func drawPicker(_ picker: TargetPicker) {
        let rect = pickerRect
        NSColor(calibratedWhite: 0.085, alpha: 1).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14).fill()
        let header = NSRect(x: rect.minX + 16, y: rect.maxY - 36, width: rect.width - 32, height: 36)
        let query = NSRect(x: header.minX, y: header.minY, width: header.width > 450 ? header.width - 152 : header.width,
                           height: header.height)
        label(picker.query.isEmpty ? "Type to find an app" : picker.query, in: query,
              color: picker.query.isEmpty ? .lightGray : .white, bold: true)
        if header.width > 450 {
            label("1–8 to pick    ↩ to confirm", in: NSRect(x: header.maxX - 140, y: header.minY, width: 140, height: 36),
                  color: .lightGray, size: 11)
        }
        if picker.matches.isEmpty {
            label("No matching applications", in: rowRect(0).insetBy(dx: 8, dy: 0), color: .lightGray)
        }
        for (row, index) in picker.matches.enumerated() {
            let app = candidates[index]
            let box = rowRect(row)
            if row == picker.row {
                NSColor(calibratedWhite: 0.26, alpha: 1).setFill()
                NSBezierPath(roundedRect: box, xRadius: 7, yRadius: 7).fill()
            }
            drawKeycap(String(row + 1), in: NSRect(x: box.minX + 8, y: box.minY + 5, width: 18, height: 18), dark: false)
            AppIconDrawing.draw(session.icon(for: app.pid), in: NSRect(x: box.minX + 34, y: box.minY + 5, width: 18, height: 18))
            label(app.name, in: NSRect(x: box.minX + 60, y: box.minY, width: box.width - 80, height: rowHeight),
                  bold: row == picker.row)
        }
    }
}
