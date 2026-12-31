import AppKit
import CoreGraphics
import Foundation
import GridDrawCore

@MainActor
enum ScreenLookup {
    static func displayID(for screen: NSScreen) -> UInt32 {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    static func screen(for displayID: UInt32) -> NSScreen? {
        guard displayID != 0 else { return nil }
        return NSScreen.screens.first { self.displayID(for: $0) == displayID }
    }

    static func primaryMaxY() -> Double {
        Double(NSScreen.screens.first?.frame.maxY ?? NSScreen.main?.frame.maxY ?? 0)
    }

    static func screenContainingCursor() -> NSScreen? {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main ?? NSScreen.screens.first
    }

    static func areas() -> [DisplayArea] {
        NSScreen.screens.map { area(for: $0) }
    }

    static func area(for screen: NSScreen) -> DisplayArea {
        let frame = screen.visibleFrame
        let rect = ScreenRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
        return DisplayArea(id: displayID(for: screen),
                           bounds: ScreenCoordinates.appKitToAccessibility(rect, primaryMaxY: primaryMaxY()))
    }
}
