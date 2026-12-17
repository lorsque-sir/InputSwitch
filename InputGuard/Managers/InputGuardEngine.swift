import Foundation
import Combine

class InputGuardEngine: ObservableObject {
    @Published var isGuardEnabled: Bool {
        didSet { UserDefaults.standard.set(isGuardEnabled, forKey: Constants.guardEnabledKey) }
    }
    @Published var isLocked: Bool {
        didSet { UserDefaults.standard.set(isLocked, forKey: Constants.lockedEnabledKey) }
    }

    var inputSourceManager: InputSourceManager?
    var onGuardRestored: ((String) -> Void)?
    /// 锁定模式下用户手动切换被拦截时的回调（用于给出提示）
    var onLockBlocked: ((String) -> Void)?

    private var expectedInputSourceID: String?
    private var lastUserSwitchTime: Date = .distantPast
    private var lastProgrammaticSwitchTime: Date = .distantPast
    private var lastUserActivityTime: Date = .distantPast
    private var debounceWorkItem: DispatchWorkItem?

    private let debounceInterval: TimeInterval = 0.15

    init() {
        isGuardEnabled = UserDefaults.standard.object(forKey: Constants.guardEnabledKey) as? Bool ?? true
        isLocked = UserDefaults.standard.object(forKey: Constants.lockedEnabledKey) as? Bool ?? false
    }

    func startGuarding() {
        inputSourceManager?.addInputSourceChangeHandler { [weak self] oldID, newID in
            self?.handleInputSourceChange(from: oldID, to: newID)
        }
    }

    /// 由全局键盘/鼠标事件调用，标记『用户正在主动操作』，避免把用户手动切换误判为系统重置。
    func noteUserActivity() {
        lastUserActivityTime = Date()
    }

    func setExpectedInputSource(_ id: String) {
        expectedInputSourceID = id
        lastProgrammaticSwitchTime = Date()
    }

    func toggleGuard() {
        isGuardEnabled.toggle()
        Logger.shared.log("Guard \(isGuardEnabled ? "enabled" : "disabled")")
    }

    func toggleLock() {
        isLocked.toggle()
        if isLocked, let currentID = inputSourceManager?.currentInputSourceID {
            expectedInputSourceID = currentID
        }
        Logger.shared.log("Lock mode \(isLocked ? "ON" : "OFF"), locked to: \(expectedInputSourceID ?? "none")")
    }

    private func handleInputSourceChange(from oldID: String, to newID: String) {
        guard isGuardEnabled, let expected = expectedInputSourceID, newID != expected else { return }

        let now = Date()
        // 程序化切换产生的回声通知，直接忽略
        if now.timeIntervalSince(lastProgrammaticSwitchTime) < 0.5 { return }

        // 锁定模式最高优先级：任何手动切换都拉回，并给出提示
        if isLocked {
            debounceWorkItem?.cancel()
            restoreInputSource(to: expected)
            onLockBlocked?(expected)
            return
        }

        // 用户主动按键（Fn / ⌃Space / 菜单栏点击等）后的切换：尊重用户选择，更新期望值
        if now.timeIntervalSince(lastUserActivityTime) < 0.35 {
            debounceWorkItem?.cancel()
            expectedInputSourceID = newID
            lastUserSwitchTime = now
            Logger.shared.log("User-initiated switch to \(newID), expectation updated")
            return
        }

        // ADR-0002 时间窗口：用户刚手动切过，不再判定为重置
        if now.timeIntervalSince(lastUserSwitchTime) < 0.3 { return }

        if isLikelySystemReset(from: oldID, to: newID) {
            scheduleRestore(to: expected)
        } else {
            debounceWorkItem?.cancel()
            expectedInputSourceID = newID
            lastUserSwitchTime = now
        }
    }

    private func scheduleRestore(to id: String) {
        debounceWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.restoreInputSource(to: id)
        }
        debounceWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + debounceInterval, execute: item)
    }

    /// 判定为『系统重置』：目标是系统布局且来源不是系统布局。
    /// 用户主动切换已通过 noteUserActivity()/时间窗口在上游排除。
    func isLikelySystemReset(from oldID: String, to newID: String) -> Bool {
        let systemKeyboardIDs = [
            "com.apple.keylayout.ABC",
            "com.apple.keylayout.US",
            "com.apple.keylayout.USExtended",
            "com.apple.inputmethod.ABC",
        ]
        return systemKeyboardIDs.contains(newID) && !systemKeyboardIDs.contains(oldID)
    }

    private func restoreInputSource(to id: String) {
        lastProgrammaticSwitchTime = Date()
        if inputSourceManager?.switchTo(id: id) == true {
            Logger.shared.log("Guard restored input source to: \(id)")
            onGuardRestored?(id)
        }
    }
}
