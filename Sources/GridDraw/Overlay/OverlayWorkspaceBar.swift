import SwiftUI
import GridDrawCore

/// Keep the common layouts one click away without opening an NSMenu above
/// the shielding window or taking keyboard focus from the drawing canvas.
@MainActor
struct OverlayWorkspaceBar: View {
    unowned let state: AppState
    let display: DisplayArea
    let config: GridConfig
    let layouts: [WorkspaceLayout]
    @State private var page = 0

    private var compact: Bool { display.bounds.width < 640 }
    private var capacity: Int {
        let reserved = compact ? 216.0 : 530.0
        return Int(min(4, max(1, (display.bounds.width - reserved) / 112)))
    }

    var body: some View {
        Group {
            if compact {
                VStack(spacing: 6) {
                    densities
                    workspaces
                }
            } else {
                HStack(spacing: 10) {
                    densities
                    Divider().frame(height: 18)
                    workspaces
                }
            }
        }
        .padding(7)
        .fixedSize()
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.border))
        .preferredColorScheme(.dark)
    }

    private var densities: some View {
        GridDensityButtons(config: config, display: display) { state.updateConfig($0, on: display) }
            .frame(width: min(294, display.bounds.width - 24))
    }

    private var workspaces: some View {
        let first = page * capacity
        let paged = layouts.count > capacity
        return HStack(spacing: 6) {
            if paged {
                Button { page -= 1 } label: { Image(systemName: "chevron.left") }
                    .disabled(page == 0)
                    .accessibilityLabel("Previous layouts")
            }
            ForEach(layouts.dropFirst(first).prefix(capacity)) { layout in
                Button { state.applyWorkspace(layout, on: display) } label: {
                    Text(layout.name)
                        .lineLimit(1)
                        .frame(width: 94, height: 26)
                        .padding(.horizontal, 6)
                        .background(Theme.border, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .help("Apply \(layout.name) · \(layout.summary)")
                .accessibilityLabel("Apply \(layout.name)")
            }
            if paged {
                Button { page += 1 } label: { Image(systemName: "chevron.right") }
                    .disabled(first + capacity >= layouts.count)
                    .accessibilityLabel("Next layouts")
            }
            Button { state.saveWorkspace(on: display) } label: {
                Label("Save Layout…", systemImage: "plus")
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(Theme.text)
    }
}
