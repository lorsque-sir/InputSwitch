import XCTest
@testable import InputGuard

enum IDs {
    static let abc = "com.apple.keylayout.ABC"
    static let wetype = "com.tencent.inputmethod.wetype.pinyin"
}

final class TestClock {
    var now = Date(timeIntervalSince1970: 1_000_000)
    func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
}

final class MockController: InputSourceControlling {
    var currentInputSourceID: String = IDs.wetype
    var installedIDs: Set<String> = [IDs.abc, IDs.wetype]
    var names: [String: String] = [IDs.abc: "ABC", IDs.wetype: "微信输入法"]
    /// 依次消费；为空时默认切换成功并改变 currentInputSourceID
    var switchResults: [Bool] = []
    var switchCalls: [String] = []
    private var handlers: [(String, String) -> Void] = []

    func refreshCurrentSource() {}
    func inputSourceName(for id: String) -> String? { names[id] ?? id }
    func isInstalled(id: String) -> Bool { installedIDs.contains(id) }
    func addInputSourceChangeHandler(_ handler: @escaping (String, String) -> Void) { handlers.append(handler) }

    @discardableResult
    func switchTo(id: String) -> Bool {
        switchCalls.append(id)
        let succeeded = switchResults.isEmpty ? true : switchResults.removeFirst()
        if succeeded { currentInputSourceID = id }
        return succeeded
    }

    /// 模拟系统通知：先改状态，再回调观察者
    func simulateChange(to newID: String) {
        let old = currentInputSourceID
        currentInputSourceID = newID
        for handler in handlers { handler(old, newID) }
    }
}

final class Harness {
    let suiteName: String
    let defaults: UserDefaults
    let clock = TestClock()
    let controller = MockController()
    let engine: InputGuardEngine

    init(expected: String? = nil, locked: Bool = false, guardEnabled: Bool = true, autoStart: Bool = true, current: String = IDs.wetype) {
        let suite = "InputGuardTests-Engine-\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suite)!
        ud.removePersistentDomain(forName: suite)
        suiteName = suite
        defaults = ud
        controller.currentInputSourceID = current
        if let expected { ud.set(expected, forKey: Constants.expectedInputSourceKey) }
        ud.set(locked, forKey: Constants.lockedEnabledKey)
        ud.set(guardEnabled, forKey: Constants.guardEnabledKey)
        let clock = self.clock
        let engine = InputGuardEngine(defaults: ud, now: { clock.now })
        engine.controller = controller
        self.engine = engine
        if autoStart {
            engine.startGuarding(startWatchdog: false)
        }
    }

    deinit {
        defaults.removePersistentDomain(forName: suiteName)
    }
}

final class InputGuardEngineTests: XCTestCase {
    func testSystemResetDetection() {
        let engine = InputGuardEngine()
        // 从中文输入法切到系统 ABC：视为系统重置
        XCTAssertTrue(engine.isLikelySystemReset(
            from: "com.apple.inputmethod.TCIM",
            to: "com.apple.keylayout.ABC"
        ))
        // 从 ABC 切到中文输入法：用户主动切换，不是重置
        XCTAssertFalse(engine.isLikelySystemReset(
            from: "com.apple.keylayout.ABC",
            to: "com.apple.inputmethod.TCIM"
        ))
        // 两个系统布局之间切换：不是重置
        XCTAssertFalse(engine.isLikelySystemReset(
            from: "com.apple.keylayout.ABC",
            to: "com.apple.keylayout.US"
        ))
        // 相同输入法：不是重置
        XCTAssertFalse(engine.isLikelySystemReset(
            from: "com.apple.inputmethod.TCIM",
            to: "com.apple.inputmethod.TCIM"
        ))
    }

    // MARK: - 回归：程序切换后 500ms 内系统打回 ABC 也必须恢复

    func testLockedModeRestoresWhenSystemResetsRightAfterProgrammaticSwitch() {
        let h = Harness(expected: IDs.wetype, locked: true)
        var restored: [String] = []
        h.engine.onGuardRestored = { restored.append($0) }
        // 程序刚完成一次规则切换（旧实现从这里开始计 500ms 回声窗口）
        h.engine.setExpectedInputSource(IDs.wetype)
        h.clock.advance(0.1)
        // 0.1s 后系统把输入法打回 ABC：旧实现会把它当回声直接 return
        h.controller.simulateChange(to: IDs.abc)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
        XCTAssertEqual(h.engine.expectedInputSourceID, IDs.wetype)
        XCTAssertEqual(h.controller.switchCalls, [IDs.wetype])
        XCTAssertEqual(restored, [IDs.wetype])
    }

    func testLockedModeRestoresEvenAfterRecentUserActivity() {
        let h = Harness(expected: IDs.wetype, locked: true)
        var blocked: [String] = []
        h.engine.onLockBlocked = { blocked.append($0) }
        h.engine.noteUserActivity()
        h.controller.simulateChange(to: IDs.abc)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
        XCTAssertEqual(blocked, [IDs.wetype])
    }

    func testWatchdogRestoresWhenChangeNotificationIsLost() {
        let h = Harness(expected: IDs.wetype, locked: true)
        // 系统静默改了输入法，但没有收到通知
        h.controller.currentInputSourceID = IDs.abc
        h.engine.reconcileNow(trigger: .watchdog)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
        XCTAssertEqual(h.controller.switchCalls, [IDs.wetype])
    }

    // MARK: - 非锁定模式

    func testUnlockedUserSwitchIsAcceptedAndPersisted() {
        let h = Harness(expected: IDs.wetype, locked: false)
        h.engine.noteUserActivity()
        h.clock.advance(0.1)
        h.controller.simulateChange(to: IDs.abc)
        XCTAssertEqual(h.engine.expectedInputSourceID, IDs.abc)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.abc)
        XCTAssertTrue(h.controller.switchCalls.isEmpty)
        XCTAssertEqual(h.defaults.string(forKey: Constants.expectedInputSourceKey), IDs.abc)
    }

    func testUnlockedSystemResetIsRestored() {
        let h = Harness(expected: IDs.wetype, locked: false)
        h.clock.advance(1.0)
        h.controller.simulateChange(to: IDs.abc)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
        XCTAssertEqual(h.engine.expectedInputSourceID, IDs.wetype)
        XCTAssertEqual(h.controller.switchCalls, [IDs.wetype])
    }

    func testUnlockedResetWithinUserActivityWindowIsAccepted() {
        let h = Harness(expected: IDs.wetype, locked: false)
        h.engine.noteUserActivity()
        h.clock.advance(0.1)
        h.controller.simulateChange(to: IDs.abc)
        XCTAssertEqual(h.engine.expectedInputSourceID, IDs.abc)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.abc)
        XCTAssertTrue(h.controller.switchCalls.isEmpty)
    }

    func testRuleTriggerForcesRestoreEvenWithRecentUserActivity() {
        let h = Harness(expected: IDs.wetype, locked: false)
        h.engine.noteUserActivity()
        // 当前状态被改成 ABC，但期望值不变（同一规则目标）：仍应强制恢复
        h.controller.currentInputSourceID = IDs.abc
        h.engine.setExpectedInputSource(IDs.wetype)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
        XCTAssertEqual(h.controller.switchCalls, [IDs.wetype])
    }

    func testGuardDisabledDoesNotInterfereAndReenableRestores() {
        let h = Harness(expected: IDs.wetype, locked: true)
        h.engine.isGuardEnabled = false
        h.controller.simulateChange(to: IDs.abc)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.abc)
        XCTAssertTrue(h.controller.switchCalls.isEmpty)
        XCTAssertEqual(h.defaults.bool(forKey: Constants.guardEnabledKey), false)
        h.engine.isGuardEnabled = true
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
        XCTAssertEqual(h.controller.switchCalls, [IDs.wetype])
    }

    // MARK: - 重试退避与恢复

    func testRetryBackoffAndRecovery() {
        let h = Harness(expected: IDs.wetype, locked: true)
        h.controller.switchResults = [false, false, false, true]
        h.controller.simulateChange(to: IDs.abc)
        XCTAssertEqual(h.controller.switchCalls.count, 1)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.abc)

        // 0.1s 后仍在 0.25s 退避窗口内，不重试
        h.clock.advance(0.1)
        h.engine.reconcileNow(trigger: .watchdog)
        XCTAssertEqual(h.controller.switchCalls.count, 1)

        // 到 0.25s：第二次尝试，失败后下次退避 0.5s
        h.clock.advance(0.15)
        h.engine.reconcileNow(trigger: .watchdog)
        XCTAssertEqual(h.controller.switchCalls.count, 2)

        h.clock.advance(0.3)
        h.engine.reconcileNow(trigger: .watchdog)
        XCTAssertEqual(h.controller.switchCalls.count, 2)

        h.clock.advance(0.2)
        h.engine.reconcileNow(trigger: .watchdog)
        XCTAssertEqual(h.controller.switchCalls.count, 3)

        // 第三次失败后下次退避 1.0s；到时第四次尝试成功
        h.clock.advance(0.9)
        h.engine.reconcileNow(trigger: .watchdog)
        XCTAssertEqual(h.controller.switchCalls.count, 3)
        h.clock.advance(0.1)
        h.engine.reconcileNow(trigger: .watchdog)
        XCTAssertEqual(h.controller.switchCalls.count, 4)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
    }

    func testRetryDelayIsCappedAtFourSeconds() {
        let h = Harness(expected: IDs.wetype, locked: true)
        h.controller.switchResults = Array(repeating: false, count: 12)
        h.controller.simulateChange(to: IDs.abc)
        XCTAssertEqual(h.controller.switchCalls.count, 1)
        // 第 n 次失败后的退避：0.25, 0.5, 1, 2, 4, 4, ...
        let delays: [TimeInterval] = [0.25, 0.5, 1.0, 2.0, 4.0, 4.0]
        for (index, delay) in delays.enumerated() {
            h.clock.advance(delay - 0.01)
            h.engine.reconcileNow(trigger: .watchdog)
            XCTAssertEqual(h.controller.switchCalls.count, index + 1, "retry \(index + 1) fired before its backoff elapsed")
            h.clock.advance(0.01)
            h.engine.reconcileNow(trigger: .watchdog)
            XCTAssertEqual(h.controller.switchCalls.count, index + 2, "retry \(index + 1) did not fire at its backoff deadline")
        }
    }

    func testRestoreCallbackFiresOncePerEpisodeAndResetsAfterStablePeriod() {
        let h = Harness(expected: IDs.wetype, locked: true)
        var restored: [String] = []
        h.engine.onGuardRestored = { restored.append($0) }
        h.controller.switchResults = [true, false, true]
        h.controller.simulateChange(to: IDs.abc)
        XCTAssertEqual(restored.count, 1)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)

        // 恢复成功 0.1s 后系统再次打回 ABC：尚未稳定 1.5s，仍属于同一 episode
        h.clock.advance(0.1)
        h.controller.simulateChange(to: IDs.abc)
        // 第二次尝试失败（attempt 计数延续），下次退避 0.5s
        XCTAssertEqual(h.controller.switchCalls.count, 2)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.abc)
        h.clock.advance(0.5)
        h.engine.reconcileNow(trigger: .watchdog)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
        XCTAssertEqual(h.controller.switchCalls.count, 3)
        // 同一 episode 不重复回调
        XCTAssertEqual(restored.count, 1)

        // 稳定 1.5s 后 episode 与退避状态重置
        h.clock.advance(1.5)
        h.engine.reconcileNow(trigger: .watchdog)
        h.clock.advance(0.1)
        h.controller.simulateChange(to: IDs.abc)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
        XCTAssertEqual(restored.count, 2)
    }

    func testStablePeriodResetsBackoffWithoutFurtherFailures() {
        let h = Harness(expected: IDs.wetype, locked: true)
        h.controller.switchResults = [false, false]
        h.controller.simulateChange(to: IDs.abc)
        h.clock.advance(0.25)
        h.engine.reconcileNow(trigger: .watchdog)
        XCTAssertEqual(h.controller.switchCalls.count, 2)
        // 系统自行回到期望输入法
        h.clock.advance(0.1)
        h.controller.simulateChange(to: IDs.wetype)
        h.clock.advance(1.5)
        h.engine.reconcileNow(trigger: .watchdog)
        // 再次偏离时立即尝试（若未重置，则要等 1.0s 退避）
        h.clock.advance(0.1)
        h.controller.simulateChange(to: IDs.abc)
        XCTAssertEqual(h.controller.switchCalls.count, 3)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
    }

    // MARK: - 持久化、启动 seed、锁定目标

    func testExpectedInputSourcePersistsAcrossRestart() {
        let h = Harness(expected: IDs.abc, locked: true)
        h.engine.setExpectedInputSource(IDs.wetype)
        XCTAssertEqual(h.defaults.string(forKey: Constants.expectedInputSourceKey), IDs.wetype)
        let restarted = InputGuardEngine(defaults: h.defaults, now: { h.clock.now })
        XCTAssertEqual(restarted.expectedInputSourceID, IDs.wetype)
        XCTAssertTrue(restarted.isLocked)
        XCTAssertTrue(restarted.isGuardEnabled)
    }

    func testSeedWhenLockedUsesPreferredInstalledInputMethod() {
        let h = Harness(expected: nil, locked: true, autoStart: false, current: IDs.abc)
        h.engine.seedExpectedIfNeeded(preferredID: IDs.wetype, currentID: IDs.abc)
        XCTAssertEqual(h.engine.expectedInputSourceID, IDs.wetype)
        XCTAssertEqual(h.defaults.string(forKey: Constants.expectedInputSourceKey), IDs.wetype)
        h.engine.startGuarding(startWatchdog: false)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
        XCTAssertEqual(h.controller.switchCalls, [IDs.wetype])
    }

    func testSeedWhenLockedFallsBackToCurrentIfPreferredMissing() {
        let h = Harness(expected: nil, locked: true, autoStart: false, current: IDs.abc)
        h.engine.seedExpectedIfNeeded(preferredID: "com.example.not-installed", currentID: IDs.abc)
        XCTAssertEqual(h.engine.expectedInputSourceID, IDs.abc)
    }

    func testSeedKeepsPersistedExpectedValue() {
        let h = Harness(expected: IDs.wetype, locked: true, autoStart: false, current: IDs.abc)
        h.engine.seedExpectedIfNeeded(preferredID: IDs.abc, currentID: IDs.abc)
        XCTAssertEqual(h.engine.expectedInputSourceID, IDs.wetype)
    }

    func testSeedWhenUnlockedUsesCurrentInputSource() {
        let h = Harness(expected: nil, locked: false, autoStart: false, current: IDs.abc)
        h.engine.seedExpectedIfNeeded(preferredID: IDs.wetype, currentID: IDs.abc)
        XCTAssertEqual(h.engine.expectedInputSourceID, IDs.abc)
        XCTAssertEqual(h.defaults.string(forKey: Constants.expectedInputSourceKey), IDs.abc)
    }

    func testToggleLockKeepsExistingExpectedTargetAndRestores() {
        let h = Harness(expected: IDs.wetype, locked: false)
        // 当前漂移到 ABC，但期望值仍为微信输入法；用户此时打开锁定
        h.controller.currentInputSourceID = IDs.abc
        h.engine.noteUserActivity()
        h.engine.toggleLock()
        XCTAssertTrue(h.engine.isLocked)
        XCTAssertEqual(h.engine.expectedInputSourceID, IDs.wetype)
        XCTAssertEqual(h.controller.currentInputSourceID, IDs.wetype)
        XCTAssertEqual(h.defaults.bool(forKey: Constants.lockedEnabledKey), true)
    }

    func testToggleLockFirstTimeUsesCurrentInputSourceAsTarget() {
        let h = Harness(expected: nil, locked: false, autoStart: false, current: IDs.wetype)
        h.engine.toggleLock()
        XCTAssertEqual(h.engine.expectedInputSourceID, IDs.wetype)
        XCTAssertEqual(h.defaults.string(forKey: Constants.expectedInputSourceKey), IDs.wetype)
    }

    func testExpectedInputSourceNameUsesControllerLocalizedName() {
        let h = Harness(expected: IDs.wetype, locked: true)
        XCTAssertEqual(h.engine.expectedInputSourceName, "微信输入法")
        h.controller.simulateChange(to: IDs.abc)
        // 即使当前被系统切到 ABC，设置页显示的锁定目标仍是微信输入法
        XCTAssertEqual(h.engine.expectedInputSourceName, "微信输入法")
        XCTAssertEqual(h.engine.expectedInputSourceID, IDs.wetype)
    }
}