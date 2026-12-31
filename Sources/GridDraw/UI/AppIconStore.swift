import AppKit
import GridDrawCore

/// Resolves and caches app icons so the overlay HUD, picker, and drag pills
/// never flash blank when a process icon is briefly unavailable.
@MainActor
final class AppIconStore {
    static let shared = AppIconStore()

    private var images: [String: NSImage] = [:]
    private let symbol: NSImage = {
        let image = NSImage(systemSymbolName: "macwindow", accessibilityDescription: "Window")
            ?? NSImage(size: NSSize(width: 18, height: 18))
        image.isTemplate = true
        return image
    }()

    func hasResolvedIcon(pid: pid_t, bundleID: String? = nil) -> Bool {
        _ = icon(pid: pid, bundleID: bundleID)
        let app = NSRunningApplication(processIdentifier: pid)
        let executablePath = app?.executableURL?.path
        let appPath = app?.bundleURL?.path ?? executablePath.flatMap(AppIconLookup.appBundlePath(containingExecutable:))
        let keys = AppIconLookup.cacheKeys(
            pid: pid,
            bundleID: bundleID ?? app?.bundleIdentifier,
            appPath: appPath
        )
        return images[keys.process] != nil
    }

    func icon(pid: pid_t, bundleID: String? = nil) -> NSImage {
        let app = NSRunningApplication(processIdentifier: pid)
        let bundlePath = app?.bundleURL?.path
        let executablePath = app?.executableURL?.path
        let appPath = bundlePath ?? executablePath.flatMap(AppIconLookup.appBundlePath(containingExecutable:))
        let keys = AppIconLookup.cacheKeys(
            pid: pid,
            bundleID: bundleID ?? app?.bundleIdentifier,
            appPath: appPath
        )
        if let cached = images[keys.process] { return cached }
        for key in keys.shared {
            if let cached = images[key] {
                images[keys.process] = cached
                return cached
            }
        }

        var resolved: NSImage?
        for source in AppIconLookup.sources(bundlePath: bundlePath, executablePath: executablePath) {
            if source == .symbol { break }
            if let image = image(for: source, app: app), isUsable(image) {
                resolved = image
                break
            }
        }
        guard let resolved, AppIconLookup.shouldCache(resolved: true) else { return symbol }
        images[keys.process] = resolved
        for key in keys.shared { images[key] = resolved }
        return resolved
    }

    func bitmap(pid: pid_t, scale: CGFloat, bundleID: String? = nil) -> CGImage? {
        let image = icon(pid: pid, bundleID: bundleID)
        let pixels = max(1, Int((16 * scale).rounded()))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        context.interpolationQuality = .high
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        let rect = NSRect(x: 0, y: 0, width: CGFloat(pixels), height: CGFloat(pixels))
        AppIconDrawing.draw(image, in: rect)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    private func image(for source: AppIconLookup.Source, app: NSRunningApplication?) -> NSImage? {
        switch source {
        case .runningApplication:
            return app?.icon
        case .bundleFile(let path), .parentApp(let path):
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return NSWorkspace.shared.icon(forFile: path)
        case .symbol:
            return symbol
        }
    }

    private func isUsable(_ image: NSImage) -> Bool {
        image.size.width >= 1 && image.size.height >= 1 && !image.representations.isEmpty
    }
}

enum AppIconDrawing {
    static func draw(_ image: NSImage, in rect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        let radius = min(rect.width, rect.height) * 0.22
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).addClip()
        if image.isTemplate {
            NSColor.white.set()
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 0.92,
                       respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        } else {
            image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                       respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}
