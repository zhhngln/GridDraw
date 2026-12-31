/// Compatibility rules for windows whose Accessibility metadata is incomplete
/// or inaccurate, including Qt, SDL, Electron, and emulator windows.
public enum AXCallStatus: String, Equatable, Sendable {
    case success
    case failure
    case illegalArgument
    case invalidUIElement
    case cannotComplete
    case attributeUnsupported
    case actionUnsupported
    case notImplemented
    case apiDisabled
    case noValue
    case other
}

public enum OptionalAXProbe: Equatable, Sendable {
    case present
    case absent
    case abort(WindowIssue)
}

public enum WindowCompatibility {
    /// Optional window metadata. Non-fatal Accessibility errors mean the
    /// attribute is absent, not that the window is locked.
    public static func optionalProbe(_ status: AXCallStatus) -> OptionalAXProbe {
        switch status {
        case .success: return .present
        case .apiDisabled: return .abort(.permission)
        case .cannotComplete: return .abort(.unresponsive)
        case .invalidUIElement: return .abort(.changed)
        case .failure, .illegalArgument, .actionUnsupported, .attributeUnsupported,
             .noValue, .notImplemented, .other:
            return .absent
        }
    }

    /// A missing or custom subrole is a regular window. Only known dialog
    /// roles and subroles are treated as modal.
    public static func isModal(role: String?, subrole: String?, modalFlag: Bool) -> Bool {
        if modalFlag { return true }
        if role == "AXSheet" { return true }
        return subrole == "AXDialog" || subrole == "AXSystemDialog"
    }

    /// Settable flags are advisory. A false or failed probe must not block
    /// the actual position or size write.
    public static func shouldAttemptWrite(settableProbe: Bool?) -> Bool {
        _ = settableProbe
        return true
    }

    /// Keep writing the other attribute unless the process is unavailable.
    public static func shouldContinueWriting(after status: AXCallStatus) -> Bool {
        switch status {
        case .apiDisabled, .cannotComplete, .invalidUIElement: return false
        default: return true
        }
    }

    /// Report a lock only for a modal window that refused to move. A regular
    /// or emulator window that does not reach the destination is constrained,
    /// matching the pre-v2.4 snap path that did not use the locked message.
    public static func writeOutcome(
        change: WindowAdjustment,
        readback: ScreenRect?,
        writeFailed: Bool,
        tolerance: Double,
        modal: Bool = false
    ) -> WindowIssue? {
        if let readback, readback.matches(change.destination, tolerance: tolerance) { return nil }
        let unchanged = readback?.matches(change.original, tolerance: tolerance) ?? true
        if modal && unchanged { return .protectedWindow }
        if writeFailed && unchanged && change.resizes && !change.moves { return .fixedSize }
        return .constrained
    }

    /// A required frame read that fails is not evidence that the window is locked.
    public static func frameReadIssue(_ status: AXCallStatus) -> WindowIssue {
        switch status {
        case .apiDisabled: return .permission
        case .cannotComplete: return .unresponsive
        case .invalidUIElement: return .changed
        default: return .changed
        }
    }
}
