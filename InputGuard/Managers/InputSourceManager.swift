import Foundation
import Carbon
import Combine
import AppKit

/// 守护引擎依赖的输入法控制接口，便于在单元测试中注入模拟实现
protocol InputSourceControlling: AnyObject {
    var currentInputSourceID: String { get }
    func refreshCurrentSource()
    @discardableResult
    func switchTo(id inputSourceID: String) -> Bool
    func inputSourceName(for id: String) -> String?
    func isInstalled(id: String) -> Bool
    func addInputSourceChangeHandler(_ handler: @escaping (String, String) -> Void)
}

class InputSourceManager: ObservableObject, InputSourceControlling {
    @Published var currentInputSourceID: String = ""
    @Published var currentInputSourceName: String = ""
    @Published var installedInputSources: [InputSource] = []

    private var distributedObserver: NSObjectProtocol?
    private var enabledObserver: NSObjectProtocol?
    /// 缓存系统输入源列表：TISCreateInputSourceList 开销较大，仅在启用列表变化时重建
    private var cachedTISInputSources: [TISInputSource]?

    private var inputSourceChangeHandlers: [(String, String) -> Void] = []
    /// 合并短时间内的多条系统通知，避免同一次切换触发多次回调
    private var pendingFlush: DispatchWorkItem?
    private var pendingOldID: String?
    private let flushDelay: TimeInterval = 0.15

    func addInputSourceChangeHandler(_ handler: @escaping (String, String) -> Void) {
        inputSourceChangeHandlers.append(handler)
    }

    init() {
        refreshInstalledSources()
        refreshCurrentSource()
    }

    func startObserving() {
        if distributedObserver == nil {
            distributedObserver = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.scheduleFlush()
            }
        }
        if enabledObserver == nil {
            enabledObserver = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.refreshInstalledSources()
                // 启用列表变化后当前输入法也可能变化，统一走一次刷新
                self.scheduleFlush()
            }
        }
    }

    func stopObserving() {
        if let observer = distributedObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            distributedObserver = nil
        }
        if let observer = enabledObserver {
            DistributedNotificationCenter.default().removeObserver(observer)
            enabledObserver = nil
        }
        pendingFlush?.cancel()
        pendingFlush = nil
    }

    /// 系统通知后稍等片刻再读取状态（第三方输入法切换存在时序差异），多次通知合并为一次
    private func scheduleFlush() {
        if pendingOldID == nil {
            pendingOldID = currentInputSourceID
        }
        if pendingFlush != nil {
            return
        }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingFlush = nil
            let oldID = self.pendingOldID ?? self.currentInputSourceID
            self.pendingOldID = nil
            self.refreshCurrentSource()
            let newID = self.currentInputSourceID
            if oldID != newID {
                for handler in self.inputSourceChangeHandlers {
                    handler(oldID, newID)
                }
            }
        }
        pendingFlush = work
        DispatchQueue.main.asyncAfter(deadline: .now() + flushDelay, execute: work)
    }

    func refreshInstalledSources() {
        guard let sourceList = TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource] else {
            return
        }
        cachedTISInputSources = sourceList

        installedInputSources = sourceList.compactMap { source -> InputSource? in
            guard let idRaw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else {
                return nil
            }
            let id = Unmanaged<CFString>.fromOpaque(idRaw).takeUnretainedValue() as String

            let name: String
            if let nameRaw = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) {
                name = Unmanaged<CFString>.fromOpaque(nameRaw).takeUnretainedValue() as String
            } else {
                name = id
            }

            var iconURL: URL? = nil
            if let iconRaw = TISGetInputSourceProperty(source, kTISPropertyIconImageURL) {
                iconURL = Unmanaged<CFURL>.fromOpaque(iconRaw).takeUnretainedValue() as URL
            }

            let inputSource = InputSource(
                id: id,
                localizedName: name,
                iconURL: iconURL,
                tisInputSource: source
            )

            guard inputSource.isSelectCapable, inputSource.isKeyboardInputSource else {
                return nil
            }

            return inputSource
        }
    }

    func refreshCurrentSource() {
        // 优先依据 kTISPropertyInputSourceIsSelected 判断真正激活的输入法。
        // 对 LSUIElement 后台应用，TISCopyCurrentKeyboardInputSource 可能返回
        // 底层键盘布局（如 ABC）而非用户正在使用的第三方输入法。
        // Apple 文档：键盘类别中恰好有一个输入的 isSelected 为 true。
        if let selectedIM = findSelectedInputMethod() {
            updateCurrentFromTIS(selectedIM)
            return
        }

        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return
        }
        updateCurrentFromTIS(source)
    }

    /// 在所有键盘输入源中查找被选中的输入法（非纯键盘布局类型）
    /// Apple 文档：kTISCategoryKeyboardInputSource 中恰好有一个 isSelected=true
    private func findSelectedInputMethod() -> TISInputSource? {
        let allSources: [TISInputSource]
        if let cached = cachedTISInputSources {
            allSources = cached
        } else if let fetched = TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource] {
            cachedTISInputSources = fetched
            allSources = fetched
        } else {
            return nil
        }

        let keyboardCategory = kTISCategoryKeyboardInputSource as String
        let keyboardLayoutType = kTISTypeKeyboardLayout as String

        for source in allSources {
            // 只看键盘类别
            guard let catRaw = TISGetInputSourceProperty(source, kTISPropertyInputSourceCategory) else { continue }
            let cat = Unmanaged<CFString>.fromOpaque(catRaw).takeUnretainedValue() as String
            guard cat == keyboardCategory else { continue }

            // 跳过纯键盘布局，只关注输入法类型
            if let typeRaw = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) {
                let type = Unmanaged<CFString>.fromOpaque(typeRaw).takeUnretainedValue() as String
                if type == keyboardLayoutType { continue }
            }

            // 检查是否被选中（当前激活）
            guard let selectedRaw = TISGetInputSourceProperty(source, kTISPropertyInputSourceIsSelected) else { continue }
            let isSelected = Unmanaged<CFBoolean>.fromOpaque(selectedRaw).takeUnretainedValue() == kCFBooleanTrue

            if isSelected {
                return source
            }
        }

        return nil
    }

    private func updateCurrentFromTIS(_ source: TISInputSource) {
        var newID = currentInputSourceID
        if let idRaw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) {
            newID = Unmanaged<CFString>.fromOpaque(idRaw).takeUnretainedValue() as String
        }
        var newName = currentInputSourceName
        if let nameRaw = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) {
            newName = Unmanaged<CFString>.fromOpaque(nameRaw).takeUnretainedValue() as String
        }
        // 看门狗会周期性刷新，仅在值变化时写入 @Published，避免无谓的 UI 刷新
        if newID != currentInputSourceID {
            currentInputSourceID = newID
        }
        if newName != currentInputSourceName {
            currentInputSourceName = newName
        }
    }

    /// 切换到指定输入法并校验系统实际状态。
    /// 输入法（IME）优先通过与焦点应用一致的 TSM 端口切换，失败时回退 TISSelectInputSource。
    @discardableResult
    func switchTo(id inputSourceID: String) -> Bool {
        var target = installedInputSources.first(where: { $0.id == inputSourceID })
        if target == nil {
            // 缓存可能过期（例如输入法刚安装/启用），刷新后再找一次
            refreshInstalledSources()
            target = installedInputSources.first(where: { $0.id == inputSourceID })
        }
        guard let target else {
            Logger.shared.log("Input source not found: \(inputSourceID)")
            return false
        }

        let beforeID = currentInputSourceID
        if target.isInputMethod {
            let outcome = TSMInputSwitcher.select(target.tisInputSource)
            Logger.shared.log("TSM switch to \(inputSourceID) (before=\(beforeID)): success=\(outcome.success), \(outcome.detail)")
            if outcome.success {
                // 焦点应用处理完消息后 TIS 状态通常已同步；最多等 60ms 再确认
                for _ in 0..<6 {
                    refreshCurrentSource()
                    if currentInputSourceID == inputSourceID {
                        Logger.shared.log("Switched to \(target.localizedName) via TSM")
                        return true
                    }
                    usleep(10_000)
                }
                Logger.shared.log("TSM reported success but TIS state is \(currentInputSourceID), expected \(inputSourceID); trying TIS fallback")
            }
        }

        let status = TISSelectInputSource(target.tisInputSource)
        refreshCurrentSource()
        if status == noErr, currentInputSourceID == inputSourceID {
            Logger.shared.log("Switched to \(target.localizedName) via TIS (before=\(beforeID))")
            return true
        }
        Logger.shared.log("Failed to switch to \(inputSourceID): TIS status=\(status), current=\(currentInputSourceID), before=\(beforeID)")
        return false
    }

    /// 当 TIS 状态已是目标输入法但输入法控制器可能未激活时，再通过 TSM 重申一次（不改变状态，仅修复激活）
    func reassert(id inputSourceID: String) {
        guard let target = installedInputSources.first(where: { $0.id == inputSourceID }), target.isInputMethod else { return }
        let outcome = TSMInputSwitcher.select(target.tisInputSource)
        Logger.shared.log("TSM reassert \(inputSourceID): success=\(outcome.success), \(outcome.detail)")
    }

    func inputSourceName(for id: String) -> String? {
        installedInputSources.first(where: { $0.id == id })?.localizedName
    }

    func isInstalled(id: String) -> Bool {
        installedInputSources.contains(where: { $0.id == id })
    }

    func inputSource(for id: String) -> InputSource? {
        installedInputSources.first(where: { $0.id == id })
    }

    deinit {
        stopObserving()
    }
}