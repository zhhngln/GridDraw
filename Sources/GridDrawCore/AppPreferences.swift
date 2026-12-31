import Foundation

/// Keep the original preference keys so upgrades retain customized shortcuts.
public final class AppPreferences {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var hasCompletedOnboarding: Bool {
        defaults.bool(forKey: "hasCompletedOnboarding")
    }

    public func completeOnboarding() {
        defaults.set(true, forKey: "hasCompletedOnboarding")
    }

    public var previouslyGrantedAccessibility: Bool {
        get { defaults.bool(forKey: "previouslyGrantedAccessibility") }
        set { defaults.set(newValue, forKey: "previouslyGrantedAccessibility") }
    }

    public var autoSnapEnabled: Bool {
        get { defaults.bool(forKey: "autoSnapEnabled") }
        set { defaults.set(newValue, forKey: "autoSnapEnabled") }
    }

    public var drawHotkey: HotkeyChord {
        get { chord("drawHotkey") ?? .drawDefault }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "drawHotkey") }
    }

    public var applyHotkey: HotkeyChord {
        get { chord("applyHotkey") ?? .applyDefault }
        set { defaults.set(try? JSONEncoder().encode(newValue), forKey: "applyHotkey") }
    }

    private func chord(_ key: String) -> HotkeyChord? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(HotkeyChord.self, from: data)
    }
}
