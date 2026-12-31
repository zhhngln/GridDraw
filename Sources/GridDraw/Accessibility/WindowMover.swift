import AppKit
import ApplicationServices
import CoreGraphics
import Darwin
import Foundation
import GridDrawCore
import os

@MainActor
final class WindowMover {
    private static let log = Logger(subsystem: "app.griddraw.GridDraw", category: "WindowMover")
    struct Request {
        let pid: pid_t
        let window: AXUIElement
        let destination: ScreenRect
        var expected: ScreenRect? = nil
    }

    struct Result {
        var changes: [WindowSnapshot] = []
        var issue: WindowIssue?
        var closed = 0
    }

    // Resolve lazily. Systems without this private bridge can still match
    // unique frames and verify retained AX references for Undo.
    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow: GetWindow? = {
        guard let defaultHandle = UnsafeMutableRawPointer(bitPattern: -2), // Darwin RTLD_DEFAULT
              let symbol = dlsym(defaultHandle, "_AXUIElementGetWindow") else {
            return nil
        }
        return unsafeBitCast(symbol, to: GetWindow.self)
    }()

    private struct Reference {
        let window: AXUIElement
        var retryFrame: ScreenRect?
    }

    private var references: [UUID: Reference] = [:]

    static func windowNumber(of window: AXUIElement) -> CGWindowID? {
        var number: CGWindowID = 0
        guard let getWindow, getWindow(window, &number) == .success, number != 0 else { return nil }
        return number
    }

    private static func issue(for error: AXError) -> WindowIssue {
        switch error {
        case .apiDisabled: return .permission
        case .cannotComplete: return .unresponsive
        case .invalidUIElement: return .changed
        default: return .changed
        }
    }

    private static func status(for error: AXError) -> AXCallStatus {
        switch error {
        case .success: return .success
        case .failure: return .failure
        case .illegalArgument: return .illegalArgument
        case .invalidUIElement: return .invalidUIElement
        case .cannotComplete: return .cannotComplete
        case .attributeUnsupported: return .attributeUnsupported
        case .actionUnsupported: return .actionUnsupported
        case .notImplemented: return .notImplemented
        case .apiDisabled: return .apiDisabled
        case .noValue: return .noValue
        default: return .other
        }
    }

    private static func attribute(_ key: CFString, of element: AXUIElement) throws -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, key, &value)
        switch error {
        case .success: return value
        case .attributeUnsupported, .noValue, .notImplemented: return nil
        default: throw issue(for: error)
        }
    }

    /// Optional metadata. Qt, SDL, and emulator windows often return a
    /// non-fatal error for attributes they do not implement.
    private static func optionalAttribute(_ key: CFString, of element: AXUIElement) throws -> CFTypeRef? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, key, &value)
        switch WindowCompatibility.optionalProbe(status(for: error)) {
        case .present: return value
        case .absent: return nil
        case .abort(let issue): throw issue
        }
    }

    private static func bounded(_ element: AXUIElement) -> AXUIElement {
        // Scope the timeout to this element, never the system-wide AX object.
        _ = AXUIElementSetMessagingTimeout(element, 0.25)
        return element
    }

    private static func windows(of app: AXUIElement) throws -> [AXUIElement] {
        let value = try attribute(kAXWindowsAttribute as CFString, of: app)
        return (value as? [AXUIElement] ?? []).map { bounded($0) }
    }

    static func frontWindow(pid: pid_t) throws -> AXUIElement {
        let app = bounded(AXUIElementCreateApplication(pid))
        for key in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let value = try optionalAttribute(key as CFString, of: app), CFGetTypeID(value) == AXUIElementGetTypeID() {
                return bounded(value as! AXUIElement)
            }
        }
        let candidates = try windows(of: app)
        // Pre-v2.4 used the first window when focus was unavailable. Emulators
        // often expose several viewports and no focused-window attribute.
        guard let first = candidates.first else { throw WindowIssue.noWindow }
        return first
    }

    static func currentFrame(of window: AXUIElement) throws -> ScreenRect {
        let positionValue = try frameAttribute(kAXPositionAttribute as CFString, of: window)
        let sizeValue = try frameAttribute(kAXSizeAttribute as CFString, of: window)
        guard CFGetTypeID(positionValue) == AXValueGetTypeID(),
              CFGetTypeID(sizeValue) == AXValueGetTypeID() else { throw WindowIssue.changed }
        var position = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(positionValue as! AXValue, .cgPoint, &position),
              AXValueGetValue(sizeValue as! AXValue, .cgSize, &size) else { throw WindowIssue.changed }
        let frame = ScreenRect(x: position.x, y: position.y, width: size.width, height: size.height)
        guard frame.isUsable else { throw WindowIssue.changed }
        return frame
    }

    private static func frameAttribute(_ key: CFString, of window: AXUIElement) throws -> CFTypeRef {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(window, key, &value)
        guard error == .success, let value else {
            throw WindowCompatibility.frameReadIssue(status(for: error))
        }
        return value
    }

    /// Qt and SDL windows can publish the new AX frame one turn after the write.
    private static func readFrame(of window: AXUIElement) throws -> ScreenRect {
        var lastError: Error = WindowIssue.changed
        for attempt in 0..<4 {
            do { return try currentFrame(of: window) }
            catch {
                lastError = error
                if attempt < 3 { Thread.sleep(forTimeInterval: 0.05) }
            }
        }
        throw lastError
    }

    static func resolve(_ source: OccupiedCells.Window) throws -> AXUIElement {
        guard let owner = NSRunningApplication(processIdentifier: source.pid), !owner.isTerminated,
              !owner.isHidden, owner.bundleIdentifier == source.bundleID else { throw WindowIssue.appUnavailable }
        let app = bounded(AXUIElementCreateApplication(source.pid))
        var matches: [AXUIElement] = []
        for candidate in try windows(of: app) {
            if let number = windowNumber(of: candidate) {
                if number == source.windowNumber { return candidate }
                continue // Never substitute a known different ID, even at identical bounds.
            }
            if try currentFrame(of: candidate).matches(source.bounds) { matches.append(candidate) }
        }
        guard matches.count == 1, let match = matches.first else { throw WindowIssue.changed }
        return match
    }

    /// Resolve all siblings against the original snapshot before any write.
    /// A locked or closed window shouldn't block unrelated workspace slots.
    func applyWorkspace(_ plan: WorkspacePlan, on display: DisplayArea) -> (result: Result, applied: Int) {
        var requests: [Request] = []
        var result = Result()
        for placement in plan.placements {
            let source = placement.window
            do {
                let window = try Self.resolve(source)
                guard !requests.contains(where: { CFEqual($0.window, window) }) else { throw WindowIssue.changed }
                requests.append(Request(pid: source.pid, window: window, destination: placement.destination,
                                        expected: source.bounds))
            } catch {
                let issue = error as? WindowIssue ?? .changed
                if issue == .permission { return (Result(issue: issue), 0) }
                if result.issue == nil { result.issue = issue }
            }
        }

        var applied = 0
        for request in requests {
            guard ScreenLookup.areas().contains(display) else {
                result.issue = .displayUnavailable
                break
            }
            let step = apply([request])
            result.changes += step.changes
            if step.issue == .permission {
                result.issue = .permission
                break
            }
            if step.issue == nil { applied += 1 }
            if result.issue == nil { result.issue = step.issue }
        }
        return (result, applied)
    }

    private static func checkWindow(_ window: AXUIElement) throws {
        func flag(_ key: CFString) throws -> Bool {
            (try optionalAttribute(key, of: window) as? NSNumber)?.boolValue == true
        }
        let fullScreen = try flag("AXFullScreen" as CFString)
        let minimized = try flag(kAXMinimizedAttribute as CFString)
        // Do not reject modal or dialog metadata before the write. Pre-v2.4
        // moved BlueStacks Air without that preflight, and some emulator
        // windows advertise AXModal or a dialog subrole even though they move.
        if let issue = WindowIssue.restriction(fullScreen: fullScreen, minimized: minimized, modal: false) {
            throw issue
        }
    }

    private static func isModal(_ window: AXUIElement) -> Bool {
        let role = (try? optionalAttribute(kAXRoleAttribute as CFString, of: window)) as? String
        let subrole = (try? optionalAttribute(kAXSubroleAttribute as CFString, of: window)) as? String
        let modal = ((try? optionalAttribute(kAXModalAttribute as CFString, of: window)) as? NSNumber)?.boolValue == true
        return WindowCompatibility.isModal(role: role, subrole: subrole, modalFlag: modal)
    }

    private static func locked(_ reason: String) -> WindowIssue {
        log.error("window locked: \(reason, privacy: .public)")
        return .protectedWindow
    }

    func release(_ record: SnapUndoRecord) {
        for snapshot in record.windows {
            if let key = snapshot.referenceID { references.removeValue(forKey: key) }
        }
    }

    /// A terminated process or invalid original AX object is conclusive.
    /// A failed enumeration, ambiguous identity or missing display is retryable.
    private func isClosed(_ snapshot: WindowSnapshot) throws -> Bool {
        guard let key = snapshot.referenceID, let reference = references[key] else { throw WindowIssue.changed }
        guard NSRunningApplication(processIdentifier: snapshot.pid) != nil else { return true }
        var role: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(reference.window, kAXRoleAttribute as CFString, &role)
        if status == .invalidUIElement { return true }
        guard status == .success else { throw Self.issue(for: status) }
        return false
    }

    func restore(_ record: SnapUndoRecord) -> Result {
        let displays = ScreenLookup.areas()
        var requests: [Request] = []
        var keys: [UUID] = []
        do {
            let targets = try record.restorationTargets(on: displays, isClosed: isClosed)
            for (snapshot, destination) in targets {
                guard let key = snapshot.referenceID, let reference = references[key] else { throw WindowIssue.changed }
                let window = reference.window
                let app = Self.bounded(AXUIElementCreateApplication(snapshot.pid))
                guard try Self.windows(of: app).contains(where: { CFEqual($0, window) }) else { throw WindowIssue.changed }
                var title: String?
                if snapshot.title != nil {
                    title = try Self.attribute(kAXTitleAttribute as CFString, of: window) as? String
                }
                guard try snapshot.accepts(number: Self.windowNumber(of: window), current: Self.currentFrame(of: window),
                                           currentTitle: title, destination: destination,
                                           retryFrame: reference.retryFrame, displays: displays) else {
                    throw WindowIssue.changed
                }
                requests.append(Request(pid: snapshot.pid, window: window, destination: destination))
                keys.append(key)
            }
        } catch {
            return Result(issue: error as? WindowIssue ?? .changed)
        }

        var result = apply(requests, restoring: true)
        result.closed = record.windows.count - requests.count
        if result.issue != nil && result.issue != .permission {
            for (key, request) in zip(keys, requests) {
                if let frame = try? Self.currentFrame(of: request.window) { references[key]?.retryFrame = frame }
            }
        }
        return result
    }

    private struct Prepared {
        let request: Request
        let adjustment: WindowAdjustment
        let display: DisplayArea
        let number: CGWindowID?
    }

    /// Preflight the entire gesture before the first write. AX doesn't offer
    /// an atomic transaction across processes, so verify each actual result.
    func apply(_ requests: [Request], restoring: Bool = false) -> Result {
        let displays = ScreenLookup.areas()
        let tolerance = restoring ? 0.5 : 1.0
        var prepared: [Prepared] = []
        do {
            for request in requests {
                let window = request.window
                try Self.checkWindow(window)
                let original = try Self.currentFrame(of: window)
                guard request.expected?.matches(original) != false,
                      !prepared.contains(where: { CFEqual($0.request.window, window) }) else { throw WindowIssue.changed }
                guard let display = DisplayArea.bestMatch(for: original, in: displays),
                      DisplayArea.bestMatch(for: request.destination, in: displays) != nil else {
                    throw WindowIssue.displayUnavailable
                }
                let change = WindowAdjustment(original: original, destination: request.destination, tolerance: tolerance)
                guard change.moves || change.resizes else { continue }
                // Settable flags are unreliable on Qt, Electron, and emulator windows.
                // Attempt the write and judge the window by the frame that comes back.
                guard WindowCompatibility.shouldAttemptWrite(settableProbe: nil) else { continue }
                prepared.append(Prepared(request: request, adjustment: change, display: display,
                                         number: Self.windowNumber(of: window)))
            }
        } catch {
            return Result(issue: error as? WindowIssue ?? .changed)
        }

        var result = Result()
        for item in prepared {
            let window = item.request.window
            let change = item.adjustment
            let write = Self.setFrame(change, on: window)
            var actual: ScreenRect?
            do {
                actual = try Self.readFrame(of: window)
            } catch {
                result.issue = error as? WindowIssue ?? .changed
            }
            if write.issue == .permission {
                result.issue = .permission
            } else if result.issue == nil {
                let outcome = WindowCompatibility.writeOutcome(
                    change: change, readback: actual, writeFailed: !write.accepted, tolerance: tolerance,
                    modal: Self.isModal(window)
                )
                if outcome == .protectedWindow {
                    result.issue = Self.locked("modal window did not move; writeAccepted=\(write.accepted)")
                } else {
                    result.issue = outcome
                }
            }
            if !restoring, change.changed(readback: actual, acceptedWrite: write.accepted) {
                let key = UUID()
                references[key] = Reference(window: window)
                // Only the no-ID path uses AXTitle, and only in memory.
                var title: String?
                if item.number == nil {
                    title = try? Self.attribute(kAXTitleAttribute as CFString, of: window) as? String
                }
                let movedDisplay = actual.flatMap { DisplayArea.bestMatch(for: $0, in: displays) }
                result.changes.append(WindowSnapshot(pid: item.request.pid, windowNumber: item.number,
                                                     frame: change.original, movedFrame: actual, title: title,
                                                     referenceID: key, display: item.display, movedDisplay: movedDisplay))
            }
            if result.issue != nil { break }
        }
        return result
    }

    /// Always write size, position, then size, matching the pre-v2.4 snap path.
    /// Stop immediately on a permission or transport error.
    private static func setFrame(_ change: WindowAdjustment, on window: AXUIElement) -> (accepted: Bool, issue: WindowIssue?) {
        let rect = change.destination
        var position = CGPoint(x: rect.x, y: rect.y)
        var size = CGSize(width: rect.width, height: rect.height)
        guard let positionValue = AXValueCreate(.cgPoint, &position),
              let sizeValue = AXValueCreate(.cgSize, &size) else { return (false, .changed) }
        var accepted = false
        var failure: WindowIssue?
        var stopped = false
        func write(_ key: CFString, _ value: AXValue) {
            guard !stopped else { return }
            let error = AXUIElementSetAttributeValue(window, key, value)
            if error == .success {
                accepted = true
                return
            }
            // A failed size write must not skip the position write, and the reverse.
            if !WindowCompatibility.shouldContinueWriting(after: status(for: error)) {
                failure = issue(for: error)
                stopped = true
            } else if error != .illegalArgument {
                failure = failure ?? issue(for: error)
            }
        }
        // Match the pre-v2.4 sequence. Some Qt and emulator windows accept a
        // position write only as part of size–position–size, even when the
        // size itself is unchanged.
        write(kAXSizeAttribute as CFString, sizeValue)
        write(kAXPositionAttribute as CFString, positionValue)
        write(kAXSizeAttribute as CFString, sizeValue)
        return (accepted, failure)
    }
}
