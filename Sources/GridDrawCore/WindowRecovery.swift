public enum AccessibilityStatus: Equatable, Sendable {
    case required, revoked, stale, ready

    public enum Probe: Sendable { case succeeded, denied, inconclusive }

    /// A timeout or an app with no focused window is not evidence of a TCC denial.
    public func checked(trusted: Bool, previouslyGranted: Bool, probe: Probe) -> Self {
        guard trusted else { return previouslyGranted || self != .required ? .revoked : .required }
        switch probe {
        case .denied: return .stale
        case .succeeded: return .ready
        case .inconclusive: return self == .stale ? .stale : .ready
        }
    }
}

public enum WindowIssue: Error, Equatable, Sendable {
    case permission, noWindow, unresponsive, protectedWindow, fixedSize
    case fullScreen, minimized, changed, constrained, displayUnavailable
    case appUnavailable, ambiguousApp, invalidRule

    public static func restriction(fullScreen: Bool, minimized: Bool, modal: Bool) -> Self? {
        if fullScreen { return .fullScreen }
        if minimized { return .minimized }
        return modal ? .protectedWindow : nil
    }
}

/// AX capabilities are per attribute. A fixed-size window can still trade
/// places with a window of the same size.
public struct WindowAdjustment: Sendable {
    public let original: ScreenRect
    public let destination: ScreenRect
    public let moves: Bool
    public let resizes: Bool

    public init(original: ScreenRect, destination: ScreenRect, tolerance: Double = 1) {
        self.original = original
        self.destination = destination
        moves = abs(original.x - destination.x) > tolerance || abs(original.y - destination.y) > tolerance
        resizes = abs(original.width - destination.width) > tolerance || abs(original.height - destination.height) > tolerance
    }

    public func restriction(canMove: Bool, canResize: Bool) -> WindowIssue? {
        if moves && !canMove { return .protectedWindow }
        if resizes && !canResize { return .fixedSize }
        return nil
    }

    /// Even an accepted write with no readback needs a recovery point.
    public func changed(readback: ScreenRect?, acceptedWrite: Bool) -> Bool {
        readback.map { $0 != original } ?? acceptedWrite
    }
}
