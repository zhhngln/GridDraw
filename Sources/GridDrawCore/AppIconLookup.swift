import Foundation

/// Pure icon-lookup rules. AppKit performs the actual image fetch; this
/// decides which sources to try and which results are safe to cache.
public enum AppIconLookup {
    public enum Source: Equatable, Sendable {
        case runningApplication
        case bundleFile(String)
        case parentApp(String)
        case symbol
    }

    public struct CacheKeys: Equatable, Sendable {
        public var process: String
        public var shared: [String]
    }

    /// Walk up from a helper or multi-instance binary to the nearest `.app`.
    public static func appBundlePath(containingExecutable path: String) -> String? {
        guard !path.isEmpty else { return nil }
        var url = URL(fileURLWithPath: path)
        while true {
            if url.pathExtension.lowercased() == "app" { return url.path }
            let parent = url.deletingLastPathComponent()
            if parent.path == url.path || parent.path == "/" || parent.path.isEmpty { return nil }
            url = parent
        }
    }

    public static func sources(bundlePath: String?, executablePath: String?) -> [Source] {
        var steps: [Source] = [.runningApplication]
        if let bundlePath, !bundlePath.isEmpty {
            steps.append(.bundleFile(bundlePath))
        }
        if let executablePath, let parent = appBundlePath(containingExecutable: executablePath) {
            steps.append(.parentApp(parent))
        }
        steps.append(.symbol)
        return steps
    }

    /// A miss must be retried. Caching nil is what made the HUD icon vanish
    /// after a transient process lookup during a window switch.
    public static func shouldCache(resolved: Bool) -> Bool { resolved }

    public static func cacheKeys(pid: Int32, bundleID: String?, appPath: String?) -> CacheKeys {
        var shared: [String] = []
        if let bundleID, !bundleID.isEmpty { shared.append("bundle:\(bundleID)") }
        if let appPath, !appPath.isEmpty { shared.append("path:\(appPath)") }
        return CacheKeys(process: "pid:\(pid)", shared: shared)
    }
}
