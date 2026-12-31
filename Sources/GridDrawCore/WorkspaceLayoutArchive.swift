import Foundation

/// The portable file has its own schema version. The local defaults array
/// stays readable by earlier versions of GridDraw.
public struct WorkspaceLayoutArchive: Sendable {
    public static let version = 1
    public static let maximumBytes = 4 * 1024 * 1024

    public enum Failure: Error, Equatable, Sendable {
        case tooLarge
        case invalidFile
        case unsupportedVersion(Int)
        case noValidLayouts
        case saveFailed
    }

    public struct Merge: Equatable, Sendable {
        public let layouts: [WorkspaceLayout]
        public let addedCount: Int
        public let duplicateCount: Int
        public let invalidCount: Int
    }

    public let layouts: [WorkspaceLayout]
    public let invalidCount: Int

    private struct Document: Codable {
        enum CodingKeys: String, CodingKey { case version, layouts }
        let version: Int
        let layouts: [WorkspaceLayout]
        let invalidCount: Int

        init(layouts: [WorkspaceLayout]) {
            version = WorkspaceLayoutArchive.version
            self.layouts = layouts
            invalidCount = 0
        }

        init(from decoder: Decoder) throws {
            let fields = try decoder.container(keyedBy: CodingKeys.self)
            let schema = try fields.decode(Int.self, forKey: .version)
            guard schema == WorkspaceLayoutArchive.version else { throw Failure.unsupportedVersion(schema) }
            version = schema
            var entries = try fields.nestedUnkeyedContainer(forKey: .layouts)
            var valid: [WorkspaceLayout] = []
            var rejected = 0
            while !entries.isAtEnd {
                // Never salvage individual slots. Dropping a sibling could
                // silently change which window is matched when applying.
                let entry = try entries.decodeIfPresent(StoredValue<WorkspaceLayout>.self)
                if let layout = entry?.value, layout.isValid {
                    valid.append(layout)
                } else {
                    rejected += 1
                }
            }
            guard !valid.isEmpty else { throw Failure.noValidLayouts }
            layouts = valid
            invalidCount = rejected
        }
    }

    public static func encode(_ layouts: [WorkspaceLayout]) throws -> Data {
        guard !layouts.isEmpty else { throw Failure.noValidLayouts }
        guard layouts.allSatisfy(\.isValid) else { throw Failure.invalidFile }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(Document(layouts: layouts))
        guard data.count <= maximumBytes else { throw Failure.tooLarge }
        return data
    }

    public init(data: Data) throws {
        guard data.count <= Self.maximumBytes else { throw Failure.tooLarge }
        do {
            let document = try JSONDecoder().decode(Document.self, from: data)
            layouts = document.layouts
            invalidCount = document.invalidCount
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.invalidFile
        }
    }

    /// Two Macs can capture the same named layout with different UUIDs and
    /// transient window numbers. Order matters for matching sibling windows.
    private struct Signature: Hashable {
        let name: String
        let config: GridConfig
        let slots: [WorkspaceLayout.Slot]

        init(_ layout: WorkspaceLayout) {
            name = WorkspaceNames.clean(layout.name).lowercased()
            config = layout.config
            slots = layout.slots.map { .init(bundleID: $0.bundleID.lowercased(), span: $0.span) }
        }
    }

    public func merging(into existing: [WorkspaceLayout]) -> Merge {
        var merged = existing
        var ids = Set(existing.map(\.id))
        var signatures = Set(existing.map(Signature.init))
        var names = WorkspaceNames(existing)
        for var layout in layouts {
            guard ids.insert(layout.id).inserted, signatures.insert(Signature(layout)).inserted else { continue }
            layout.name = names.reserve(layout.name)
            merged.append(layout)
        }
        let added = merged.count - existing.count
        return Merge(layouts: merged, addedCount: added, duplicateCount: layouts.count - added,
                     invalidCount: invalidCount)
    }
}
