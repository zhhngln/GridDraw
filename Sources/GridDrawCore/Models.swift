import Foundation

public struct ScreenRect: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

public struct GridConfig: Hashable, Codable, Sendable {
    public var columns: Int
    public var rows: Int
    public var margin: Double
    public var gap: Double

    public init(columns: Int = 12, rows: Int = 8, margin: Double = 12, gap: Double = 4) {
        self.columns = max(1, columns)
        self.rows = max(1, rows)
        self.margin = max(0, margin)
        self.gap = max(0, gap)
    }

    public static let marginRange = 0...48
    public static let marginPresets = [0, 6, 12, 16, 24]
    public static let gapRange = 0...24

    public static let legacyDefault = GridConfig(columns: 6, rows: 4, margin: 8, gap: 8)

    public static let presets: [(name: String, columns: Int, rows: Int)] = [
        ("4×3", 4, 3),
        ("6×4", 6, 4),
        ("8×4", 8, 4),
        ("8×6", 8, 6),
        ("12×8", 12, 8),
        ("16×10", 16, 10)
    ]

    public var densityName: String { "\(columns)×\(rows)" }

    // Decoding bypasses init. Reject impossible stored grids before doing any
    // arithmetic, but keep custom densities and per-display spacing.
    var isValid: Bool {
        (GridLimits.minimumColumns...GridLimits.maximumColumns).contains(columns)
            && (GridLimits.minimumRows...GridLimits.maximumRows).contains(rows)
            && (0...Double(Self.marginRange.upperBound)).contains(margin)
            && (0...Double(Self.gapRange.upperBound)).contains(gap)
    }

    public func withDensity(columns: Int, rows: Int, in visibleFrame: ScreenRect) -> GridConfig? {
        let next = GridConfig(columns: columns, rows: rows, margin: margin, gap: gap)
        guard visibleFrame.isUsable, next.isValid,
              GridLimits.clamp(next, visibleFrame: visibleFrame) == next else { return nil }
        return next
    }
}

public struct GridSpan: Hashable, Codable, Sendable {
    public var colStart: Int
    public var colEnd: Int
    public var rowStart: Int
    public var rowEnd: Int

    public init(colStart: Int, colEnd: Int, rowStart: Int, rowEnd: Int) {
        self.colStart = min(colStart, colEnd)
        self.colEnd = max(colStart, colEnd)
        self.rowStart = min(rowStart, rowEnd)
        self.rowEnd = max(rowStart, rowEnd)
    }

    public func fits(_ config: GridConfig) -> Bool {
        fits(columns: config.columns, rows: config.rows)
    }

    func fits(columns: Int, rows: Int) -> Bool {
        colStart >= 0 && colStart <= colEnd && colEnd < columns
            && rowStart >= 0 && rowStart <= rowEnd && rowEnd < rows
    }

    public var columnCount: Int { colEnd - colStart + 1 }
    public var rowCount: Int { rowEnd - rowStart + 1 }
}

public struct GridMetrics: Equatable, Sendable {
    let visibleFrame: ScreenRect
    public var originX: Double
    public var originY: Double
    public var usableWidth: Double
    public var usableHeight: Double
    public var cellWidth: Double
    public var cellHeight: Double
    let columns: Int
    let rows: Int
    public let gap: Double

    func contains(_ span: GridSpan) -> Bool {
        span.fits(columns: columns, rows: rows)
    }
}

public struct AppRule: Equatable, Codable, Sendable, Identifiable {
    public var bundleIdentifier: String
    public var displayName: String
    public var displayID: UInt32
    public var span: GridSpan

    public var id: String { bundleIdentifier.lowercased() }

    var isValid: Bool {
        !bundleIdentifier.isEmpty && bundleIdentifier.rangeOfCharacter(from: .whitespacesAndNewlines) == nil
            && span.fits(columns: GridLimits.maximumColumns, rows: GridLimits.maximumRows)
    }

    public init(bundleIdentifier: String, displayName: String, displayID: UInt32, span: GridSpan) {
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.displayID = displayID
        self.span = span
    }
}

public struct HotkeyChord: Equatable, Codable, Sendable {
    public var keyCode: UInt32
    public var command: Bool
    public var option: Bool
    public var control: Bool
    public var shift: Bool

    public init(keyCode: UInt32, command: Bool = true, option: Bool = true, control: Bool = false, shift: Bool = false) {
        self.keyCode = keyCode
        self.command = command
        self.option = option
        self.control = control
        self.shift = shift
    }

    public static let drawDefault = HotkeyChord(keyCode: 5) // kVK_ANSI_G
    public static let applyDefault = HotkeyChord(keyCode: 0) // kVK_ANSI_A
    public static let undoDefault = HotkeyChord(keyCode: 6) // kVK_ANSI_Z

    // macOS virtual key codes, in order from F1 through F20.
    private static let functionKeys: [UInt32] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109,
        103, 111, 105, 107, 113, 106, 64, 79, 80, 90
    ]

    public var hasRequiredModifiers: Bool {
        command || option || control || Self.functionKeys.contains(keyCode)
    }

    public func conflicts(with others: [HotkeyChord]) -> Bool {
        others.contains(self)
    }

    public var displayString: String {
        var parts: [String] = []
        if control { parts.append("⌃") }
        if option { parts.append("⌥") }
        if shift { parts.append("⇧") }
        if command { parts.append("⌘") }
        parts.append(Self.keyName(keyCode))
        return parts.joined()
    }

    public static func keyName(_ keyCode: UInt32) -> String {
        if let index = functionKeys.firstIndex(of: keyCode) { return "F\(index + 1)" }
        let names: [UInt32: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V",
            11: "B", 12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T",
            31: "O", 32: "U", 34: "I", 35: "P", 37: "L", 38: "J", 40: "K",
            45: "N", 46: "M",
            18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9", 29: "0",
            49: "Space"
        ]
        return names[keyCode] ?? "Key \(keyCode)"
    }
}
