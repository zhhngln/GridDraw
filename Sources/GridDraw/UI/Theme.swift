import AppKit
import SwiftUI

enum Theme {
    static let canvas = gray(light: 0.98, dark: 0.05)
    static let card = gray(light: 1, dark: 0.10)
    static let border = gray(light: 0.89, dark: 0.20)
    static let text = gray(light: 0.07, dark: 1)
    static let muted = gray(light: 0.39, dark: 0.70)

    private static func gray(light: CGFloat, dark: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return NSColor(calibratedWhite: isDark ? dark : light, alpha: 1)
        })
    }
}
