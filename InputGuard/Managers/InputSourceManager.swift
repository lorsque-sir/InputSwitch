import Foundation
import Carbon
import Combine
import AppKit

class InputSourceManager: ObservableObject {
    @Published var currentInputSourceID: String = ""
    @Published var currentInputSourceName: String = ""
    @Published var installedInputSources: [InputSource] = []

    private var distributedObserver: NSObjectProtocol?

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
            // 延迟短暂时间确保系统输入法状态完全更新
            // 第三方输入法（如微信输入法）切换时可能存在时序差异
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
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

        DistributedNotificationCenter.default().addObserver(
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
    }

    func refreshInstalledSources() {
        guard let sourceList = TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource] else {
            return
        }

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
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return
        }

        // 检查 TISCopyCurrentKeyboardInputSource 返回的类型
        // 如果是纯键盘布局（kTISTypeKeyboardLayout），可能存在第三方输入法已激活
        // 但 API 返回了底层键盘布局的情况（macOS 已知行为）
        if let typeRaw = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) {
            let sourceType = Unmanaged<CFString>.fromOpaque(typeRaw).takeUnretainedValue() as String
            if sourceType == (kTISTypeKeyboardLayout as String) {
                // 当前返回的是纯键盘布局，检查是否有被选中的输入法
                if let selectedIM = findSelectedInputMethod() {
                    updateCurrentFromTIS(selectedIM)
                    return
                }
            }
        }

        updateCurrentFromTIS(source)
    }

    /// 在所有键盘输入源中查找被选中的输入法（非纯键盘布局类型）
    /// Apple 文档：kTISCategoryKeyboardInputSource 中恰好有一个 isSelected=true
    private func findSelectedInputMethod() -> TISInputSource? {
        guard let allSources = TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource] else {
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
