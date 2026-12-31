import AppKit
import SwiftUI

@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private var poll: Timer?
    private weak var state: AppState?

    func show(state: AppState) {
        if let window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }

        self.state = state
        refreshStatus()
        let content = OnboardingView(state: state) { [weak self] in
            state.preferences.completeOnboarding()
            self?.close()
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: content))
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = "Welcome to GridDraw"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)

        let timer = Timer(timeInterval: 1, target: self, selector: #selector(pollStatus(_:)), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        poll = timer
    }

    @objc private func pollStatus(_ timer: Timer) {
        refreshStatus()
    }

    private func refreshStatus() {
        state?.refreshAccessibility()
        state?.refreshLoginStatus()
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        poll?.invalidate()
        poll = nil
        window = nil
        state = nil
    }
}
