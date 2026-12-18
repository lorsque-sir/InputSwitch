import AppKit
import Carbon
import Darwin

/// 通过与系统「输入法」菜单相同的方式切换输入法：
/// 通过焦点应用的 Text Services Manager 端口（消息 7）请求它自己切换。
///
/// 背景：macOS 26 上从没有键盘焦点的后台进程直接调用 TISSelectInputSource 切入第三方输入法时，
/// 输入源状态会立刻变成新输入法，但 IMKInputController 可能在 1–8ms 后被系统 deactivate，
/// 导致菜单栏显示新输入法、实际按键仍按拉丁键盘处理，且再切也切不过去。
/// 改由焦点应用自己的 TSM 端口切换，与手动点菜单栏输入法菜单一致，可避免该竞态。
///
/// 这些符号为私有 API，运行时用 dlsym 解析；任何一个不可用或请求失败都返回失败，由调用方回退到 TIS。
enum TSMInputSwitcher {
    struct Outcome {
        let success: Bool
        let detail: String
    }

    private static let rtldDefault = UnsafeMutableRawPointer(bitPattern: -2)

    private typealias KeyFocusFn = @convention(c) (
        UnsafeMutablePointer<ProcessSerialNumber>,
        UnsafeMutablePointer<DarwinBoolean>
    ) -> Int32
    private typealias PSNToPIDFn = @convention(c) (
        UnsafePointer<ProcessSerialNumber>,
        UnsafeMutablePointer<pid_t>
    ) -> OSStatus
    private typealias RemotePortFn = @convention(c) (
        CFAllocator?, CFString, pid_t
    ) -> Unmanaged<CFMessagePort>?
    private typealias FlattenFn = @convention(c) (
        TISInputSource,
        UnsafeMutablePointer<Unmanaged<AnyObject>?>
    ) -> DarwinBoolean

    private static func symbol<T>(_ name: String, _ type: T.Type) -> T? {
        dlsym(rtldDefault, name).map { unsafeBitCast($0, to: T.self) }
    }

    private static let keyFocusFn: KeyFocusFn? = symbol("CPSGetKeyFocusProcess", KeyFocusFn.self)
    private static let psnToPIDFn: PSNToPIDFn? = symbol("GetProcessPID", PSNToPIDFn.self)
    private static let remotePortFn: RemotePortFn? = symbol("CFMessagePortCreatePerProcessRemote", RemotePortFn.self)
    private static let flattenFn: FlattenFn? = symbol("_CreateFlattenedInputSource", FlattenFn.self)

    /// CPSGetKeyFocusProcess 需要与 window server 建立连接
    private static let applicationConnection: Void = {
        _ = NSApplication.shared
    }()

    static var isAvailable: Bool {
        keyFocusFn != nil && psnToPIDFn != nil && remotePortFn != nil && flattenFn != nil
    }

    static func select(_ source: TISInputSource) -> Outcome {
        guard let keyFocus = keyFocusFn, let psnToPID = psnToPIDFn,
              let remotePort = remotePortFn, let flatten = flattenFn else {
            return Outcome(success: false, detail: "TSM symbols unavailable")
        }
        _ = applicationConnection

        var psn = ProcessSerialNumber()
        var ignored: DarwinBoolean = false
        var pid: pid_t = -1
        guard keyFocus(&psn, &ignored) == 0, psnToPID(&psn, &pid) == noErr, pid > 0 else {
            return Outcome(success: false, detail: "no key focus process")
        }
        // 焦点在 InputGuard 自己（例如设置窗口）时不能同步给自己发端口消息，否则会等待超时
        if pid == getpid() {
            return Outcome(success: false, detail: "key focus is InputGuard itself (pid \(pid))")
        }

        var flatRef: Unmanaged<AnyObject>?
        guard flatten(source, &flatRef).boolValue, let flat = flatRef?.takeRetainedValue() else {
            return Outcome(success: false, detail: "flatten input source failed")
        }
        let request = ["tsmInputSourceSelectedInpSrcKey": flat] as CFDictionary
        guard
            let data = CFPropertyListCreateData(nil, request, .xmlFormat_v1_0, 0, nil)?.takeRetainedValue(),
            let port = remotePort(nil, "com.apple.tsm.portname" as CFString, pid)?.takeRetainedValue()
        else {
            return Outcome(success: false, detail: "cannot create TSM request for pid \(pid)")
        }

        // 同步等待，保证返回时焦点应用已完成切换；0.3s 上限避免目标应用无响应时卡住
        var reply: Unmanaged<CFData>?
        let status = CFMessagePortSendRequest(port, 7, data, 0.3, 0.3, CFRunLoopMode.defaultMode.rawValue, &reply)
        guard status == kCFMessagePortSuccess else {
            return Outcome(success: false, detail: "TSM send failed for pid \(pid): \(status)")
        }
        if let replyData = reply?.takeRetainedValue(),
           let dict = CFPropertyListCreateWithData(nil, replyData, 0, nil, nil)?.takeRetainedValue() as? [String: Any],
           let error = dict["tsmInputModeReplyToServerErrorKey"] as? Int,
           error != 0 {
            return Outcome(success: false, detail: "TSM reply error \(error) from pid \(pid)")
        }
        return Outcome(success: true, detail: "TSM selected in focused app pid \(pid)")
    }
}