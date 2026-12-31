import AppKit
import SwiftUI
import ServiceManagement
import GridDrawCore

@MainActor
struct OnboardingView: View {
    @ObservedObject var state: AppState
    let finish: () -> Void

    private enum Page: Int, CaseIterable {
        case welcome, permission, setup
    }
    @State private var page = Page.welcome

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                ForEach(Page.allCases, id: \.rawValue) { step in
                    Capsule()
                        .fill(step == page ? Theme.text : Theme.border)
                        .frame(width: step == page ? 22 : 6, height: 6)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Step \(page.rawValue + 1) of 3")
            .padding(.top, 10)

            Group {
                switch page {
                case .welcome: welcome
                case .permission: permission
                case .setup: setup
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 40)
            .multilineTextAlignment(.center)

            Divider()
            HStack(spacing: 12) {
                if page != .welcome {
                    Button("Back") { page = page == .setup ? .permission : .welcome }
                }
                Spacer()
                switch page {
                case .welcome:
                    Button("Get Started") { page = .permission }
                        .keyboardShortcut(.defaultAction)
                case .permission:
                    Button(state.hasAccessibility ? "Continue" : "Set Up Later") { page = .setup }
                        .keyboardShortcut(.defaultAction)
                case .setup:
                    Button("Start Using GridDraw", action: finish)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
            .padding(20)
        }
        .frame(width: 540, height: 418)
        .background(Theme.canvas)
        .preferredColorScheme(.dark)
        .tint(Theme.muted)
    }

    private var welcome: some View {
        VStack(spacing: 16) {
            Text("Welcome to GridDraw").font(.largeTitle.bold())
            SnapDemo()
            Text("Press **\(state.drawHotkey.displayString)**, drag across the grid, then release to snap.")
            Label("GridDraw lives in the menu bar.", systemImage: "menubar.rectangle")
                .foregroundStyle(.secondary)
        }
    }

    private var permission: some View {
        VStack(spacing: 16) {
            Image(systemName: "accessibility")
                .font(.system(size: 46)).foregroundStyle(Theme.text)
            Text("Allow window control").font(.title.bold())
            Text("GridDraw uses Accessibility to move and resize windows.")
                .foregroundStyle(.secondary)
                .lineSpacing(3)
            if state.hasAccessibility {
                Label("Accessibility granted", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.text).font(.headline)
            } else {
                AccessibilityRecovery(state: state, openSettings: state.requestAccessibility)
                    .multilineTextAlignment(.leading)
            }
        }
    }

    private var setup: some View {
        VStack(spacing: 14) {
            Text("Make it yours").font(.title.bold())
            LaunchAtLoginRow(state: state, showApprovalLink: false)
            VStack(spacing: 9) {
                shortcut(state.drawHotkey.displayString, "Open Grid Overlay")
                shortcut("1–6", "Switch Grid Density")
                shortcut(HotkeyChord.undoDefault.displayString, "Undo Last Snap")
                shortcut("Esc", "Cancel Drag or Close Overlay")
            }
            .padding(14)
            .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
            Text(state.hasAccessibility
                 ? "Customize your grid and hotkeys in Settings."
                 : "You can grant Accessibility access from the menu bar later.")
                .foregroundStyle(.secondary)
        }
    }

    private func shortcut(_ keys: String, _ title: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text(keys).font(.system(.body, design: .rounded, weight: .semibold))
        }
    }
}

@MainActor
struct LaunchAtLoginRow: View {
    @ObservedObject var state: AppState
    var showApprovalLink = true

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            LabeledContent("Launch at Login") {
                Toggle("Launch at Login", isOn: Binding(
                    get: { state.loginStatus == .enabled },
                    set: { state.setLaunchAtLogin($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                // `.notFound` / `.notRegistered` can appear on a fresh install before the
                // first successful register(). Keep the toggle available so the user can
                // still attempt registration; only lock it when macOS requires approval.
                .disabled(state.loginStatus == .requiresApproval)
            }
            if state.loginStatus == .requiresApproval {
                if showApprovalLink {
                    Button("Approve GridDraw in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                        .buttonStyle(.link)
                } else {
                    Text("Approve GridDraw in System Settings → Login Items.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if let error = state.loginError {
                Text("Couldn’t change login settings. \(error)").font(.caption).lineLimit(2)
                    .help(error)
            } else if state.loginStatus == .notFound {
                Text("Login items aren’t registered yet. Turn this on to try. If it still fails, move GridDraw.app to Applications and reopen it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
