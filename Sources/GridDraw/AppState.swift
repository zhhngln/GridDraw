import AppKit
import ApplicationServices
import ServiceManagement
import Combine
import Foundation
import GridDrawCore

@MainActor
final class AppState: ObservableObject {
    @Published private(set) var accessibility = AccessibilityStatus.required
    var hasAccessibility: Bool { accessibility == .ready }
    var showRecovery: (() -> Void)?
    @Published var autoSnapEnabled = false
    @Published var drawHotkey = HotkeyChord.drawDefault
    @Published var applyHotkey = HotkeyChord.applyDefault
    @Published var rules: [AppRule] = []
    @Published private(set) var workspaces: [WorkspaceLayout] = []
    @Published private(set) var previewDisplayID: UInt32 = 0
    @Published private(set) var previewConfig = GridConfig()
    @Published private(set) var lastError: String?
    @Published private(set) var canUndo = false
    @Published private(set) var undoBlocked = false

    enum HotkeyAction: Equatable { case draw, apply }
    @Published private(set) var hotkeyWarning: String?
    @Published var recordingHotkey: HotkeyAction?

    let preferences = AppPreferences()
    @Published private(set) var loginStatus = SMAppService.mainApp.status
    @Published private(set) var loginError: String?

    let ruleStore = AppRuleStore()
    let configStore = GridConfigStore()
    private let workspaceStore = WorkspaceLayoutStore()
    private let mover = WindowMover()
    private lazy var hud = FeedbackHUD()
    private var pendingAutoSnaps: [pid_t: Task<Void, Never>] = [:]
    private var ignoreActivation: pid_t?
    private let undoStack = SnapUndoStack()
    private let hotkeys = HotkeyCenter()
    private var overlay: GridOverlayController?
    private var lastExternalApp: NSRunningApplication?
    private var observers: [NSObjectProtocol] = []
    private var displayObserver: NSObjectProtocol?
    private var holdOverlay = false

    init() {
        overlay = GridOverlayController(state: self)
        autoSnapEnabled = preferences.autoSnapEnabled
        drawHotkey = preferences.drawHotkey
        applyHotkey = preferences.applyHotkey
        workspaces = workspaceStore.layouts
        refreshRules()
        refreshPreview()
    }

    func start() {
        refreshAccessibility()
        hotkeys.onPress = { [weak self] action, chord in
            guard let self else { return }
            // Carbon can intercept an existing shortcut before the recorder.
            if self.recordingHotkey != nil {
                self.recordHotkey(chord)
                return
            }
            switch action {
            case .draw: self.openOverlay()
            case .apply: self.applyAllRules()
            case .undo: self.undoLastSnap()
            }
        }
        hotkeyWarning = hotkeys.start(draw: drawHotkey, apply: applyHotkey)
        observeApps()
        displayObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.cancelAutoSnaps()
                if self.overlay?.isVisible == true {
                    self.dismissOverlay(animated: false)
                    self.report("The displays changed. Reopen the grid to continue.", warning: true)
                }
                self.refreshPreview()
                self.refreshRules()
            }
        }
        lastExternalApp = resolvedTargetApp()
        handleLaunchArguments()
    }

    var shouldShowWelcome: Bool {
        !preferences.hasCompletedOnboarding && overlay?.isVisible != true
    }

    func stop() {
        hotkeys.stop()
        cancelAutoSnaps()
        hud.hide()
        if let displayObserver { NotificationCenter.default.removeObserver(displayObserver) }
        for observer in observers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observers.removeAll()
        overlay?.dismiss(animated: false)
    }

    func openOverlay() {
        guard holdOverlay || requireAccessibility() else { return }
        guard let targetApp = resolvedTargetApp(), let bundle = targetApp.bundleIdentifier else {
            report("Open an app with a window, then try again.", warning: true)
            return
        }
        guard let screen = ScreenLookup.screenContainingCursor() else {
            report("No display is available.", warning: true)
            return
        }
        cancelAutoSnaps()
        hud.hide()
        lastExternalApp = targetApp
        ignoreActivation = targetApp.processIdentifier
        let target = OverlayTarget(pid: targetApp.processIdentifier, bundleIdentifier: bundle, name: targetApp.localizedName ?? bundle)
        overlay?.show(target: target, screen: screen, demoSpan: nil, holdOpen: holdOverlay)
    }

    func dismissOverlay(animated: Bool) {
        overlay?.dismiss(animated: animated)
    }

    private func report(_ message: String, warning: Bool = false, screen: NSScreen? = nil) {
        lastError = warning ? message : nil
        if overlay?.isVisible == true {
            overlay?.showIssue(message)
        } else {
            hud.show(message, warning: warning, screen: screen)
        }
    }

    private func record(_ changes: [WindowSnapshot]) {
        guard !changes.isEmpty else { return }
        if let evicted = undoStack.push(SnapUndoRecord(windows: changes)) { mover.release(evicted) }
        undoBlocked = false
        canUndo = true
    }

    private func currentScreen(_ display: DisplayArea) -> NSScreen? {
        guard requireAccessibility() else { return nil }
        guard let screen = ScreenLookup.screen(for: display.id), ScreenLookup.area(for: screen) == display else {
            dismissOverlay(animated: false)
            report("The display changed. Reopen the grid to continue.", warning: true)
            return nil
        }
        return screen
    }

    func commit(selection: GridSpan, target: OverlayTarget, display: DisplayArea, saveRule: Bool) {
        guard let screen = currentScreen(display) else { return }
        let result = place(target, selection: selection, on: screen)
        let savedBundle = saveRule && result.issue == nil ? target.bundleIdentifier : nil
        if let savedBundle {
            ruleStore.save(AppRule(bundleIdentifier: savedBundle, displayName: target.name,
                                   displayID: display.id, span: selection))
            refreshRules()
        }
        let action = result.changes.isEmpty ? "Already in place" : "Placed \(target.name)"
        finishGesture(result, success: savedBundle != nil ? "\(action) · Layout saved" : action, screen: screen)
    }

    private func placementWindow(for target: OverlayTarget) throws -> AXUIElement {
        guard let chosen = target.chosenWindow else { return try WindowMover.frontWindow(pid: target.pid) }
        let match: AXUIElement?
        do {
            match = try WindowMover.resolve(chosen)
        } catch WindowIssue.changed {
            match = nil
        }
        if let match, WindowMover.windowNumber(of: match) == chosen.windowNumber { return match }

        // Another sibling could occupy the clicked window's old bounds.
        // Recheck the CG identity before trusting a frame-only AX match.
        guard let windows = VisibleWindows.scan() else { throw WindowIssue.changed }
        guard let current = windows.first(where: {
            $0.pid == target.pid && $0.windowNumber == chosen.windowNumber
        }) else { return try WindowMover.frontWindow(pid: target.pid) }
        if current.bounds != chosen.bounds { return try WindowMover.resolve(current) }
        guard let match else { throw WindowIssue.changed }
        return match
    }

    private func place(_ target: OverlayTarget, selection: GridSpan, on screen: NSScreen) -> WindowMover.Result {
        guard let app = NSRunningApplication(processIdentifier: target.pid), !app.isTerminated,
              app.bundleIdentifier?.lowercased() == target.bundleIdentifier?.lowercased() else {
            return WindowMover.Result(issue: .appUnavailable)
        }
        let config = config(for: screen)
        guard selection.fits(config) else { return WindowMover.Result(issue: .invalidRule) }
        let rect = GridMath.spanRect(config: config, visibleFrame: screenRect(screen.visibleFrame), span: selection)
        let destination = ScreenCoordinates.appKitToAccessibility(rect, primaryMaxY: ScreenLookup.primaryMaxY())
        do {
            let window = try placementWindow(for: target)
            return mover.apply([WindowMover.Request(pid: target.pid, window: window, destination: destination)])
        } catch {
            return WindowMover.Result(issue: error as? WindowIssue ?? .noWindow)
        }
    }

    func commit(moves: [GhostMove], display: DisplayArea) {
        guard let screen = currentScreen(display), !moves.isEmpty else { return }
        let overlayFrame = screenRect(screen.visibleFrame)
        let primaryMaxY = ScreenLookup.primaryMaxY()
        let result: WindowMover.Result
        do {
            let requests = try moves.map { move -> WindowMover.Request in
                let window = try WindowMover.resolve(move.ghost.window)
                let destination = move.destination(overlayFrame: overlayFrame, primaryMaxY: primaryMaxY)
                return WindowMover.Request(pid: move.ghost.window.pid, window: window, destination: destination,
                                           expected: move.ghost.screenRect)
            }
            result = mover.apply(requests)
        } catch {
            result = WindowMover.Result(issue: error as? WindowIssue ?? .changed)
        }
        let count = result.changes.count
        let message = count == 0 ? "Already in place" : count == 1 ? "Arranged window" : "Arranged \(count) windows"
        finishGesture(result, success: message, screen: screen)
    }

    private func finishGesture(_ result: WindowMover.Result, success: String, screen: NSScreen) {
        record(result.changes)
        if result.issue == .permission {
            recoverAccess()
        } else if let issue = result.issue, result.changes.isEmpty, issue != .changed, issue != .displayUnavailable {
            // Keep the picker accessible for a different app or a larger selection.
            report(issue.guidance, warning: true)
        } else {
            dismissOverlay(animated: true)
            if let issue = result.issue {
                let undo = result.changes.isEmpty ? "" : " Undo is available."
                report(issue.guidance + undo, warning: true, screen: screen)
            } else {
                report(success, screen: screen)
            }
        }
    }

    func applyAllRules() {
        let rules = ruleStore.all()
        guard !rules.isEmpty else {
            report("Save a layout with Shift on release first.", warning: true)
            return
        }
        guard requireAccessibility() else { return }
        cancelAutoSnaps()
        dismissOverlay(animated: false)
        var changes: [WindowSnapshot] = []
        var applied = 0
        var firstError: String?
        for rule in rules {
            let result = applyRule(rule, mode: .batch)
            changes += result.changes
            if let issue = result.issue {
                if issue == .permission {
                    record(changes)
                    recoverAccess()
                    return
                }
                if firstError == nil { firstError = "\(rule.displayName) · \(issue.guidance)" }
            } else {
                applied += 1
            }
        }
        record(changes)
        var summary = "Applied \(applied) of \(rules.count) layouts"
        if let firstError { summary += "\n\(firstError)" }
        report(summary, warning: firstError != nil)
    }

    func apply(_ rule: AppRule) {
        guard requireAccessibility() else { return }
        cancelAutoSnaps()
        let result = applyRule(rule, mode: .individual)
        record(result.changes)
        if result.issue == .permission {
            recoverAccess()
            return
        }
        if let issue = result.issue {
            report("\(rule.displayName) · \(issue.guidance)", warning: true)
        } else {
            let message = result.changes.isEmpty ? "\(rule.displayName) is already in place" : "Placed \(rule.displayName)"
            report(message, screen: ScreenLookup.screen(for: rule.displayID))
        }
    }

    private enum RuleMode { case individual, batch, automatic(pid_t) }

    private func applyRule(_ rule: AppRule, mode: RuleMode) -> WindowMover.Result {
        guard let screen = ScreenLookup.screen(for: rule.displayID) else {
            return WindowMover.Result(issue: .displayUnavailable)
        }
        guard rule.span.fits(config(for: screen)) else { return WindowMover.Result(issue: .invalidRule) }
        let eligible = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated && !$0.isHidden
                && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
                && $0.bundleIdentifier?.lowercased() == rule.id
        }
        var activated: pid_t?
        if case .automatic(let pid) = mode { activated = pid }
        let selection = RuleTarget.select(eligible: eligible.map(\.processIdentifier), activated: activated,
                                          frontmost: NSWorkspace.shared.frontmostApplication?.processIdentifier)
        switch selection {
        case .unavailable: return WindowMover.Result(issue: .appUnavailable)
        case .ambiguous: return WindowMover.Result(issue: .ambiguousApp)
        case .process(let pid):
            let target = OverlayTarget(pid: pid, bundleIdentifier: rule.bundleIdentifier, name: rule.displayName)
            let result = place(target, selection: rule.span, on: screen)
            if case .individual = mode, result.issue == nil {
                ignoreActivation = pid
                NSRunningApplication(processIdentifier: pid)?.activate()
            }
            return result
        }
    }

    func deleteRule(_ rule: AppRule) {
        ruleStore.delete(bundleIdentifier: rule.bundleIdentifier)
        refreshRules()
    }

    func saveWorkspace(on display: DisplayArea) {
        guard let screen = currentScreen(display) else { return }
        guard let windows = VisibleWindows.scan(),
              var layout = WorkspacePlanner.capture(name: "", config: config(for: screen),
                                                    on: display, windows: windows) else {
            report("Show a window on this display before saving a layout.", warning: true, screen: screen)
            return
        }
        // Capture before the naming dialog can change focus or window order.
        dismissOverlay(animated: false)
        guard let name = WorkspaceDialogs.name(for: layout, savingOn: screen.localizedName) else { return }
        layout.name = name
        guard let saved = workspaceStore.save(layout) else {
            report("Couldn’t save the layout. Try again.", warning: true)
            return
        }
        workspaces = workspaceStore.layouts
        report("Saved “\(saved.name)”", screen: screen)
    }

    func renameWorkspace(_ layout: WorkspaceLayout) {
        guard let name = WorkspaceDialogs.name(for: layout),
              let updated = workspaceStore.rename(id: layout.id, to: name) else { return }
        workspaces = workspaceStore.layouts
        report("Renamed layout to “\(updated.name)”")
    }

    func deleteWorkspace(_ layout: WorkspaceLayout) {
        guard WorkspaceDialogs.confirmDeletion(of: layout), workspaceStore.delete(id: layout.id) else { return }
        workspaces = workspaceStore.layouts
        report("Deleted “\(layout.name)”")
    }

    func importWorkspaces(_ archive: WorkspaceLayoutArchive) throws -> WorkspaceLayoutArchive.Merge {
        let result = try workspaceStore.importLayouts(archive)
        if result.addedCount > 0 { workspaces = workspaceStore.layouts }
        return result
    }

    func applyWorkspace(_ layout: WorkspaceLayout, on display: DisplayArea) {
        guard let screen = currentScreen(display) else { return }
        cancelAutoSnaps()
        dismissOverlay(animated: false)
        guard let windows = VisibleWindows.scan(),
              let plan = WorkspacePlanner.plan(layout, on: display, windows: windows) else {
            report("Couldn’t read the current layout. Try again.", warning: true, screen: screen)
            return
        }
        guard !plan.placements.isEmpty else {
            report("No matching windows for “\(layout.name)”. Open the apps and try again.",
                   warning: true, screen: screen)
            return
        }
        // Returning from the menu or Settings shouldn't immediately replace
        // a manual placement with that app's automatic binding.
        if NSApp.isActive, let pid = lastExternalApp?.processIdentifier,
           plan.placements.contains(where: { $0.window.pid == pid }) {
            ignoreActivation = pid
        }
        let (result, applied) = mover.applyWorkspace(plan, on: display)
        record(result.changes)
        if result.issue == .permission {
            recoverAccess()
            return
        }
        if applied > 0 || !result.changes.isEmpty {
            updateConfig(plan.config, on: display)
        }
        var summary = "\(layout.name) · \(applied) of \(layout.slots.count) placed"
        if plan.config != layout.config, applied > 0 {
            summary += " · Fitted to \(plan.config.densityName)"
        }
        if let issue = result.issue {
            summary += "\n\(issue.guidance)"
        } else if !plan.unmatched.isEmpty {
            let count = plan.unmatched.count
            summary += count == 1 ? "\nSkipped 1 unavailable window." : "\nSkipped \(count) unavailable windows."
        }
        report(summary, warning: applied < layout.slots.count, screen: screen)
    }

    func config(for screen: NSScreen) -> GridConfig {
        let stored = configStore.config(for: ScreenLookup.displayID(for: screen))
        return GridLimits.clamp(stored, visibleFrame: screenRect(screen.visibleFrame))
    }

    var previewScreen: NSScreen? {
        ScreenLookup.screen(for: previewDisplayID)
    }

    func columnLimit() -> Int {
        guard let screen = previewScreen else { return GridLimits.maximumColumns }
        return GridLimits.maximumColumns(visibleWidth: screen.visibleFrame.width,
                                         margin: previewConfig.margin, gap: previewConfig.gap)
    }

    func rowLimit() -> Int {
        guard let screen = previewScreen else { return GridLimits.maximumRows }
        return GridLimits.maximumRows(visibleHeight: screen.visibleFrame.height,
                                      margin: previewConfig.margin, gap: previewConfig.gap)
    }

    func undoLastSnap() {
        guard let record = undoStack.peek() else {
            report("Nothing to undo.")
            return
        }
        guard requireAccessibility() else { return }
        cancelAutoSnaps()
        dismissOverlay(animated: false)
        let result = mover.restore(record)
        if let issue = result.issue {
            if issue == .permission {
                recoverAccess()
                return
            }
            undoBlocked = true
            let reason = issue == .displayUnavailable ? "Reconnect the original display." : issue.guidance
            report("\(reason) Retry Undo or skip this entry in the menu.", warning: true)
            return
        }
        removeLastUndo()
        let count = record.windows.count - result.closed
        let restored = count == 1 ? "Restored window" : "Restored \(count) windows"
        if count == 0 {
            report("The original window is gone. Skipped this Undo.", warning: true)
        } else if result.closed > 0 {
            report("\(restored) · Skipped \(result.closed) closed", warning: true)
        } else {
            report(restored)
        }
    }

    func removeLastUndo() {
        if let record = undoStack.pop() { mover.release(record) }
        canUndo = undoStack.canUndo
        undoBlocked = false
        lastError = nil
    }

    func updatePreviewConfig(_ config: GridConfig) {
        guard let screen = previewScreen else { return }
        updateConfig(config, on: ScreenLookup.area(for: screen))
    }

    func updateConfig(_ config: GridConfig, on display: DisplayArea) {
        guard let screen = ScreenLookup.screen(for: display.id), ScreenLookup.area(for: screen) == display else { return }
        let clamped = GridLimits.clamp(config, visibleFrame: display.bounds)
        guard clamped != configStore.config(for: display.id) else { return }
        configStore.set(clamped, for: display.id)
        selectDisplay(screen)
        // A visible overlay owns a geometry snapshot for its entire gesture.
        overlay?.configurationChanged(for: display.id)
    }

    private func screenRect(_ rect: NSRect) -> ScreenRect {
        ScreenRect(x: rect.origin.x, y: rect.origin.y, width: rect.width, height: rect.height)
    }

    func setAutoSnap(_ enabled: Bool) {
        autoSnapEnabled = enabled
        preferences.autoSnapEnabled = enabled
        if !enabled { cancelAutoSnaps() }
    }

    func refreshAccessibility() {
        // Keep a real AX denial visible when Settings takes focus. Its own
        // focused app may answer even though the attempted operation failed.
        if accessibility == .stale, AXIsProcessTrusted() { return }
        updateAccess(denied: false)
    }

    private func updateAccess(denied: Bool) {
        let previous = preferences.previouslyGrantedAccessibility
        let next = AccessibilityPermission.check(accessibility, previouslyGranted: previous, denied: denied)
        if next == .ready, !previous { preferences.previouslyGrantedAccessibility = true }
        if next != accessibility { accessibility = next }
    }

    func recheckAccessibility() {
        updateAccess(denied: false)
        if hasAccessibility {
            report("Accessibility enabled")
        } else {
            report("Access is still unavailable. Remove and re-add GridDraw, then reopen it.", warning: true)
        }
    }

    private func requireAccessibility() -> Bool {
        refreshAccessibility()
        guard hasAccessibility else {
            dismissOverlay(animated: false)
            showRecovery?()
            return false
        }
        return true
    }

    private func recoverAccess() {
        updateAccess(denied: true)
        dismissOverlay(animated: false)
        showRecovery?()
    }

    func refreshLoginStatus() {
        let status = SMAppService.mainApp.status
        if loginStatus != status {
            loginStatus = status
            loginError = nil
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            loginError = error.localizedDescription
        }
        loginStatus = SMAppService.mainApp.status
        // A first-run `.notFound` status should not swallow a failed register/unregister.
        if loginError == nil, enabled, loginStatus != .enabled, loginStatus != .requiresApproval {
            loginError = "macOS did not enable Launch at Login. Move GridDraw.app to Applications and try again."
        }
    }

    func requestAccessibility() {
        if !AXIsProcessTrusted() { AccessibilityPermission.prompt() }
        AccessibilityPermission.openSettings()
        refreshAccessibility()
    }

    func runningTargets() -> [OverlayTarget] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { app in
                guard let bundle = app.bundleIdentifier else { return nil }
                return OverlayTarget(pid: app.processIdentifier, bundleIdentifier: bundle, name: app.localizedName ?? bundle)
            }
            .sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                return order == .orderedSame ? $0.pid < $1.pid : order == .orderedAscending
            }
    }

    func recordHotkey(_ chord: HotkeyChord) {
        guard let action = recordingHotkey else { return }
        defer { recordingHotkey = nil }
        let other = action == .draw ? applyHotkey : drawHotkey
        guard !chord.conflicts(with: [other, .undoDefault]) else {
            hotkeyWarning = "\(chord.displayString) is already used by GridDraw. Choose another shortcut."
            return
        }
        hotkeyWarning = hotkeys.replace(action == .draw ? .draw : .apply, with: chord)
        guard hotkeyWarning == nil else { return }
        switch action {
        case .draw:
            drawHotkey = chord
            preferences.drawHotkey = chord
        case .apply:
            applyHotkey = chord
            preferences.applyHotkey = chord
        }
    }

    private func refreshRules() {
        rules = ruleStore.all()
    }

    func refreshPreview() {
        guard let screen = ScreenLookup.screenContainingCursor() else {
            previewDisplayID = 0
            return
        }
        selectDisplay(screen)
    }

    func selectDisplay(_ screen: NSScreen) {
        let id = ScreenLookup.displayID(for: screen)
        let next = config(for: screen)
        if previewDisplayID != id { previewDisplayID = id }
        if previewConfig != next { previewConfig = next }
    }

    private func resolvedTargetApp() -> NSRunningApplication? {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier,
           front.activationPolicy == .regular {
            return front
        }
        if let lastExternalApp, !lastExternalApp.isTerminated {
            return lastExternalApp
        }
        return NSWorkspace.shared.runningApplications.first { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
    }

    private func observeApps() {
        let center = NSWorkspace.shared.notificationCenter
        let appKey = NSWorkspace.applicationUserInfoKey
        let names = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification]
        for name in names {
            let launching = name == NSWorkspace.didLaunchApplicationNotification
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let pid = (note.userInfo?[appKey] as? NSRunningApplication)?.processIdentifier else { return }
                Task { @MainActor in
                    guard let app = NSRunningApplication(processIdentifier: pid) else { return }
                    self?.handleActivation(app, launching: launching)
                }
            }
            observers.append(token)
        }
    }

    private func cancelAutoSnaps() {
        for task in pendingAutoSnaps.values { task.cancel() }
        pendingAutoSnaps.removeAll()
    }

    private func handleActivation(_ app: NSRunningApplication, launching: Bool) {
        guard let bundle = app.bundleIdentifier, bundle != Bundle.main.bundleIdentifier,
              app.activationPolicy == .regular else { return }
        let pid = app.processIdentifier
        if !launching {
            lastExternalApp = app
            // Returning focus from the grid must not overwrite a manual gesture.
            let ignored = ignoreActivation
            ignoreActivation = nil
            if ignored == pid { return }
        }
        guard autoSnapEnabled, overlay?.isVisible != true, ruleStore.rule(for: bundle) != nil else { return }
        pendingAutoSnaps[pid]?.cancel()
        pendingAutoSnaps[pid] = Task { @MainActor [weak self] in
            // Coalesce launch + activation and allow a new app to create its window.
            for delay: UInt64 in [300_000_000, 650_000_000] {
                try? await Task.sleep(nanoseconds: delay)
                guard !Task.isCancelled, let self else { return }
                guard self.autoSnapEnabled, self.overlay?.isVisible != true,
                      let rule = self.ruleStore.rule(for: bundle) else { break }
                self.refreshAccessibility()
                guard self.hasAccessibility else { break }
                let result = self.applyRule(rule, mode: .automatic(pid))
                if result.issue == .noWindow && delay == 300_000_000 { continue }
                self.record(result.changes)
                if result.issue == .permission {
                    self.updateAccess(denied: true)
                } else if let issue = result.issue {
                    self.lastError = "\(rule.displayName) · \(issue.guidance)"
                }
                break
            }
            self?.pendingAutoSnaps.removeValue(forKey: pid)
        }
    }

    private func handleLaunchArguments() {
        let args = CommandLine.arguments
        holdOverlay = args.contains("--hold-overlay")
        if let raw = args.first(where: { $0.hasPrefix("--demo-selection=") }) {
            let parts = raw.dropFirst("--demo-selection=".count).split(separator: ",").compactMap { Int($0) }
            if parts.count == 4 {
                holdOverlay = true
                let targetApp = resolvedTargetApp()
                guard let screen = NSScreen.main ?? ScreenLookup.screenContainingCursor() else { return }
                let bundle = targetApp?.bundleIdentifier ?? "com.apple.finder"
                let target = OverlayTarget(
                    pid: targetApp?.processIdentifier ?? 0,
                    bundleIdentifier: bundle,
                    name: targetApp?.localizedName ?? "Finder"
                )
                overlay?.show(
                    target: target,
                    screen: screen,
                    demoSpan: GridSpan(colStart: parts[0], colEnd: parts[2], rowStart: parts[1], rowEnd: parts[3]),
                    holdOpen: true
                )
            }
        } else if args.contains("--show-overlay") {
            openOverlay()
        }
    }
}
