import XCTest
@testable import InputGuard

final class RuleEngineTests: XCTestCase {
    override func setUp() {
        super.setUp()
        let ud = UserDefaults.standard
        ud.removeObject(forKey: "InputGuard_Rules")
        ud.removeObject(forKey: "InputGuard_HasLoadedDefaultRules")
        ud.removeObject(forKey: "InputGuard_FallbackInputSourceID")
    }

    func testImportRejectsOversizedFile() {
        let engine = RuleEngine()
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
        let engine = RuleEngine()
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
        let engine = RuleEngine()
        try engine.importRules(from: try JSONEncoder().encode(rules))
        XCTAssertEqual(engine.rules.count, 2)
        XCTAssertEqual(Set(engine.rules.map(\.appBundleID)), ["app.a", "app.b"])
    }

    func testImportAcceptsInvalidUUID() throws {
        let json = """
        [{"id":"not-a-uuid","appBundleID":"app.a","appName":"A","inputSourceID":"abc","inputSourceName":"ABC"}]
        """
        let engine = RuleEngine()
        XCTAssertNoThrow(try engine.importRules(from: Data(json.utf8)))
        XCTAssertEqual(engine.rules.count, 1)
        XCTAssertNotEqual(engine.rules[0].id, UUID(uuidString: "00000000-0000-0000-0000-000000000000")!)
    }

    func testCorruptedRulesFallBackToDefaults() {
        UserDefaults.standard.set(Data("broken".utf8), forKey: "InputGuard_Rules")
        UserDefaults.standard.set(true, forKey: "InputGuard_HasLoadedDefaultRules")
        let engine = RuleEngine()
        XCTAssertFalse(engine.rules.isEmpty)
        XCTAssertNotNil(UserDefaults.standard.data(forKey: "InputGuard_CorruptedRulesBackup"))
    }

    func testConfigureDefaultInputSourceMigratesUntouchedDefaults() {
        let engine = RuleEngine()
        engine.configureDefaultInputSource(id: "com.tencent.inputmethod.wetype.pinyin", name: "微信输入法")
        XCTAssertTrue(engine.rules.allSatisfy { $0.inputSourceID == "com.tencent.inputmethod.wetype.pinyin" })
        XCTAssertTrue(engine.rules.allSatisfy { $0.inputSourceName == "微信输入法" })
    }

    func testConfigureDefaultInputSourceKeepsCustomizedRules() {
        let engine = RuleEngine()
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
        let engine = RuleEngine()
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
}
