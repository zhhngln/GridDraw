public enum RuleTarget: Equatable, Sendable {
    case process(Int32), unavailable, ambiguous

    /// Activation notifications name a specific instance. Never fall through
    /// to another instance if that process has quit during the debounce.
    public static func select(eligible: [Int32], activated: Int32?, frontmost: Int32?) -> Self {
        if let activated { return eligible.contains(activated) ? .process(activated) : .unavailable }
        if let frontmost, eligible.contains(frontmost) { return .process(frontmost) }
        guard let only = eligible.first else { return .unavailable }
        return eligible.count == 1 ? .process(only) : .ambiguous
    }
}
