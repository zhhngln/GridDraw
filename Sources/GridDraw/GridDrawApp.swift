import AppKit
import SwiftUI

@main
@MainActor
struct GridDrawApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarView(showSettings: appDelegate.showSettings, state: appDelegate.state)
        } label: {
            Image(nsImage: MenuBarIconRenderer.image())
                .renderingMode(.template)
                .accessibilityLabel("GridDraw")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let state = AppState()
    private let guide = OnboardingWindowController()
    private let settings = SettingsWindowController()

    func showSettings() {
        settings.show(state: state) { [weak self] in self?.showWelcome() }
    }

    private func showWelcome() {
        guide.show(state: state)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        state.showRecovery = { [weak self] in self?.showSettings() }
        state.start()
        if state.shouldShowWelcome { showWelcome() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        guide.close()
        state.stop()
    }
}
