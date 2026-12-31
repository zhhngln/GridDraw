import AppKit
import SwiftUI
import GridDrawCore

@MainActor
struct MenuBarView: View {
    let showSettings: @MainActor () -> Void
    @ObservedObject var state: AppState
    @State private var anchor = MenuAnchor.Reference()

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if !state.hasAccessibility {
                AccessibilityRecovery(state: state) { perform(state.requestAccessibility) }
                    .padding(.bottom, 6)
            } else if let error = state.lastError ?? state.hotkeyWarning {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.text)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(8)
            }

            MenuRow(title: "Open Grid Overlay", shortcut: state.drawHotkey.displayString, primary: true) {
                perform(state.openOverlay)
            }
            MenuRow(title: "Apply All App Rules", shortcut: state.applyHotkey.displayString) {
                perform(state.applyAllRules)
            }
            .disabled(state.rules.isEmpty)
            MenuRow(title: "Undo Last Snap", shortcut: HotkeyChord.undoDefault.displayString) {
                perform(state.undoLastSnap)
            }
            .disabled(!state.canUndo)
            if state.undoBlocked {
                MenuRow(title: "Skip This Undo") { state.removeLastUndo() }
                    .help("Forget only the blocked entry. Earlier layouts remain available.")
            }

            if let screen = state.previewScreen {
                let display = ScreenLookup.area(for: screen)
                Divider().padding(.vertical, 4)
                HStack {
                    Text("Grid density").fontWeight(.semibold)
                    Spacer()
                    Text("\(screen.localizedName) · \(state.previewConfig.densityName)")
                        .lineLimit(1).foregroundStyle(Theme.muted)
                }
                .font(.callout)
                .padding(.horizontal, 8)
                GridDensityButtons(config: state.previewConfig, display: display) {
                    state.updateConfig($0, on: display)
                }
                .padding(6)
                Divider().padding(.vertical, 4)
                workspaceRows(on: display)
            }

            Divider().padding(.vertical, 4)
            MenuRow(title: "Settings…") { perform(showSettings) }
                .keyboardShortcut(",", modifiers: .command)
            MenuRow(title: "Quit GridDraw") { NSApp.terminate(nil) }
        }
        .padding(8)
        .frame(width: 336)
        .background(Theme.canvas)
        .background(MenuAnchor(reference: anchor))
        .tint(Theme.muted)
        .onAppear {
            state.refreshAccessibility()
            state.refreshPreview()
        }
    }

    @ViewBuilder
    private func workspaceRows(on display: DisplayArea) -> some View {
        HStack {
            Text("Workspace Layouts").fontWeight(.semibold)
            Spacer()
            Button("Save Current…") { perform { state.saveWorkspace(on: display) } }
                .controlSize(.small)
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        if !state.workspaces.isEmpty {
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(state.workspaces) { layout in
                        MenuRow(title: layout.name, workspace: layout) {
                            perform { state.applyWorkspace(layout, on: display) }
                        }
                        .help("Apply “\(layout.name)”")
                        .contextMenu {
                            Button("Rename…") { perform { state.renameWorkspace(layout) } }
                            Button("Delete…") { perform { state.deleteWorkspace(layout) } }
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: CGFloat(min(4, state.workspaces.count)) * MenuRow.workspaceHeight)
        }
    }

    private func perform(_ action: @MainActor () -> Void) {
        // Hide only the current menu host. Settings or Welcome may already be key.
        anchor.view?.window?.orderOut(nil)
        action()
    }
}

private struct MenuAnchor: NSViewRepresentable {
    final class Reference {
        weak var view: NSView?
    }

    let reference: Reference

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ nsView: NSView, context: Context) {
        reference.view = nsView
    }
}

@MainActor
private struct MenuRow: View {
    static let workspaceHeight: CGFloat = 44
    let title: String
    var shortcut: String? = nil
    var primary = false
    var workspace: WorkspaceLayout? = nil
    let action: @MainActor () -> Void
    @Environment(\.isEnabled) private var enabled
    @State private var hovered = false
    @FocusState private var focused: Bool

    var body: some View {
        Button { action() } label: {
            HStack {
                if let workspace {
                    WorkspaceLayoutLabel(layout: workspace)
                } else {
                    Text(title).fontWeight(primary ? .semibold : .regular).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let shortcut {
                    Text(shortcut)
                        .foregroundStyle(primary ? Theme.canvas : Theme.muted)
                        .fixedSize()
                }
            }
            .foregroundStyle(primary ? Theme.canvas : Theme.text)
            .padding(.horizontal, 10)
            .frame(height: workspace != nil ? Self.workspaceHeight : primary ? 34 : 27)
            .background(background, in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focused($focused)
        .opacity(enabled ? 1 : 0.5)
        .onHover { hovered = $0 }
    }

    private var background: Color {
        if primary { return Theme.text.opacity(hovered || focused ? 0.85 : 1) }
        return (hovered || focused) && enabled ? Theme.border : .clear
    }
}
