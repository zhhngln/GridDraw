import SwiftUI
import GridDrawCore

struct WorkspaceLayoutLabel: View {
    let layout: WorkspaceLayout

    var body: some View {
        HStack(spacing: 10) {
            WorkspaceThumbnailView(layout: layout)
            VStack(alignment: .leading, spacing: 3) {
                Text(layout.name).font(.body.weight(.medium)).lineLimit(1)
                Text(layout.summary).font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct WorkspaceThumbnailView: View {
    let layout: WorkspaceLayout
    @Environment(\.colorScheme) private var scheme
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        let layout = self.layout
        let dark = scheme == .dark
        let pixelScale = Double(scale)
        let pixel = 1 / scale
        let grid = Color(white: dark ? 0.19 : 0.91)
        let fill = opaque ? Color(white: dark ? 0.39 : 0.75)
                          : Color(white: dark ? 1 : 0).opacity(dark ? 0.32 : 0.24)
        let outline = Color(white: dark ? 0.74 : 0.39)
        Canvas { context, size in
            let bounds = ScreenRect(x: 0, y: 0, width: size.width, height: size.height)
            let thumbnail = WorkspaceThumbnail(layout: layout, in: bounds, pixelScale: pixelScale)
            var lines = Path()
            for edge in thumbnail.columnLines {
                let x = CGFloat(edge) + pixel / 2
                lines.move(to: CGPoint(x: x, y: 0))
                lines.addLine(to: CGPoint(x: x, y: size.height))
            }
            for edge in thumbnail.rowLines {
                let y = CGFloat(edge) + pixel / 2
                lines.move(to: CGPoint(x: 0, y: y))
                lines.addLine(to: CGPoint(x: size.width, y: y))
            }
            context.stroke(lines, with: .color(grid), lineWidth: pixel)
            for region in thumbnail.regions.reversed() {
                let rect = region.cgRect
                let shortest = min(rect.width, rect.height)
                if shortest <= pixel {
                    context.fill(Path(rect), with: .color(outline))
                    continue
                }
                let inset = shortest >= 5 * pixel ? 1.5 * pixel : pixel / 2
                let tile = Path(roundedRect: rect.insetBy(dx: inset, dy: inset), cornerRadius: 1.5)
                context.fill(tile, with: .color(fill))
                context.stroke(tile, with: .color(outline), lineWidth: pixel)
            }
        }
        .padding(3)
        .frame(width: 56, height: 36)
        .background(Color(white: dark ? 0.09 : 1), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(white: dark ? 0.32 : 0.80), lineWidth: pixel))
        .accessibilityHidden(true)
    }
}
