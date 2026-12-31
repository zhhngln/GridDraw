import AppKit
import UniformTypeIdentifiers
import GridDrawCore

extension WorkspaceLayout {
    var summary: String {
        let count = slots.count
        return "\(config.densityName) · \(count) \(count == 1 ? "window" : "windows")"
    }
}

@MainActor
enum WorkspaceDialogs {
    static func exportURL() -> URL? {
        let panel = NSSavePanel()
        panel.title = "Export Workspace Layouts"
        panel.nameFieldStringValue = "GridDraw Layouts.json"
        panel.allowedContentTypes = [.json]
        panel.canCreateDirectories = true
        panel.prompt = "Export"
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    static func importURL() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Import Workspace Layouts"
        panel.message = "New layouts will be added to this Mac. Existing layouts stay unchanged."
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Import"
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    static func name(for layout: WorkspaceLayout, savingOn displayName: String? = nil) -> String? {
        let alert = NSAlert()
        if let displayName {
            let count = layout.slots.count
            let windows = count == 1 ? "1 window" : "\(count) windows"
            alert.messageText = "Save Workspace Layout"
            alert.informativeText = "\(windows) on \(displayName) · \(layout.config.densityName) grid\nWindow edges will snap to the nearest grid lines."
            alert.addButton(withTitle: "Save")
        } else {
            alert.messageText = "Rename Workspace Layout"
            alert.addButton(withTitle: "Rename")
        }
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        field.placeholderString = "Coding, Editing, Meeting…"
        field.stringValue = layout.name
        field.setAccessibilityLabel("Layout name")
        alert.accessoryView = field
        alert.window.initialFirstResponder = field
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return field.stringValue
    }

    static func confirmDeletion(of layout: WorkspaceLayout) -> Bool {
        let alert = NSAlert()
        alert.messageText = "Delete “\(layout.name)”?"
        alert.informativeText = "This removes the saved layout. Your open windows stay in place."
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Delete")
        NSApp.activate()
        return alert.runModal() == .alertSecondButtonReturn
    }
}
