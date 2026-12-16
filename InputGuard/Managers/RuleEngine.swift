import Foundation

class RuleEngine: ObservableObject {
    @Published var rules: [AppRule] = []
    @Published var fallbackInputSourceID: String? {
        didSet { UserDefaults.standard.set(fallbackInputSourceID, forKey: Constants.fallbackInputSourceKey) }
    }

    private let rulesKey = Constants.rulesKey

    init() {
        fallbackInputSourceID = UserDefaults.standard.string(forKey: Constants.fallbackInputSourceKey)
        if fallbackInputSourceID == nil {
            fallbackInputSourceID = DefaultRulesProvider.weType
        }
    }

    func loadRules() {
        if let data = UserDefaults.standard.data(forKey: rulesKey) {
            do {
                rules = try JSONDecoder().decode([AppRule].self, from: data)
                Logger.shared.log("Loaded \(rules.count) rules")
                return
            } catch {
                Logger.shared.log("Failed to load rules: \(error)")
            }
        }

        if !UserDefaults.standard.bool(forKey: Constants.hasLoadedDefaultRulesKey) {
            loadDefaultRules()
        }
    }

    func loadDefaultRules() {
        let defaults = DefaultRulesProvider.generateDefaultRules()
        guard !defaults.isEmpty else {
            Logger.shared.log("No default rules applicable for installed apps")
            return
        }
        rules = defaults
        saveRules()
        UserDefaults.standard.set(true, forKey: Constants.hasLoadedDefaultRulesKey)
        Logger.shared.log("Loaded \(defaults.count) default rules based on installed apps")
    }

    func resetToDefaults() {
        UserDefaults.standard.set(false, forKey: Constants.hasLoadedDefaultRulesKey)
        rules = []
        UserDefaults.standard.removeObject(forKey: rulesKey)
        loadDefaultRules()
    }

    func saveRules() {
        do {
            let data = try JSONEncoder().encode(rules)
            UserDefaults.standard.set(data, forKey: rulesKey)
            Logger.shared.log("Saved \(rules.count) rules")
        } catch {
            Logger.shared.log("Failed to save rules: \(error)")
        }
    }

    func addRule(_ rule: AppRule) {
        if let idx = rules.firstIndex(where: { $0.appBundleID == rule.appBundleID }) {
            rules[idx] = rule
        } else {
            rules.append(rule)
        }
        saveRules()
    }

    func removeRule(_ rule: AppRule) {
        rules.removeAll { $0.id == rule.id }
        saveRules()
    }

    func removeRules(at offsets: IndexSet) {
        rules.remove(atOffsets: offsets)
        saveRules()
    }

    func matchRule(for bundleID: String) -> AppRule? {
        rules.first { $0.appBundleID == bundleID }
    }

    func exportRules() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(rules)
    }

    func importRules(from data: Data) throws {
        let decoder = JSONDecoder()
        let imported = try decoder.decode([AppRule].self, from: data)
        guard !imported.isEmpty else {
            throw RulesImportError.emptyFile
        }
        for rule in imported {
            guard !rule.appBundleID.isEmpty, !rule.inputSourceID.isEmpty else {
                throw RulesImportError.invalidRule
            }
        }
        rules = imported
        saveRules()
        Logger.shared.log("Imported \(imported.count) rules")
    }
}

enum RulesImportError: LocalizedError {
    case emptyFile
    case invalidRule

    var errorDescription: String? {
        switch self {
        case .emptyFile: return String(localized: "Import file is empty")
        case .invalidRule: return String(localized: "Import file contains invalid rules")
        }
    }
}
