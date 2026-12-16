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
