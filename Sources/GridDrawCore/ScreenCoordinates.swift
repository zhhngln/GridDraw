import Foundation

public enum ScreenCoordinates {
    /// AppKit uses a bottom-left global origin. Accessibility uses a top-left
    /// origin whose Y axis starts at the top of the primary display.
    public static func appKitToAccessibility(_ rect: ScreenRect, primaryMaxY: Double) -> ScreenRect {
        ScreenRect(
            x: rect.x,
            y: primaryMaxY - rect.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }

    public static func accessibilityToAppKit(_ rect: ScreenRect, primaryMaxY: Double) -> ScreenRect {
        ScreenRect(
            x: rect.x,
            y: primaryMaxY - rect.y - rect.height,
            width: rect.width,
            height: rect.height
        )
    }
}

/// Both inputs are global, top-left CG/AX rectangles in points. The output is
/// local to the bottom-left of the *visible* display, including any Dock inset.
public struct WindowFootprint: Equatable, Sendable {
    public let localFrame: ScreenRect
    public let unclippedFrame: ScreenRect

    public init?(bounds: ScreenRect, displayBounds: ScreenRect) {
        guard displayBounds.isUsable, bounds.isUsable else { return nil }
        let local = ScreenRect(x: bounds.x - displayBounds.x, y: displayBounds.maxY - bounds.maxY,
                               width: bounds.width, height: bounds.height)
        let canvas = ScreenRect(x: 0, y: 0, width: displayBounds.width, height: displayBounds.height)
        guard let clipped = local.intersection(canvas) else { return nil }
        localFrame = clipped
        unclippedFrame = local
    }

    public static func globalFrame(_ local: ScreenRect, displayBounds: ScreenRect) -> ScreenRect {
        ScreenRect(x: displayBounds.x + local.x, y: displayBounds.maxY - local.maxY,
                   width: local.width, height: local.height)
    }
}
