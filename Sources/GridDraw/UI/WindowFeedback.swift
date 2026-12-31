import AppKit
import SwiftUI
import GridDrawCore

extension WindowIssue {
    var guidance: String {
        switch self {
        case .permission: return "Check GridDraw’s Accessibility access in Settings."
        case .noWindow: return "Open or focus a window, then try again."
        case .unresponsive: return "The app isn’t responding. Wait a moment and try again."
        case .protectedWindow: return "This window is locked. Close any dialogs or choose a regular window."
        case .fixedSize: return "This window has a fixed size. Choose a resizable window."
        case .fullScreen: return "Exit full screen before arranging this window."
        case .minimized: return "Restore the window from the Dock first."
        case .changed: return "The original window couldn’t be verified. Check the window and try again."
        case .constrained: return "The app couldn’t fit that area. Try a larger selection."
        case .displayUnavailable: return "Reconnect the original display or save a new layout."
        case .appUnavailable: return "Open the app and show its window first."
        case .ambiguousApp: return "Multiple copies are open. Focus the one to arrange."
        case .invalidRule: return "The saved area no longer fits. Save a new layout with Shift on release."
        }
    }
}

@MainActor
struct AccessibilityRecovery: View {
    @ObservedObject var state: AppState
    let openSettings: () -> Void

    private var title: String {
        switch state.accessibility {
        case .required: return "Accessibility required"
        case .revoked: return "Accessibility access was lost"
        case .stale: return "Refresh Accessibility access"
        case .ready: return "Accessibility enabled"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: "accessibility")
                .font(.headline)
            Text("Turn on GridDraw in Privacy & Security → Accessibility. If it’s missing, use + to add GridDraw.app from Applications.")
            if state.accessibility != .required || state.preferences.hasCompletedOnboarding {
                Text("If it’s already on after an update, remove the old entry with −, add this copy again, then quit and reopen GridDraw.")
            }
            HStack(spacing: 10) {
                Button("Open Accessibility Settings", action: openSettings)
                    .buttonStyle(.borderedProminent)
                Button("Recheck") { state.recheckAccessibility() }
            }
            .controlSize(.small)
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// One click-through panel. Replace the previous message without activating
/// GridDraw, stealing keyboard focus or queuing a series of animations.
@MainActor
final class FeedbackHUD {
    private let panel: NSPanel
    private var dismissal: Task<Void, Never>?

    init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.animationBehavior = .none
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    }

    func show(_ message: String, warning: Bool, screen: NSScreen?) {
        guard let frame = (screen ?? ScreenLookup.screenContainingCursor())?.visibleFrame else { return }
        dismissal?.cancel()
        let content = HStack(spacing: 9) {
            Image(systemName: warning ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(warning ? Theme.text : Theme.muted)
            Text(message).font(.callout.weight(.medium)).foregroundStyle(Theme.text)
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 10)
        .frame(maxWidth: max(1, min(440, frame.width - 24)))
        .fixedSize(horizontal: false, vertical: true)
        .background(Theme.card.opacity(0.96), in: RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.white.opacity(0.16)))
        let host = NSHostingView(rootView: content)
        panel.contentView = host
        let size = host.fittingSize
        panel.setFrame(NSRect(x: (frame.midX - size.width / 2).rounded(), y: frame.minY + 32,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
        dismissal = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: warning ? 4_500_000_000 : 1_350_000_000)
            if !Task.isCancelled { self?.hide() }
        }
    }

    func hide() {
        dismissal?.cancel()
        dismissal = nil
        panel.orderOut(nil)
    }
}
