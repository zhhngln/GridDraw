import AppKit

@MainActor
enum MenuBarIconRenderer {
    private static let template: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // Bento Split at menu-bar size: solid left pane, two hollow stacked right panes.
            let retina = abs(context.ctm.a) >= 1.5
            context.setFillColor(NSColor.black.cgColor)
            context.setStrokeColor(NSColor.black.cgColor)

            let left: CGRect
            let top: CGRect
            let bottom: CGRect
            let leftRadius: CGFloat
            let rightRadius: CGFloat
            let stroke: CGFloat
            if retina {
                left = CGRect(x: 1.5, y: 1.5, width: 7.5, height: 15)
                top = CGRect(x: 10.5, y: 9.75, width: 6, height: 6.75)
                bottom = CGRect(x: 10.5, y: 1.5, width: 6, height: 6.75)
                leftRadius = 2.1
                rightRadius = 1.7
                stroke = 1.15
            } else {
                left = CGRect(x: 2, y: 2, width: 7, height: 14)
                top = CGRect(x: 11, y: 10, width: 5, height: 6)
                bottom = CGRect(x: 11, y: 2, width: 5, height: 6)
                leftRadius = 2
                rightRadius = 1.5
                stroke = 1.2
            }

            context.addPath(CGPath(roundedRect: left, cornerWidth: leftRadius, cornerHeight: leftRadius, transform: nil))
            context.fillPath()

            context.setLineWidth(stroke)
            context.setLineJoin(.round)
            for pane in [top, bottom] {
                let inset = pane.insetBy(dx: stroke / 2, dy: stroke / 2)
                context.addPath(CGPath(roundedRect: inset, cornerWidth: rightRadius, cornerHeight: rightRadius, transform: nil))
                context.strokePath()
            }
            return true
        }
        image.isTemplate = true
        return image
    }()

    static func image() -> NSImage { template }
}
