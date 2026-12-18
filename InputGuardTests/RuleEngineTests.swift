import XCTest
@testable import InputGuard

final class RuleEngineTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suiteName = "InputGuardTests-RuleEngine-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    private func makeEngine() -> RuleEngine {
        RuleEngine(defaults: defaults)
    }

    func testImportRejectsOversizedFile() {
        let engine = makeEngine()
        let oversized = Data(repeating: 0x20, count: 1_048_577)
        XCTAssertThrowsError(try engine.importRules(from: oversized)) { error in
            XCTAssertEqual(error as? RulesImportError, .fileTooLarge)
        }
    }

    func testImportRejectsTooManyRules() throws {
        let rules = (0..<501).map {
            AppRule(appBundleID: "app.\($0)", appName: "A", inputSourceID: "abc", inputSourceName: "ABC")
        }
        let data = try JSONEncoder().encode(rules)
        let engine = makeEngine()
        XCTAssertThrowsError(try engine.importRules(from: data)) { error in
            XCTAssertEqual(error as? RulesImportError, .tooManyRules)
        }
    }

    func testImportDeduplicatesByBundleID() throws {
        let rules = [
            AppRule(appBundleID: "app.a", appName: "A1", inputSourceID: "abc", inputSourceName: "ABC"),
            AppRule(appBundleID: "app.a", appName: "A2", inputSourceID: "abc", inputSourceName: "ABC"),
            AppRule(appBundleID: "app.b", appName: "B", inputSourceID: "abc", inputSourceName: "ABC"),
        ]
        let engine = makeEngine()
        try engine.importRules(from: try JSONEncoder().encode(rules))
        XCTAssertEqual(engine.rules.count, 2)
        XCTAssertEqual(Set(engine.rules.map(\.appBundleID)), ["app.a", "app.b"])
    }

    func testImportAcceptsInvalidUUID() throws {
        let json = """
        [{"id":"not-a-uuid","appBundleID":"app.a","appName":"A","inputSourceID":"abc","inputSourceName":"ABC"}]
        """
        let engine = makeEngine()
        XCTAssertNoThrow(try engine.importRules(from: Data(json.utf8)))
        XCTAssertEqual(engine.rules.count, 1)
        XCTAssertNotEqual(engine.rules[0].id, UUID(uuidString: "00000000-0000-0000-0000-000000000000")!)
    }

    func testCorruptedRulesFallBackToDefaults() {
        defaults.set(Data("broken".utf8), forKey: "InputGuard_Rules")
        defaults.set(true, forKey: "InputGuard_HasLoadedDefaultRules")
        let engine = makeEngine()
        XCTAssertFalse(engine.rules.isEmpty)
        XCTAssertNotNil(defaults.data(forKey: "InputGuard_CorruptedRulesBackup"))
    }

    func testConfigureDefaultInputSourceMigratesUntouchedDefaults() {
        let engine = makeEngine()
        engine.configureDefaultInputSource(id: "com.tencent.inputmethod.wetype.pinyin", name: "微信输入法")
        XCTAssertTrue(engine.rules.allSatisfy { $0.inputSourceID == "com.tencent.inputmethod.wetype.pinyin" })
        XCTAssertTrue(engine.rules.allSatisfy { $0.inputSourceName == "微信输入法" })
    }

    func testConfigureDefaultInputSourceKeepsCustomizedRules() {
        let engine = makeEngine()
        let original = engine.rules[0]
        engine.updateRule(AppRule(
            id: original.id,
            appBundleID: original.appBundleID,
            appName: original.appName,
            inputSourceID: "com.apple.keylayout.US",
            inputSourceName: "U.S."
        ))
        engine.configureDefaultInputSource(id: "com.tencent.inputmethod.wetype.pinyin", name: "微信输入法")
        XCTAssertEqual(engine.rules[0].inputSourceID, "com.apple.keylayout.US")
        // 用户定制的规则保持不变，其余仍指向旧默认的规则逐条迁移
        XCTAssertTrue(engine.rules.dropFirst().allSatisfy { $0.inputSourceID == "com.tencent.inputmethod.wetype.pinyin" })
    }

    func testUpdateRuleReplacesExistingRule() {
        let engine = makeEngine()
        let original = engine.rules[0]
        let countBefore = engine.rules.count
        engine.updateRule(AppRule(
            id: original.id,
            appBundleID: original.appBundleID,
            appName: original.appName,
            inputSourceID: "com.tencent.inputmethod.wetype.pinyin",
            inputSourceName: "微信输入法"
        ))
        XCTAssertEqual(engine.rules.count, countBefore)
        XCTAssertEqual(engine.rules[0].inputSourceID, "com.tencent.inputmethod.wetype.pinyin")
    }

    // MARK: - Fallback 迁移与首选输入法

    func testLegacyFallbackKeyIsMigrated() {
        let wetype = "com.tencent.inputmethod.wetype.pinyin"
        defaults.set(wetype, forKey: Constants.legacyFallbackInputSourceKey)
        let engine = makeEngine()
        XCTAssertEqual(engine.fallbackInputSourceID, wetype)
        XCTAssertEqual(defaults.string(forKey: Constants.fallbackInputSourceKey), wetype)
        XCTAssertEqual(engine.preferredInputSourceID, wetype)
    }

    func testNewFallbackKeyTakesPrecedenceOverLegacy() {
        defaults.set("com.apple.keylayout.US", forKey: Constants.fallbackInputSourceKey)
        defaults.set("com.tencent.inputmethod.wetype.pinyin", forKey: Constants.legacyFallbackInputSourceKey)
        let engine = makeEngine()
        XCTAssertEqual(engine.fallbackInputSourceID, "com.apple.keylayout.US")
    }

    func testPreferredInputSourceFallsBackToMostCommonRuleTarget() {
        let engine = makeEngine()
        XCTAssertNil(engine.fallbackInputSourceID)
        engine.configureDefaultInputSource(id: "com.tencent.inputmethod.wetype.pinyin", name: "微信输入法")
        // 无显式默认输入法时取规则中最常见的目标
        XCTAssertEqual(engine.preferredInputSourceID, "com.tencent.inputmethod.wetype.pinyin")
    }
}