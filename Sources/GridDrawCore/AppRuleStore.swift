import Foundation

/// A bad value in a persisted collection must not discard its siblings.
struct StoredValue<Value: Decodable>: Decodable {
    let value: Value?

    init(from decoder: Decoder) throws {
        value = try? Value(from: decoder)
    }
}

public final class AppRuleStore {
    private let defaults: UserDefaults
    private let key = "appRules"
    private var rules: [String: AppRule]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        rules = [:]
        guard let data = defaults.data(forKey: key) else { return }
        let entries = try? JSONDecoder().decode([StoredValue<AppRule>].self, from: data)
        for entry in entries ?? [] {
            guard let rule = entry.value, rule.isValid else { continue }
            // Last valid entry wins, including legacy case variants.
            rules[rule.id] = rule
        }
        if entries?.count != rules.count, defaults.data(forKey: "appRulesBackup") == nil {
            defaults.set(data, forKey: "appRulesBackup")
        }
    }

    public func save(_ rule: AppRule) {
        guard rule.isValid else { return }
        rules[rule.id] = rule
        persist()
    }

    public func rule(for bundleIdentifier: String) -> AppRule? {
        rules[bundleIdentifier.lowercased()]
    }

    public func all() -> [AppRule] {
        rules.values.sorted {
            let order = $0.displayName.localizedStandardCompare($1.displayName)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    public func delete(bundleIdentifier: String) {
        rules.removeValue(forKey: bundleIdentifier.lowercased())
        persist()
    }

    private func persist() {
        let payload = all()
        if let data = try? JSONEncoder().encode(payload) {
            defaults.set(data, forKey: key)
        }
    }
}

public final class GridConfigStore {
    private let defaults: UserDefaults
    private let key = "gridConfigs"
    private var configs: [String: GridConfig]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        configs = [:]
        if let data = defaults.data(forKey: key) {
            let entries = try? JSONDecoder().decode([String: StoredValue<GridConfig>].self, from: data)
            for (id, entry) in entries ?? [:] {
                if let config = entry.value, config.isValid { configs[id] = config }
            }
            if entries?.count != configs.count, defaults.data(forKey: "gridConfigsBackup") == nil {
                defaults.set(data, forKey: "gridConfigsBackup")
            }
        }
        migrateLegacyDefaultsIfNeeded()
    }

    private func migrateLegacyDefaultsIfNeeded() {
        let versionKey = "gridDefaultsVersion"
        guard defaults.integer(forKey: versionKey) < 3 else { return }
        for (id, config) in configs {
            if config == GridConfig.legacyDefault || config == GridConfig(columns: 12, rows: 8, margin: 8, gap: 4) {
                configs[id] = GridConfig()
            }
        }
        if let data = try? JSONEncoder().encode(configs) {
            defaults.set(data, forKey: key)
        }
        defaults.set(3, forKey: versionKey)
    }

    public func config(for displayID: UInt32) -> GridConfig {
        configs[String(displayID)] ?? GridConfig()
    }

    public func set(_ config: GridConfig, for displayID: UInt32) {
        guard config.isValid else { return }
        configs[String(displayID)] = config
        if let data = try? JSONEncoder().encode(configs) {
            defaults.set(data, forKey: key)
        }
    }
}
