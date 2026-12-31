/// The app picker follows the app's front window. A pill also identifies
/// one particular window for the lifetime of this overlay.
public struct OverlayTarget: Equatable, Sendable {
    public let pid: Int32
    public let bundleIdentifier: String?
    public let name: String
    public let chosenWindow: OccupiedCells.Window?

    public init(pid: Int32, bundleIdentifier: String, name: String) {
        self.pid = pid
        self.bundleIdentifier = bundleIdentifier
        self.name = name
        chosenWindow = nil
    }

    public init(window: OccupiedCells.Window) {
        pid = window.pid
        bundleIdentifier = window.bundleID
        name = window.appName.isEmpty ? (window.bundleID ?? "PID \(window.pid)") : window.appName
        chosenWindow = window
    }
}
