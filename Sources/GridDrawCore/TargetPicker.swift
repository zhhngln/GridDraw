import Foundation

/// Keep indices into a single snapshot so a key always selects the app shown.
public struct TargetPicker: Sendable {
    private let names: [String]
    public private(set) var query = ""
    public private(set) var matches: [Int] = []
    public private(set) var row = 0

    public init(names: [String]) {
        self.names = names
        filter()
    }

    private mutating func filter() {
        matches = Array(names.indices.filter {
            query.isEmpty || names[$0].localizedCaseInsensitiveContains(query)
        }.prefix(8))
        row = 0
    }

    public mutating func type(_ text: String) {
        guard !text.isEmpty, text.rangeOfCharacter(from: .controlCharacters) == nil else { return }
        query = String((query + text).prefix(48))
        filter()
    }

    public mutating func backspace() {
        guard !query.isEmpty else { return }
        query.removeLast()
        filter()
    }

    public mutating func highlight(_ index: Int) {
        if matches.indices.contains(index) { row = index }
    }

    public mutating func advance(up: Bool) {
        guard !matches.isEmpty else { return }
        row = (row + matches.count + (up ? -1 : 1)) % matches.count
    }

    public func candidate(number: Int? = nil) -> Int? {
        if let number {
            guard number > 0, number <= matches.count else { return nil }
            return matches[number - 1]
        }
        return matches.indices.contains(row) ? matches[row] : nil
    }
}
