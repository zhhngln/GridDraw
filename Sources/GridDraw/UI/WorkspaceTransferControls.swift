import Foundation
import SwiftUI
import GridDrawCore

@MainActor
struct WorkspaceTransferControls: View {
    @ObservedObject var state: AppState
    @State private var busy = false
    @State private var feedback: (message: String, symbol: String)?
    private static let files = WorkspaceFiles()

    var body: some View {
        LabeledContent("JSON Backup") {
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Button { importLayouts() } label: {
                    Label("Import…", systemImage: "square.and.arrow.down")
                }
                .accessibilityLabel("Import Workspace Layouts from JSON")
                Button { exportLayouts() } label: {
                    Label("Export…", systemImage: "square.and.arrow.up")
                }
                .accessibilityLabel("Export Workspace Layouts as JSON")
                .disabled(state.workspaces.isEmpty)
            }
        }
        .disabled(busy)
        if let feedback {
            Label(feedback.message, systemImage: feedback.symbol)
                .font(.callout)
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func importLayouts() {
        guard let url = WorkspaceDialogs.importURL() else { return }
        perform { [state] in
            let archive = try await Self.files.read(from: url)
            let result = try state.importWorkspaces(archive)
            var message = result.addedCount == 1 ? "Imported 1 layout." : "Imported \(result.addedCount) layouts."
            if result.duplicateCount > 0 {
                let count = result.duplicateCount
                message += count == 1 ? " Skipped 1 duplicate." : " Skipped \(count) duplicates."
            }
            if result.invalidCount > 0 {
                let count = result.invalidCount
                message += count == 1 ? " Skipped 1 invalid layout." : " Skipped \(count) invalid layouts."
            }
            return message
        }
    }

    private func exportLayouts() {
        guard let url = WorkspaceDialogs.exportURL() else { return }
        let layouts = state.workspaces
        perform {
            try await Self.files.write(layouts, to: url)
            let count = layouts.count
            let summary = count == 1 ? "1 layout" : "\(count) layouts"
            return "Exported \(summary) to “\(url.lastPathComponent)”."
        }
    }

    private func perform(_ operation: @escaping @MainActor @Sendable () async throws -> String) {
        busy = true
        feedback = nil
        Task { @MainActor in
            defer { busy = false }
            do {
                let message = try await operation()
                feedback = (message, "checkmark.circle")
            } catch {
                let message = (error as? WorkspaceLayoutArchive.Failure)?.guidance ?? error.localizedDescription
                feedback = (message, "exclamationmark.triangle")
            }
        }
    }
}

private extension WorkspaceLayoutArchive.Failure {
    var guidance: String {
        switch self {
        case .tooLarge: return "GridDraw layout backups can be up to 4 MiB."
        case .invalidFile: return "Invalid layout data. Choose a JSON backup exported by GridDraw."
        case .unsupportedVersion(let version): return "GridDraw can’t read backup version \(version)."
        case .noValidLayouts: return "This backup contains no valid layouts. Nothing was imported."
        case .saveFailed: return "Couldn’t save the imported layouts. Try again."
        }
    }
}

/// Keep disk access and JSON processing off the main actor. Only the file
/// URL and value snapshots cross the boundary, never a panel or the store.
private actor WorkspaceFiles {
    func read(from url: URL) throws -> WorkspaceLayoutArchive {
        let info = try url.resourceValues(forKeys: [.isRegularFileKey])
        guard info.isRegularFile == true else { throw WorkspaceLayoutArchive.Failure.invalidFile }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let limit = WorkspaceLayoutArchive.maximumBytes + 1
        var data = Data()
        while data.count < limit, let chunk = try file.read(upToCount: limit - data.count), !chunk.isEmpty {
            data.append(chunk)
        }
        return try WorkspaceLayoutArchive(data: data)
    }

    func write(_ layouts: [WorkspaceLayout], to url: URL) throws {
        let data = try WorkspaceLayoutArchive.encode(layouts)
        try data.write(to: url, options: .atomic)
    }
}
