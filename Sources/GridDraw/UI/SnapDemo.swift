import Foundation
import SwiftUI

struct SnapDemo: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start: Date?

    var body: some View {
        ZStack {
            if let start, !reduceMotion {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { tick in
                    desktop(at: tick.date.timeIntervalSince(start).truncatingRemainder(dividingBy: 5))
                }
            } else {
                desktop(at: reduceMotion ? 2.5 : 0)
            }
        }
        .frame(width: 300, height: 154)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
        .onAppear { start = Date() }
        .onDisappear { start = nil }
    }

    private func desktop(at time: Double) -> some View {
        func progress(_ from: Double, _ to: Double) -> Double {
            let t = min(1, max(0, (time - from) / (to - from)))
            return t * t * (3 - 2 * t)
        }
        let reset = progress(4.25, 4.85)
        let grid = progress(0.5, 0.85) - progress(2.8, 3.15)
        let cursor = progress(0.85, 1) - progress(2.55, 2.75)
        let selection = progress(1, 1.1) - progress(3.05, 3.3)
        // Keep the destination fixed until the window is all the way home.
        let drag = reset == 1 ? CGFloat.zero : CGFloat(progress(1.1, 2.25))
        let snap = CGFloat(progress(2.55, 3.05) - reset)

        // Move between cell centers and extend the selection at each gap's midpoint.
        let column = 2 * drag
        let row = column * drag
        let pointer = Self.cell(column, row)
        let selected = Self.cell(0, 0).union(Self.cell(column.rounded(), row.rounded()))
        func interpolate(_ start: CGFloat, _ end: CGFloat) -> CGFloat {
            start + (end - start) * snap
        }

        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [Theme.border, Color(white: 0.46)], startPoint: .bottomLeading, endPoint: .topTrailing)
            window
                .frame(width: interpolate(160, selected.width), height: interpolate(94, selected.height))
                .offset(x: interpolate(106, selected.minX), y: interpolate(30, selected.minY))
            Color.black.opacity(0.32 * grid)
            cells.opacity(grid)
            RoundedRectangle(cornerRadius: 6)
                .fill(.white.opacity(0.26))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.white, lineWidth: 1.5))
                .frame(width: selected.width, height: selected.height)
                .offset(x: selected.minX, y: selected.minY)
                .opacity(selection)
            Image(systemName: "cursorarrow")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.65), radius: 1, y: 1)
                .offset(x: pointer.midX, y: pointer.midY)
                .opacity(cursor)
        }
    }

    private static func cell(_ column: CGFloat, _ row: CGFloat) -> CGRect {
        CGRect(x: 8 + 48 * column, y: 10 + 46 * row, width: 44, height: 42)
    }

    private var cells: some View {
        Canvas { context, _ in
            for row in 0..<3 {
                for column in 0..<6 {
                    let cell = Self.cell(CGFloat(column), CGFloat(row))
                    context.stroke(Path(roundedRect: cell, cornerRadius: 4),
                                   with: .color(.white.opacity(0.5)), lineWidth: 1)
                }
            }
        }
    }

    private var window: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                ForEach(0..<3) { _ in
                    Circle().fill(Theme.muted).frame(width: 6, height: 6)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.black.opacity(0.06))
            HStack(spacing: 0) {
                Color.black.opacity(0.06).frame(width: 34)
                Color.clear
            }
        }
        .background(.white)
        .clipShape(RoundedRectangle(cornerRadius: 7))
        .shadow(color: .black.opacity(0.22), radius: 5, y: 2)
    }
}
