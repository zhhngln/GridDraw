import AppKit
import SwiftUI
import GridDrawCore

@MainActor
struct GridControls: View {
    @ObservedObject var state: AppState
    private var config: GridConfig { state.previewConfig }

    var body: some View {
        let columnLimit = state.columnLimit()
        let rowLimit = state.rowLimit()
        let screen = state.previewScreen
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Display") {
                if NSScreen.screens.count > 1 {
                    Picker("Display", selection: Binding(
                        get: { state.previewDisplayID },
                        set: { id in
                            if let display = ScreenLookup.screen(for: id) { state.selectDisplay(display) }
                        }
                    )) {
                        ForEach(NSScreen.screens, id: \.self) { display in
                            Text(display.localizedName).tag(ScreenLookup.displayID(for: display))
                        }
                    }
                    .labelsHidden()
                    .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text(screen?.localizedName ?? "No display")
                        .foregroundStyle(.secondary)
                }
            }
            if let screen {
                let display = ScreenLookup.area(for: screen)
                GridDensityButtons(config: config, display: display) { state.updateConfig($0, on: display) }
            }
            HStack(spacing: 16) {
                GridPreview(config: config, screenSize: screen?.visibleFrame.size ?? .zero)
                    .frame(width: 144, height: 88)
                    .accessibilityLabel("Grid with \(config.columns) columns and \(config.rows) rows")
                VStack(spacing: 8) {
                    adjuster("Columns", value: binding(\.columns), range: 2...columnLimit)
                    adjuster("Rows", value: binding(\.rows), range: 2...rowLimit)
                }
            }
            Divider()
            HStack(spacing: 16) {
                Text("Outer Margin")
                HStack(spacing: 6) {
                    ForEach(GridConfig.marginPresets, id: \.self) { margin in
                        GridOption(title: String(margin), selected: config.margin == Double(margin)) {
                            points(\.margin).wrappedValue = margin
                        }
                        .accessibilityLabel("Outer margin \(margin) points")
                    }
                }
                .frame(maxWidth: 200)
                Spacer(minLength: 0)
                stepper("Outer Margin", value: points(\.margin), range: GridConfig.marginRange, unit: " pt")
            }
            .help("Space between the grid and each edge of the display’s usable area.")
            adjuster("Cell Gap", value: points(\.gap), range: GridConfig.gapRange, unit: " pt")
                .help("Space between adjacent cells.")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func binding(_ keyPath: WritableKeyPath<GridConfig, Int>) -> Binding<Int> {
        Binding(get: { config[keyPath: keyPath] }, set: { value in
            var next = config
            next[keyPath: keyPath] = value
            state.updatePreviewConfig(next)
        })
    }

    private func points(_ keyPath: WritableKeyPath<GridConfig, Double>) -> Binding<Int> {
        Binding(get: { Int(config[keyPath: keyPath]) }, set: { value in
            var next = config
            next[keyPath: keyPath] = Double(value)
            state.updatePreviewConfig(next)
        })
    }

    private func adjuster(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, unit: String = "") -> some View {
        HStack(spacing: 6) {
            Text(title)
            Spacer(minLength: 2)
            stepper(title, value: value, range: range, unit: unit)
        }
    }

    private func stepper(_ title: String, value: Binding<Int>, range: ClosedRange<Int>, unit: String) -> some View {
        HStack(spacing: 6) {
            Text("\(value.wrappedValue)\(unit)").monospacedDigit()
            Stepper(title, value: value, in: range).labelsHidden().controlSize(.small)
        }
        .fixedSize()
    }
}

@MainActor
struct GridDensityButtons: View {
    let config: GridConfig
    let display: DisplayArea
    let select: @MainActor (GridConfig) -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(GridConfig.presets, id: \.name) { preset in
                let next = config.withDensity(columns: preset.columns, rows: preset.rows, in: display.bounds)
                GridOption(title: preset.name, selected: config == next) {
                    if let next { select(next) }
                }
                .disabled(next == nil)
                .opacity(next == nil ? 0.4 : 1)
                .accessibilityLabel("\(preset.columns) columns, \(preset.rows) rows")
                .help(next == nil ? "Too dense for this display and spacing" : "Use a \(preset.name) grid")
            }
        }
    }
}

@MainActor
private struct GridOption: View {
    let title: String
    let selected: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button { action() } label: {
            Text(title)
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .lineLimit(1)
                .frame(maxWidth: .infinity, minHeight: 26)
                .foregroundStyle(selected ? Theme.canvas : Theme.text)
                .background(selected ? Theme.text : Theme.border, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct GridPreview: View {
    let config: GridConfig
    let screenSize: CGSize

    var body: some View {
        Canvas { context, size in
            // Give the two kinds of spacing separate visual cues even at thumbnail scale.
            let scale = Double(min(size.width / max(1, screenSize.width), size.height / max(1, screenSize.height)))
            let miniature = GridConfig(columns: config.columns, rows: config.rows,
                                       margin: config.margin * scale * 2, gap: config.gap * scale)
            let frame = ScreenRect(x: 0, y: 0, width: size.width, height: size.height)
            let metrics = GridMath.metrics(config: miniature, visibleFrame: frame)
            for row in 0..<config.rows {
                for column in 0..<config.columns {
                    let cell = metrics.cellRect(column: column, row: row)
                    let rect = CGRect(x: cell.x, y: Double(size.height) - cell.maxY, width: cell.width, height: cell.height)
                    let tile = Path(rect.insetBy(dx: 0.25, dy: 0.25))
                    context.fill(tile, with: .color(Theme.text.opacity(column < config.columns / 2 ? 0.36 : 0.10)))
                    context.stroke(tile, with: .color(Theme.text.opacity(0.24)), lineWidth: 0.5)
                }
            }
        }
        .background(Theme.canvas)
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Theme.border))
    }
}
