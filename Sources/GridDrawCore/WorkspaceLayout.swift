import Foundation

/// Slots are saved in front-to-back order. A window number is only a hint
/// within a bundle. No titles, process IDs or absolute positions are stored.
public struct WorkspaceLayout: Identifiable, Equatable, Codable, Sendable {
    public struct Slot: Hashable, Codable, Sendable {
        public let bundleID: String
        public let span: GridSpan
        public let windowNumber: UInt32?

        public init(bundleID: String, span: GridSpan, windowNumber: UInt32? = nil) {
            self.bundleID = bundleID
            self.span = span
            self.windowNumber = windowNumber
        }

        static func validBundle(_ id: String) -> Bool {
            !id.isEmpty && id.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil
        }
    }

    public let id: UUID
    public var name: String
    public let config: GridConfig
    public let slots: [Slot]

    public init(id: UUID = UUID(), name: String, config: GridConfig, slots: [Slot]) {
        self.id = id
        self.name = name
        self.config = config
        self.slots = slots
    }

    var isValid: Bool {
        config.isValid && !slots.isEmpty && slots.allSatisfy {
            Slot.validBundle($0.bundleID) && $0.span.fits(config)
        }
    }
}

/// Owned by the app's main actor, like GridConfigStore. Each layout is decoded
/// as a unit so corrupt slots cannot silently reassign a sibling window.
public final class WorkspaceLayoutStore {
    private let defaults: UserDefaults
    private let key = "workspaceLayouts"
    public private(set) var layouts: [WorkspaceLayout] = []

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: key) else { return }
        let entries = try? JSONDecoder().decode([StoredValue<WorkspaceLayout>].self, from: data)
        var ids = Set<UUID>()
        var names = WorkspaceNames()
        for entry in entries ?? [] {
            guard var layout = entry.value, layout.isValid, ids.insert(layout.id).inserted else { continue }
            layout.name = names.reserve(layout.name)
            layouts.append(layout)
        }
        if entries?.count != layouts.count, defaults.data(forKey: "workspaceLayoutsBackup") == nil {
            defaults.set(data, forKey: "workspaceLayoutsBackup")
        }
    }

    @discardableResult
    public func save(_ layout: WorkspaceLayout) -> WorkspaceLayout? {
        guard layout.isValid, !layouts.contains(where: { $0.id == layout.id }) else { return nil }
        var next = layout
        var names = WorkspaceNames(layouts)
        next.name = names.reserve(layout.name)
        return persist(layouts + [next]) ? next : nil
    }

    @discardableResult
    public func rename(id: UUID, to name: String) -> WorkspaceLayout? {
        guard let index = layouts.firstIndex(where: { $0.id == id }) else { return nil }
        var next = layouts
        var names = WorkspaceNames(layouts.filter { $0.id != id })
        next[index].name = names.reserve(name)
        return persist(next) ? next[index] : nil
    }

    @discardableResult
    public func delete(id: UUID) -> Bool {
        let next = layouts.filter { $0.id != id }
        return next.count != layouts.count && persist(next)
    }

    /// Merge against the current list, even if it changed while reading the file.
    public func importLayouts(_ archive: WorkspaceLayoutArchive) throws -> WorkspaceLayoutArchive.Merge {
        let result = archive.merging(into: layouts)
        if result.addedCount > 0, !persist(result.layouts) {
            throw WorkspaceLayoutArchive.Failure.saveFailed
        }
        return result
    }

    private func persist(_ next: [WorkspaceLayout]) -> Bool {
        guard let data = try? JSONEncoder().encode(next) else { return false }
        defaults.set(data, forKey: key)
        guard defaults.data(forKey: key) == data else { return false }
        layouts = next
        return true
    }
}

/// Saves, renames and imports share the same one-line, case-insensitive namespace.
struct WorkspaceNames {
    private var used: Set<String>
    private var nextSuffix: [String: Int] = [:]

    init(_ layouts: [WorkspaceLayout] = []) {
        used = Set(layouts.map { $0.name.lowercased() })
    }

    static func clean(_ input: String) -> String {
        let words = input.components(separatedBy: .whitespacesAndNewlines.union(.controlCharacters))
        let cleaned = words.filter { !$0.isEmpty }.joined(separator: " ")
        return cleaned.isEmpty ? "Untitled" : String(cleaned.prefix(48)).trimmingCharacters(in: .whitespaces)
    }

    mutating func reserve(_ input: String) -> String {
        let base = Self.clean(input)
        let key = base.lowercased()
        if used.insert(key).inserted { return base }
        var number = nextSuffix[key] ?? 2
        while true {
            let suffix = " \(number)"
            let prefix = String(base.prefix(48 - suffix.count)).trimmingCharacters(in: .whitespaces)
            let name = prefix + suffix
            number += 1
            if used.insert(name.lowercased()).inserted {
                nextSuffix[key] = number
                return name
            }
        }
    }
}
