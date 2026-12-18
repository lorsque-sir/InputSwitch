import SwiftUI
import Sparkle

@main
struct InputGuardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // LSUIElement 应用不使用 Settings 场景（在此类应用中不可靠），
        // 设置窗口由 AppDelegate.openSettingsWindow() 通过 NSWindow 手动管理
        Settings {
            EmptyView()
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
    /// 全局引用（@NSApplicationDelegateAdaptor 下 NSApp.delegate 是 SwiftUI 包装器，不可直接强转）
    static private(set) weak var shared: AppDelegate?

    let inputSourceManager = InputSourceManager()
    let appSwitchMonitor = AppSwitchMonitor()
    let ruleEngine = RuleEngine()
    let guardEngine = InputGuardEngine()
    let hotkeyManager = HotkeyManager()
    let permissionManager = PermissionManager()
    let soundManager = SoundManager()
    let notificationManager = NotificationManager()
    let launchAtLoginManager = LaunchAtLoginManager()
    let updateManager = UpdateManager()

    private var statusBarController: StatusBarController?
    private var indicatorController: IndicatorWindowController?

    /// 手动管理的设置窗口（LSUIElement 应用中 SwiftUI Settings 场景不可靠）
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        // 默认规则跟随用户当前选中的输入法（如微信输入法），而非硬编码 ABC
        ruleEngine.configureDefaultInputSource(
            id: inputSourceManager.currentInputSourceID,
            name: inputSourceManager.currentInputSourceName
        )
        ruleEngine.loadRules()
        inputSourceManager.startObserving()
        Logger.shared.log("Application launched: version=\(Constants.appVersion) (\(Constants.buildNumber)), current=\(inputSourceManager.currentInputSourceID), locked=\(guardEngine.isLocked), preferred=\(ruleEngine.preferredInputSourceID ?? "nil")")

        statusBarController = StatusBarController(
            inputSourceManager: inputSourceManager,
            ruleEngine: ruleEngine,
            guardEngine: guardEngine,
            permissionManager: permissionManager,
            updateManager: updateManager
        )

        indicatorController = IndicatorWindowController(inputSourceManager: inputSourceManager)

        setupAppSwitchHandler()
        setupGuardHandler()
        setupHotkey()

        if !permissionManager.isAccessibilityGranted {
            permissionManager.promptForAccessibility()
        }

        appSwitchMonitor.startMonitoring()
    }

    /// 应用重新激活时刷新辅助功能授权状态：
    /// 用户可能在系统设置中直接授权后切回应用，此时设置页需要立即反映最新状态
    func applicationDidBecomeActive(_ notification: Notification) {
        permissionManager.checkAccessibility()
        if permissionManager.isAccessibilityGranted {
            permissionManager.stopPolling()
        } else {
            permissionManager.startPolling()
        }
    }

    /// 用户点击 Dock 图标时打开设置窗口
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            openSettingsWindow()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        Logger.shared.log("Application terminating")
    }

    /// 打开设置窗口（手动 NSWindow + NSHostingView，兼容 LSUIElement）
    /// 使用 async dispatch 确保跳出 NSMenu 事件追踪循环后再显示窗口
    func openSettingsWindow() {
        DispatchQueue.main.async { [self] in
            showOrCreateSettingsWindow()
        }
    }

    private func showOrCreateSettingsWindow() {
        // 如果设置窗口已存在，直接激活
        if let window = settingsWindow {
            NSApp.setActivationPolicy(.regular)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let settingsView = SettingsView()
            .environmentObject(inputSourceManager)
            .environmentObject(ruleEngine)
            .environmentObject(guardEngine)
            .environmentObject(permissionManager)
            .environmentObject(soundManager)
            .environmentObject(notificationManager)
            .environmentObject(launchAtLoginManager)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 480),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "InputGuard Settings"
        window.minSize = NSSize(width: 600, height: 400)
        window.contentView = NSHostingView(rootView: settingsView)
        window.center()
        window.isReleasedWhenClosed = false

        settingsWindow = window

        // 窗口关闭时恢复为 accessory 策略（隐藏 Dock 图标）
        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: window,
            queue: .main
        ) { [weak self] _ in
            self?.settingsWindow = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                let hasVisibleWindows = NSApp.windows.contains { $0.isVisible && !($0 is NSPanel) }
                if !hasVisibleWindows {
                    NSApp.setActivationPolicy(.accessory)
                }
            }
        }

        // 先切换策略，再显示窗口，最后激活应用
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func setupAppSwitchHandler() {
        appSwitchMonitor.onAppSwitch = { [weak self] app in
            guard let self, let bundleID = app.bundleIdentifier else { return }

            if self.guardEngine.isLocked {
                // 锁定模式：忽略按应用切换规则，只确保仍停留在锁定的输入法上
                self.guardEngine.reconcileNow(trigger: .rule)
            } else {
                let targetID: String? = self.ruleEngine.matchRule(for: bundleID)?.inputSourceID
                    ?? self.ruleEngine.fallbackInputSourceID
                if let targetID, !targetID.isEmpty {
                    let targetName = self.inputSourceManager.inputSourceName(for: targetID) ?? targetID
                    let appName = app.localizedName ?? bundleID
                    if self.inputSourceManager.currentInputSourceID != targetID {
                        if self.inputSourceManager.switchTo(id: targetID) {
                            self.guardEngine.setExpectedInputSource(targetID)
                            self.soundManager.playSwitch()
                            self.notificationManager.sendSwitchNotification(to: targetName, app: appName)
                        } else {
                            // 切换失败也把期望值设为规则目标，由守护引擎退避重试
                            Logger.shared.error("Rule switch to \(targetID) for \(bundleID) failed; guard will retry")
                            self.guardEngine.setExpectedInputSource(targetID)
                        }
                    } else {
                        // 状态已是目标输入法，但输入法控制器可能被系统打断而失效；通过 TSM 重申一次以修复激活
                        self.inputSourceManager.reassert(id: targetID)
                        self.guardEngine.setExpectedInputSource(targetID)
                    }
                } else {
                    self.guardEngine.reconcileNow(trigger: .rule)
                }
            }

            // 每次切换应用都显示当前输入法（设置中可关闭）
            if UserDefaults.standard.object(forKey: Constants.indicatorOnAppSwitchEnabledKey) as? Bool ?? true {
                // 应用刚激活时焦点元素可能尚未就绪，稍作延迟再读取 AX 输入框位置
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    guard let self else { return }
                    self.indicatorController?.show(inputSourceName: self.inputSourceManager.currentInputSourceName)
                }
            }
        }
    }

    private func setupGuardHandler() {
        guardEngine.inputSourceManager = inputSourceManager
        guardEngine.onGuardRestored = { [weak self] restoredID in
            guard let self else { return }
            self.soundManager.playSwitch()
            self.notificationManager.sendSwitchNotification(
                to: self.inputSourceManager.inputSourceName(for: restoredID) ?? restoredID,
                app: "Guard"
            )
        }
        guardEngine.onLockBlocked = { [weak self] restoredID in
            guard let self else { return }
            self.notificationManager.sendLockBlockedNotification(
                restoredTo: self.inputSourceManager.inputSourceName(for: restoredID) ?? restoredID
            )
        }
        // 启动时确定期望输入法：优先使用持久化的值；首次运行时锁定模式取配置的首选输入法，否则取当前输入法
        guardEngine.seedExpectedIfNeeded(
            preferredID: ruleEngine.preferredInputSourceID,
            currentID: inputSourceManager.currentInputSourceID
        )
        guardEngine.startGuarding()
    }

    private func setupHotkey() {
        hotkeyManager.onUserActivity = { [weak self] in
            self?.guardEngine.noteUserActivity()
        }
        hotkeyManager.onToggleGuard = { [weak self] in
            self?.guardEngine.toggleGuard()
            self?.statusBarController?.refreshMenu()
        }
        hotkeyManager.startListening()
    }
}
