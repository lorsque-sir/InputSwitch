import Foundation
import AppKit
import Carbon

class HotkeyManager: ObservableObject {
    var onToggleGuard: (() -> Void)?
    /// 全局键盘活动回调：守护引擎据此区分用户主动切换与系统重置
    var onUserActivity: (() -> Void)?

    private var hotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var globalKeyMonitor: Any?
    private var localKeyMonitor: Any?
    private var fallbackGlobalMonitor: Any?
    private var fallbackLocalMonitor: Any?

    private static let hotkeySignature: OSType = 0x494E4755 // "INGU"

    func startListening() {
        if registerSystemHotkey() {
            // Carbon 热键已接管 ⌘⌥P；仍监听键盘活动用于守护判定
            globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] _ in
                self?.onUserActivity?()
            }
            localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.onUserActivity?()
                return event
            }
        } else {
            // 回退到 NSEvent：使用 keyCode 判断，避免 Caps Lock 改变字符
            fallbackGlobalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.onUserActivity?()
                self?.handleFallbackKey(event)
            }
            fallbackLocalMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.onUserActivity?()
                self?.handleFallbackKey(event)
                return event
            }
        }
    }

    private func registerSystemHotkey() -> Bool {
        let hotkeyID = EventHotKeyID(signature: Self.hotkeySignature, id: 1)
        // 使用虚拟键码而非字符，Caps Lock 开启时同样有效
        let status = RegisterEventHotKey(
            UInt32(kVK_ANSI_P),
            UInt32(cmdKey | optionKey),
            hotkeyID,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef
        )
        guard status == noErr else {
            Logger.shared.log("RegisterEventHotKey failed: \(status), fallback to NSEvent")
            return false
        }

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: OSType(kEventHotKeyPressed)
        )
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let handler: EventHandlerUPP = { _, _, userData in
            guard let userData else { return noErr }
            let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { manager.onToggleGuard?() }
            return noErr
        }
        let installStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            handler,
            1,
            &eventType,
            userData,
            &eventHandlerRef
        )
        guard installStatus == noErr else {
            Logger.shared.log("InstallEventHandler failed: \(installStatus)")
            if let ref = hotKeyRef { UnregisterEventHotKey(ref); hotKeyRef = nil }
            return false
        }
        return true
    }

    private func handleFallbackKey(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == [.command, .option], event.keyCode == UInt16(kVK_ANSI_P) {
            onToggleGuard?()
        }
    }

    func stopListening() {
        [globalKeyMonitor, localKeyMonitor, fallbackGlobalMonitor, fallbackLocalMonitor].forEach { monitor in
            if let monitor { NSEvent.removeMonitor(monitor) }
        }
        globalKeyMonitor = nil
        localKeyMonitor = nil
        fallbackGlobalMonitor = nil
        fallbackLocalMonitor = nil
        if let handler = eventHandlerRef { RemoveEventHandler(handler); eventHandlerRef = nil }
        if let hotKey = hotKeyRef { UnregisterEventHotKey(hotKey); hotKeyRef = nil }
    }

    deinit { stopListening() }
}
