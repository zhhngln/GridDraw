import AppKit
@preconcurrency import ApplicationServices
import Foundation
import GridDrawCore

@MainActor
enum AccessibilityPermission {
    static func check(_ previous: AccessibilityStatus, previouslyGranted: Bool,
                      denied: Bool = false) -> AccessibilityStatus {
        let trusted = AXIsProcessTrusted()
        var probe = AccessibilityStatus.Probe.inconclusive
        if denied {
            probe = .denied
        } else if trusted {
            // Test access independently of the target app. A single hung app
            // or missing focused window must never trigger a stale-grant warning.
            var value: CFTypeRef?
            let result = AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(),
                                                       kAXFocusedApplicationAttribute as CFString, &value)
            switch result {
            case .success: probe = .succeeded
            case .apiDisabled: probe = .denied
            default: break
            }
        }
        return previous.checked(trusted: trusted, previouslyGranted: previouslyGranted, probe: probe)
    }

    static func prompt() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        if let url {
            NSWorkspace.shared.open(url)
        }
    }
}
