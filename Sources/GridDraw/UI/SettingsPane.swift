import AppKit
import SwiftUI
import GridDrawCore

@MainActor
struct SettingsPane: View {
    @ObservedObject var state: AppState
    let showWelcome: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            if !state.hasAccessibility {
                AccessibilityRecovery(state: state, openSettings: state.requestAccessibility)
            }
            TabView {
                general
                    .tabItem { Label("General", systemImage: "slider.horizontal.3") }
                    .onDisappear { state.recordingHotkey = nil }
                about
                    .tabItem { Label("About", systemImage: "info.circle") }
            }
        }
        .padding(12)
        .frame(minWidth: 480, minHeight: 380)
        .background(Theme.canvas)
        .tint(Theme.muted)
    }

    private var general: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    section("Grid") { GridControls(state: state) }
                    section("Workspace Layouts") { workspaces }
                    section("Hotkeys") { hotkeys }
                    section("App Bindings") { bindings }
                    section("Behavior") {
                        LabeledContent("Auto-snap bound apps") {
                            Toggle("Auto-snap bound apps", isOn: Binding(
                                get: { state.autoSnapEnabled }, set: { state.setAutoSnap($0) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                        }
                        .help("Apply an app’s saved layout when it opens or becomes active.")
                        Divider()
                        LaunchAtLoginRow(state: state)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            Divider()
            HStack {
                Button("Show Welcome Guide…", action: showWelcome)
                Spacer()
                if state.hasAccessibility {
                    Label("Accessibility enabled", systemImage: "checkmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Recheck") { state.recheckAccessibility() }
                        .controlSize(.small)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .background(HotkeyCatcher(state: state))
    }

    private var version: String {
        let bundle = Bundle.main
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.7.1"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "17"
        return "GridDraw v\(version) (Build \(build))"
    }

    private var about: some View {
        ScrollView {
            VStack(spacing: 22) {
                VStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage ?? NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath))
                        .resizable()
                        .scaledToFit()
                        .frame(width: 88, height: 88)
                        .accessibilityHidden(true)
                    Text(version).font(.title2.weight(.semibold))
                    Text("Draw a layout, arrange windows together, and save your workspace.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                section("Keyboard Shortcuts") {
                    shortcut("Open Grid Overlay", state.drawHotkey)
                    Divider()
                    shortcut("Apply All App Rules", state.applyHotkey)
                    Divider()
                    shortcut("Undo Last Snap", .undoDefault)
                    Divider()
                    Text("In the grid, use arrows to move and Shift–arrows to resize. Press 1–6 to switch density and Return to snap. Tab opens the app picker. Esc cancels a drag or closes the grid.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                section("Privacy") {
                    Label("Works offline", systemImage: "lock.shield")
                        .font(.body.weight(.medium))
                    Text("GridDraw uses Accessibility to arrange windows. Saved layouts and JSON backups contain grid regions, app identifiers and window numbers. GridDraw never captures window contents or makes external network calls.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: 450)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
    }

    private func shortcut(_ title: String, _ chord: HotkeyChord) -> some View {
        LabeledContent(title) {
            Text(chord.displayString)
                .font(.system(.body, design: .rounded).weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
        }
    }

    private var hotkeys: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let warning = state.hotkeyWarning {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
            hotkeyRow("Open Grid Overlay", chord: state.drawHotkey, action: .draw)
            hotkeyRow("Apply All App Rules", chord: state.applyHotkey, action: .apply)
            shortcut("Undo Last Snap", .undoDefault)
            Text(state.recordingHotkey != nil
                 ? "Press a new shortcut or Esc to cancel."
                 : "Use ⌘, ⌥ or ⌃ with a key, or choose F1–F20.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func hotkeyRow(_ title: String, chord: HotkeyChord, action: AppState.HotkeyAction) -> some View {
        let recording = state.recordingHotkey == action
        return LabeledContent(title) {
            Button {
                state.recordingHotkey = recording ? nil : action
            } label: {
                Text(recording ? "Press keys…" : chord.displayString)
                    .font(.system(.body, design: .rounded).weight(.medium))
                    .frame(minWidth: 76)
            }
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(recording ? Theme.text : .clear, lineWidth: 2))
            .accessibilityLabel("Change shortcut for \(title)")
            .accessibilityValue(recording ? "Recording" : chord.displayString)
        }
    }

    @ViewBuilder
    private var workspaces: some View {
        WorkspaceTransferControls(state: state)
        Divider()
        let screen = state.previewScreen
        let display = screen.map { ScreenLookup.area(for: $0) }
        if let screen, let display {
            HStack {
                Text(screen.localizedName).lineLimit(1)
                Spacer()
                Button("Save Current Layout…") { state.saveWorkspace(on: display) }
            }
            Text("Save visible windows on this display. Apply brings matching windows here and restores the saved grid.")
                .font(.callout)
                .foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        } else {
            Text("Connect a display to save or apply a layout.")
        }
        if !state.workspaces.isEmpty {
            LazyVStack(spacing: 10) {
                ForEach(state.workspaces) { layout in
                    Divider()
                    HStack(spacing: 8) {
                        WorkspaceLayoutLabel(layout: layout).help(layout.name)
                        Spacer(minLength: 0)
                        Button("Apply") {
                            if let display { state.applyWorkspace(layout, on: display) }
                        }
                        .disabled(display == nil)
                        .accessibilityLabel("Apply \(layout.name)")
                        Button("Rename…") { state.renameWorkspace(layout) }
                            .accessibilityLabel("Rename \(layout.name)")
                        Button("Delete…") { state.deleteWorkspace(layout) }
                            .accessibilityLabel("Delete \(layout.name)")
                    }
                    .controlSize(.small)
                }
            }
        }
    }

    @ViewBuilder
    private var bindings: some View {
        if state.rules.isEmpty {
            Text("Hold Shift as you release a selection to save a layout for that app.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ForEach(state.rules) { rule in
                let display = ScreenLookup.screen(for: rule.displayID)
                let fits = display.map { rule.span.fits(state.config(for: $0)) } ?? false
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(rule.displayName).lineLimit(1).help(rule.displayName)
                        Text(display?.localizedName ?? "Display disconnected")
                            .font(.caption).lineLimit(1)
                            .foregroundStyle(fits ? Theme.muted : Theme.text)
                    }
                    Spacer()
                    Text(fits ? "\(rule.span.columnCount) × \(rule.span.rowCount) cells" : "Needs attention")
                        .monospacedDigit()
                        .foregroundStyle(fits ? Theme.muted : Theme.text)
                    Button("Apply") { state.apply(rule) }
                        .accessibilityLabel("Apply layout for \(rule.displayName)")
                    Button("Delete", role: .destructive) { state.deleteRule(rule) }
                        .tint(Theme.text)
                        .accessibilityLabel("Delete layout for \(rule.displayName)")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !fits {
                    Text(display == nil ? WindowIssue.displayUnavailable.guidance : WindowIssue.invalidRule.guidance)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.border, lineWidth: 1))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct HotkeyCatcher: NSViewRepresentable {
    @ObservedObject var state: AppState

    func makeNSView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.state = state
        return view
    }

    func updateNSView(_ nsView: CatcherView, context: Context) {
        nsView.state = state
        DispatchQueue.main.async {
            guard let window = nsView.window else { return }
            if nsView.state?.recordingHotkey != nil {
                if window.firstResponder !== nsView {
                    nsView.previous = window.firstResponder
                    window.makeFirstResponder(nsView)
                }
            } else if window.firstResponder === nsView {
                window.makeFirstResponder(nsView.previous)
                nsView.previous = nil
            }
        }
    }

    final class CatcherView: NSView {
        weak var state: AppState?
        weak var previous: NSResponder?
        override var acceptsFirstResponder: Bool { state?.recordingHotkey != nil }

        override func keyDown(with event: NSEvent) {
            guard let state, state.recordingHotkey != nil else {
                super.keyDown(with: event)
                return
            }
            if event.keyCode == 53 {
                state.recordingHotkey = nil
                return
            }
            let flags = event.modifierFlags
            let chord = HotkeyChord(
                keyCode: UInt32(event.keyCode),
                command: flags.contains(.command),
                option: flags.contains(.option),
                control: flags.contains(.control),
                shift: flags.contains(.shift)
            )
            state.recordHotkey(chord)
        }
    }
}
