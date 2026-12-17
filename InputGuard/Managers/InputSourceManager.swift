import Foundation
import Carbon
import Combine
import AppKit

class InputSourceManager: ObservableObject {
    @Published var currentInputSourceID: String = ""
    @Published var currentInputSourceName: String = ""
    @Published var installedInputSources: [InputSource] = []

    private var distributedObserver: NSObjectProtocol?
    private var enabledObserver: NSObjectProtocol?
    /// 缓存系统输入源列表：TISCreateInputSourceList 开销较大，仅在启用列表变化时重建
    private var cachedTISInputSources: [TISInputSource]?

    private var inputSourceChangeHandlers: [(String, String) -> Void] = []

    func addInputSourceChangeHandler(_ handler: @escaping (String, String) -> Void) {
        inputSourceChangeHandlers.append(handler)
    }

    init() {
        refreshInstalledSources()
        refreshCurrentSource()
    }

    func startObserving() {
        distributedObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // 延迟确保系统输入法状态完全更新
            // 第三方输入法（如微信输入法）切换时存在明显时序差异，0.05s 偏短
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                guard let self else { return }
                let oldID = self.currentInputSourceID
                self.refreshCurrentSource()
                let newID = self.currentInputSourceID
                if oldID != newID {
                    for handler in self.inputSourceChangeHandlers {
                        handler(oldID, newID)
                    }
                }
            }
        }

        enabledObserver = DistributedNotificationCenter.default().addObserver(
            forName: NSNotification.Name(kTISNotifyEnabledKeyboardInputSourcesChanged as String),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshInstalledSources()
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
        if let idRaw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) {
            currentInputSourceID = Unmanaged<CFString>.fromOpaque(idRaw).takeUnretainedValue() as String
        }

        if let nameRaw = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) {
            currentInputSourceName = Unmanaged<CFString>.fromOpaque(nameRaw).takeUnretainedValue() as String
        }
    }

    @discardableResult
    func switchTo(id inputSourceID: String) -> Bool {
        guard let target = installedInputSources.first(where: { $0.id == inputSourceID }) else {
            Logger.shared.log("Input source not found: \(inputSourceID)")
            return false
        }

        let status = TISSelectInputSource(target.tisInputSource)
        if status == noErr {
            Logger.shared.log("Switched to: \(target.localizedName)")
            refreshCurrentSource()
            return true
        } else {
            Logger.shared.log("Failed to switch to \(target.localizedName), error: \(status)")
            return false
        }
    }

    func inputSourceName(for id: String) -> String? {
        installedInputSources.first(where: { $0.id == id })?.localizedName
    }

    func inputSource(for id: String) -> InputSource? {
        installedInputSources.first(where: { $0.id == id })
    }

    deinit {
        stopObserving()
    }
}
