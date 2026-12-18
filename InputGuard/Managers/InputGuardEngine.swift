import Foundation
import Combine
import Carbon

enum ReconcileTrigger: String {
    case inputSourceChange
    case rule
    case watchdog
    case manual
    case lockMode
    case guardEnabled
}

/// 守护引擎：让系统输入法保持在「期望的输入法」上。
///
/// 旧实现依赖「程序切换后 500ms 内的变化一律视为回声」的启发式，
/// 结果程序刚切到微信输入法后系统立刻把输入法打回 ABC 时，真实重置被当成回声吞掉，
/// 而期望值只存在内存里、切换只试一次，于是界面停在 ABC 且再也不会恢复。
/// 新实现改为统一的对账（reconcile）：
///  - 不再有回声窗口：自己发起的切换也要校验系统实际状态；
///  - 期望值持久化，重启/更新后仍然生效；
///  - 看门狗每 0.5s 对账一次，即使系统通知丢失也能发现偏离；
///  - 失败后指数退避重试（0.25s → 4s 封顶），恢复稳定 1.5s 后才重置重试计数；
///  - 锁定模式下任何偏离期望值的变化都会恢复（包括用户手动切换）；
///  - 非锁定模式：规则要求的目标强制恢复，其余情况仅把「非用户操作导致的回退 ABC」当作系统重置恢复。
class InputGuardEngine: ObservableObject {
    @Published var isGuardEnabled: Bool {
        didSet {
            guard isGuardEnabled != oldValue else { return }
            defaults.set(isGuardEnabled, forKey: Constants.guardEnabledKey)
            Logger.shared.log("Guard \(isGuardEnabled ? "enabled" : "disabled")")
            if isGuardEnabled {
                reconcileNow(trigger: .guardEnabled)
            }
        }
    }

    @Published var isLocked: Bool {
        didSet {
            guard isLocked != oldValue else { return }
            defaults.set(isLocked, forKey: Constants.lockedEnabledKey)
            if isLocked {
                // 锁定目标优先沿用已持久化的期望输入法；从未确定过时才以当前输入法为准
                if expectedInputSourceID == nil, let current = controller?.currentInputSourceID, !current.isEmpty {
                    expectedInputSourceID = current
                    defaults.set(current, forKey: Constants.expectedInputSourceKey)
                }
                resetEpisode()
                Logger.shared.log("Lock mode ON, locked to: \(expectedInputSourceID ?? "none")")
                reconcileNow(trigger: .lockMode)
            } else {
                resetEpisode()
                Logger.shared.log("Lock mode OFF")
            }
        }
    }

    /// 期望保持的输入法（规则/锁定/守护的恢复目标），持久化到 UserDefaults
    @Published private(set) var expectedInputSourceID: String?

    weak var controller: (any InputSourceControlling)?

    /// 兼容旧调用方：设置/读取底层的 InputSourceManager
    var inputSourceManager: InputSourceManager? {
        get { controller as? InputSourceManager }
        set { controller = newValue }
    }

    /// 一次偏离被成功恢复后回调一次（传入期望的输入法 ID）
    var onGuardRestored: ((String) -> Void)?
    /// 锁定模式下因用户手动切换而恢复时回调
    var onLockBlocked: ((String) -> Void)?

    private let defaults: UserDefaults
    private let now: () -> Date

    private var lastUserActivityTime: Date = .distantPast

    // 一次偏离 episode 的状态
    private var deviationStartTime: Date?
    private var stableSince: Date?
    private var restoreAttempts = 0
    private var nextRestoreAttemptTime: Date?
    private var notifiedEpisode = false

    private var watchdogTimer: Timer?
    private var started = false

    let watchdogInterval: TimeInterval = 0.5
    let userActivityWindow: TimeInterval = 0.35
    let stableResetInterval: TimeInterval = 1.5
    let baseRetryDelay: TimeInterval = 0.25
    let maxRetryDelay: TimeInterval = 4.0

    init(defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.now = now
        self.isGuardEnabled = defaults.object(forKey: Constants.guardEnabledKey) as? Bool ?? true
        self.isLocked = defaults.object(forKey: Constants.lockedEnabledKey) as? Bool ?? false
        self.expectedInputSourceID = defaults.string(forKey: Constants.expectedInputSourceKey)
    }

    deinit {
        watchdogTimer?.invalidate()
        watchdogTimer = nil
    }

    /// 期望输入法的显示名（用于设置界面）
    var expectedInputSourceName: String? {
        guard let expectedInputSourceID else { return nil }
        return controller?.inputSourceName(for: expectedInputSourceID) ?? expectedInputSourceID
    }

    // MARK: - Lifecycle

    func startGuarding(startWatchdog: Bool = true) {
        guard let controller else {
            Logger.shared.error("startGuarding called without an input source controller")
            return
        }
        if !started {
            started = true
            controller.addInputSourceChangeHandler { [weak self] oldID, newID in
                self?.handleInputSourceChange(from: oldID, to: newID)
            }
        }
        if startWatchdog {
            startWatchdogTimer()
        }
        reconcileNow(trigger: .manual)
    }

    private func startWatchdogTimer() {
        guard watchdogTimer == nil else { return }
        let timer = Timer(timeInterval: watchdogInterval, repeats: true) { [weak self] _ in
            self?.reconcileNow(trigger: .watchdog)
        }
        RunLoop.main.add(timer, forMode: .common)
        watchdogTimer = timer
        Logger.shared.log("Watchdog started (interval=\(watchdogInterval)s)")
    }

    /// 启动时确定期望输入法：已有持久化值则保留；否则锁定模式优先使用配置的首选输入法（已安装时），非锁定模式使用当前输入法
    func seedExpectedIfNeeded(preferredID: String?, currentID: String) {
        if let existing = expectedInputSourceID, !existing.isEmpty {
            Logger.shared.log("Using persisted expected input source: \(existing)")
            return
        }
        let candidate: String?
        if isLocked {
            if let preferredID, !preferredID.isEmpty, controller?.isInstalled(id: preferredID) == true {
                candidate = preferredID
            } else if !currentID.isEmpty {
                candidate = currentID
            } else {
                candidate = preferredID
            }
        } else {
            candidate = currentID.isEmpty ? preferredID : currentID
        }
        guard let candidate, !candidate.isEmpty else { return }
        expectedInputSourceID = candidate
        defaults.set(candidate, forKey: Constants.expectedInputSourceKey)
        resetEpisode()
        Logger.shared.log("Seeded expected input source: \(candidate) (locked=\(isLocked), current=\(currentID), preferred=\(preferredID ?? "nil"))")
    }

    // MARK: - User actions

    func toggleGuard() {
        isGuardEnabled.toggle()
    }

    func toggleLock() {
        isLocked.toggle()
    }

    func noteUserActivity() {
        lastUserActivityTime = now()
    }

    /// 设置期望输入法并立即对账。即使 ID 未变也会对账（用于切换失败后的重试/恢复）。
    func setExpectedInputSource(_ id: String) {
        guard !id.isEmpty else { return }
        if expectedInputSourceID != id {
            expectedInputSourceID = id
            defaults.set(id, forKey: Constants.expectedInputSourceKey)
            resetEpisode()
            Logger.shared.log("Expected input source set to \(id)")
        }
        reconcileNow(trigger: .rule)
    }

    // MARK: - Change handling

    private func handleInputSourceChange(from oldID: String, to newID: String) {
        guard isGuardEnabled else { return }
        Logger.shared.log("Input source changed: \(oldID) -> \(newID) (expected=\(expectedInputSourceID ?? "nil"), locked=\(isLocked))")
        reconcileNow(trigger: .inputSourceChange)
    }

    /// 系统重置的典型形态：从输入法/非 ABC 布局突然变成纯 ABC 键盘布局
    func isLikelySystemReset(from oldID: String, to newID: String) -> Bool {
        let abcLikeIDs: Set<String> = [
            "com.apple.keylayout.ABC",
            "com.apple.keylayout.US",
            "com.apple.keylayout.USExtended",
            "com.apple.inputmethod.ABC"
        ]
        return abcLikeIDs.contains(newID) && !abcLikeIDs.contains(oldID)
    }

    private func resetEpisode() {
        deviationStartTime = nil
        stableSince = nil
        restoreAttempts = 0
        nextRestoreAttemptTime = nil
        notifiedEpisode = false
    }

    /// 统一对账入口：比较当前输入法与期望输入法，决定接受、恢复或等待退避后重试
    func reconcileNow(trigger: ReconcileTrigger = .manual) {
        guard let controller else { return }
        guard isGuardEnabled else { return }
        let timestamp = now()
        let currentID = controller.currentInputSourceID

        guard let expected = expectedInputSourceID else {
            // 尚未确定期望值：锁定模式下以当前输入法作为锁定目标
            if isLocked, !currentID.isEmpty {
                expectedInputSourceID = currentID
                defaults.set(currentID, forKey: Constants.expectedInputSourceKey)
                Logger.shared.log("Expected input source was nil; adopted current \(currentID) as lock target")
            }
            return
        }

        if currentID == expected {
            // 已回到期望状态：稳定一段时间后重置 episode 与退避计数
            if deviationStartTime != nil || restoreAttempts > 0 || notifiedEpisode || stableSince != nil {
                if let stableSince {
                    if timestamp.timeIntervalSince(stableSince) >= stableResetInterval {
                        Logger.shared.log("Input source stable at \(expected) for \(stableResetInterval)s; clearing retry state")
                        resetEpisode()
                    }
                } else {
                    stableSince = timestamp
                }
            }
            return
        }

        // 当前输入法与期望不一致
        stableSince = nil

        let enforce: Bool
        if isLocked {
            enforce = true
        } else if trigger == .rule {
            enforce = true
        } else {
            let sinceActivity = timestamp.timeIntervalSince(lastUserActivityTime)
            enforce = isLikelySystemReset(from: expected, to: currentID) && sinceActivity >= userActivityWindow
        }

        if !enforce {
            // 用户主动选择（或非系统重置形态）：接受当前输入法为新的期望值
            let previous = expected
            expectedInputSourceID = currentID
            defaults.set(currentID, forKey: Constants.expectedInputSourceKey)
            resetEpisode()
            Logger.shared.log("Adopted input source \(currentID) (was expected \(previous); trigger=\(trigger.rawValue), locked=\(isLocked), sinceUserActivity=\(String(format: "%.2f", timestamp.timeIntervalSince(lastUserActivityTime)))s)")
            return
        }

        if deviationStartTime == nil {
            deviationStartTime = timestamp
            Logger.shared.log("Deviation detected: expected=\(expected), current=\(currentID), trigger=\(trigger.rawValue), locked=\(isLocked), secureInput=\(IsSecureEventInputEnabled())")
        }

        if let next = nextRestoreAttemptTime, timestamp < next {
            return
        }

        performRestore(trigger: trigger, expected: expected, currentID: currentID, controller: controller)
    }

    private func performRestore(trigger: ReconcileTrigger, expected: String, currentID: String, controller: any InputSourceControlling) {
        restoreAttempts += 1
        let attempt = restoreAttempts
        let startedAt = now()
        let switched = controller.switchTo(id: expected)
        let afterID = controller.currentInputSourceID
        let restored = afterID == expected
        let elapsed = now().timeIntervalSince(startedAt)
        Logger.shared.log("Restore attempt \(attempt): expected=\(expected), before=\(currentID), after=\(afterID), switchTo=\(switched), restored=\(restored), trigger=\(trigger.rawValue), locked=\(isLocked), secureInput=\(IsSecureEventInputEnabled()), elapsed=\(String(format: "%.3f", elapsed))s")

        if restored {
            nextRestoreAttemptTime = nil
            stableSince = now()
            if !notifiedEpisode {
                notifiedEpisode = true
                onGuardRestored?(expected)
            }
            if isLocked, trigger == .inputSourceChange {
                onLockBlocked?(expected)
            }
        } else {
            let delay = min(maxRetryDelay, baseRetryDelay * pow(2, Double(attempt - 1)))
            nextRestoreAttemptTime = now().addingTimeInterval(delay)
            Logger.shared.log("Restore attempt \(attempt) failed; retrying in \(String(format: "%.2f", delay))s (expected=\(expected), current=\(afterID))")
        }
    }
}