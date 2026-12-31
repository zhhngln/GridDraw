import AppKit
import SwiftUI

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private weak var state: AppState?

    func show(state: AppState, showWelcome: @escaping () -> Void) {
        if window == nil {
            self.state = state
            state.refreshPreview()
            let content = SettingsPane(state: state, showWelcome: showWelcome)
            let window = SettingsWindow(contentViewController: NSHostingController(rootView: content))
            window.title = "GridDraw Settings"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.setContentSize(NSSize(width: 540, height: 640))
            window.center()
            self.window = window
        }

        // Request activation during the click, then let the menu finish resigning key.
        NSApp.activate()
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window else { return }
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            if !NSApp.isActive { window.orderFrontRegardless() }
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        state?.refreshAccessibility()
        state?.refreshLoginStatus()
    }

    func windowDidResignKey(_ notification: Notification) {
        cancelRecording()
    }

    func windowWillClose(_ notification: Notification) {
        cancelRecording()
        window = nil
        state = nil
    }

    private func cancelRecording() {
        if state?.recordingHotkey != nil { state?.recordingHotkey = nil }
    }
}

// A menu-bar-only app may have no File menu to provide the Close command.
private final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}
