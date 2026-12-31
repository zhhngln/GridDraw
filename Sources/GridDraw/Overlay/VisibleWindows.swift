import AppKit
import CoreGraphics
import GridDrawCore

/// Geometry can change during a session. Keep the more expensive icon
/// lookups (including misses) across refreshes and grid density changes.
@MainActor
final class VisibleWindows {
    private var windows: [OccupiedCells.Window]
    private var bitmaps: [pid_t: CGImage] = [:]

    init(demo: Bool) {
        windows = demo ? [] : (Self.scan() ?? [])
    }

    func refresh() -> Bool {
        guard let next = Self.scan(), windows != next else { return false }
        windows = next
        return true
    }

    static func scan() -> [OccupiedCells.Window]? {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        var apps: [pid_t: NSRunningApplication] = [:]
        for app in NSWorkspace.shared.runningApplications {
            guard app.processIdentifier != ownPID, app.activationPolicy == .regular,
                  !app.isHidden, !app.isTerminated else { continue }
            apps[app.processIdentifier] = app
        }
        // System UI and GridDraw's own overlay must not invalidate a snapshot
        // just because they changed indices in the global window list.
        var order = 0
        return list.compactMap { info -> OccupiedCells.Window? in
            guard (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value, number != 0,
                  let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  let app = apps[pid],
                  ((info[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0,
                  let bounds = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 80, rect.height >= 60 else { return nil }
            let frame = ScreenRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
            guard frame.isUsable else { return nil }
            let name = info[kCGWindowOwnerName as String] as? String ?? app.localizedName ?? ""
            defer { order += 1 }
            return OccupiedCells.Window(pid: pid, bounds: frame, windowNumber: number,
                                        appName: name, bundleID: app.bundleIdentifier, zOrder: order)
        }
    }

    func icon(for pid: pid_t) -> NSImage {
        let bundleID = windows.first(where: { $0.pid == pid })?.bundleID
        return AppIconStore.shared.icon(pid: pid, bundleID: bundleID)
    }

    func bitmap(for pid: pid_t, scale: CGFloat) -> CGImage? {
        if let cached = bitmaps[pid] { return cached }
        let bundleID = windows.first(where: { $0.pid == pid })?.bundleID
        let image = AppIconStore.shared.bitmap(pid: pid, scale: scale, bundleID: bundleID)
        // Keep a symbol placeholder visible, but retry until the real app icon resolves.
        if AppIconStore.shared.hasResolvedIcon(pid: pid, bundleID: bundleID) {
            bitmaps[pid] = image
        }
        return image
    }

    func snapshot(frame: NSRect, metrics: GridMetrics) -> OccupiedCells {
        let overlay = ScreenRect(x: frame.minX, y: frame.minY, width: frame.width, height: frame.height)
        return OccupiedCells(windows: windows, primaryMaxY: ScreenLookup.primaryMaxY(),
                             overlayFrame: overlay, metrics: metrics)
    }
}

extension ScreenRect {
    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
}
