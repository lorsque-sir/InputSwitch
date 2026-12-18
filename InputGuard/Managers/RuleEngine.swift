import Foundation

enum RulesImportError: LocalizedError, Equatable {
    case fileTooLarge
    case tooManyRules
    case emptyFile
    case invalidRule

    var errorDescription: String? {
        switch self {
        case .fileTooLarge: return String(localized: "Rule file exceeds 1 MB")
        case .tooManyRules: return String(localized: "Rule count exceeds 500")
        case .emptyFile: return String(localized: "Rule file is empty")
        case .invalidRule: return String(localized: "Rule file format is invalid")
        }
    }
}

class RuleEngine: ObservableObject {
    @Published private(set) var rules: [AppRule] = []
    @Published var fallbackInputSourceID: String? {
        didSet {
            if let id = fallbackInputSourceID {
                defaults.set(id, forKey: fallbackKey)
            } else {
                defaults.removeObject(forKey: fallbackKey)
            }
        }
    }

    private let rulesKey = "InputGuard_Rules"
    private let hasLoadedDefaultRulesKey = "InputGuard_HasLoadedDefaultRules"
    private let corruptedBackupKey = "InputGuard_CorruptedRulesBackup"
    private let fallbackKey = Constants.fallbackInputSourceKey
    private let defaults: UserDefaults
    private let maxImportSize = 1_048_576
    private let maxRuleCount = 500

    /// 默认规则指向的输入法；由 AppDelegate 注入当前选中的输入法，未注入时回退 ABC。
    private(set) var defaultInputSourceID = "com.apple.keylayout.ABC"
    private(set) var defaultInputSourceName = "ABC"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let stored = defaults.string(forKey: fallbackKey)
        if let stored, !stored.isEmpty {
            fallbackInputSourceID = stored
        } else if let legacy = defaults.string(forKey: Constants.legacyFallbackInputSourceKey), !legacy.isEmpty {
            // 旧版本把默认输入法存在另一个 key 下，从未被读取；迁移过来使其真正生效
            fallbackInputSourceID = legacy
            defaults.set(legacy, forKey: fallbackKey)
            Logger.shared.log("Migrated legacy fallback input source: \(legacy)")
        } else {
            fallbackInputSourceID = nil
        }
        loadRules()
    }

    /// 启动时为守护引擎推断的「首选输入法」：显式默认输入法优先，其次规则中最常用的目标，最后是默认规则目标
    var preferredInputSourceID: String? {
        if let fallbackInputSourceID, !fallbackInputSourceID.isEmpty {
            return fallbackInputSourceID
        }
        var counts: [String: Int] = [:]
        for rule in rules where !rule.inputSourceID.isEmpty {
            counts[rule.inputSourceID, default: 0] += 1
        }
        if let mostCommon = counts.max(by: { $0.value < $1.value })?.key {
            return mostCommon
        }
        return defaultInputSourceID.isEmpty ? nil : defaultInputSourceID
    }

    private var defaultRules: [AppRule] {
        [
            AppRule(appBundleID: "com.google.Chrome", appName: "Google Chrome", inputSourceID: defaultInputSourceID, inputSourceName: defaultInputSourceName),
            AppRule(appBundleID: "com.apple.Safari", appName: "Safari", inputSourceID: defaultInputSourceID, inputSourceName: defaultInputSourceName),
            AppRule(appBundleID: "com.microsoft.VSCode", appName: "VS Code", inputSourceID: defaultInputSourceID, inputSourceName: defaultInputSourceName),
            AppRule(appBundleID: "com.apple.Terminal", appName: "Terminal", inputSourceID: defaultInputSourceID, inputSourceName: defaultInputSourceName),
        ]
    }

    /// 让用户当前使用的输入法成为默认规则目标。
    /// 仅当现有规则全部指向旧的默认输入法（即未被用户定制）时才迁移，避免覆盖用户设置。
    func configureDefaultInputSource(id: String, name: String) {
        guard !id.isEmpty, id != defaultInputSourceID else { return }
        let oldID = defaultInputSourceID
        defaultInputSourceID = id
        defaultInputSourceName = name.isEmpty ? id : name
        // 逐条迁移仍指向旧默认输入法的规则，已由用户定制为其他输入法的规则保持不变
        var migrated = false
        for index in rules.indices where rules[index].inputSourceID == oldID {
            let rule = rules[index]
            rules[index] = AppRule(
                id: rule.id,
                appBundleID: rule.appBundleID,
                appName: rule.appName,
                inputSourceID: id,
                inputSourceName: defaultInputSourceName
            )
            migrated = true
        }
        if migrated { saveRules() }
    }

    func loadRules() {
        guard let data = defaults.data(forKey: rulesKey) else {
            rules = defaultRules
            saveRules()
            return
        }
        do {
            let decoded = try JSONDecoder().decode([AppRule].self, from: data)
            if decoded.isEmpty {
                rules = defaultRules
                saveRules()
            } else {
                rules = decoded
            }
        } catch {
            // 数据损坏：备份原始字节后回退默认规则，避免静默丢失用户数据
            defaults.set(data, forKey: corruptedBackupKey)
            Logger.shared.error("Rules decode failed, backed up corrupted data: \(error.localizedDescription)")
            rules = defaultRules
            saveRules()
        }
    }

    func saveRules() {
        if let encoded = try? JSONEncoder().encode(rules) {
            defaults.set(encoded, forKey: rulesKey)
        }
        defaults.set(true, forKey: hasLoadedDefaultRulesKey)
    }

    func matchRule(for bundleID: String) -> AppRule? {
        rules.first { $0.appBundleID == bundleID }
    }

    func addRule(_ rule: AppRule) {
        guard !rules.contains(where: { $0.appBundleID == rule.appBundleID }) else { return }
        rules.append(rule)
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

    func resetToDefaults() {
        rules = defaultRules
        saveRules()
    }

    func updateRule(_ rule: AppRule) {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[index] = rule
        saveRules()
    }

    func exportRules() -> Data? {
        try? JSONEncoder().encode(rules)
    }

    func importRules(from data: Data) throws {
        guard data.count <= maxImportSize else { throw RulesImportError.fileTooLarge }
        let imported = try JSONDecoder().decode([AppRule].self, from: data)
        guard !imported.isEmpty else { throw RulesImportError.emptyFile }
        guard imported.count <= maxRuleCount else { throw RulesImportError.tooManyRules }

        var seen = Set<String>()
        var unique: [AppRule] = []
        for rule in imported {
            guard !rule.appBundleID.isEmpty, !rule.inputSourceID.isEmpty else {
                throw RulesImportError.invalidRule
            }
            // 同一应用只保留第一条规则，避免重复
            if seen.insert(rule.appBundleID).inserted {
                unique.append(rule)
            }
        }
        rules = unique
        saveRules()
    }
}
