import SwiftUI
import Sparkle

@main
struct InputGuardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
                .environmentObject(appDelegate.inputSourceManager)
                .environmentObject(appDelegate.ruleEngine)
                .environmentObject(appDelegate.guardEngine)
                .environmentObject(appDelegate.permissionManager)
                .environmentObject(appDelegate.soundManager)
                .environmentObject(appDelegate.notificationManager)
                .environmentObject(appDelegate.launchAtLoginManager)
        }
    }
}

class AppDelegate: NSObject, NSApplicationDelegate {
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

    func applicationDidFinishLaunching(_ notification: Notification) {
        ruleEngine.loadRules()
        inputSourceManager.startObserving()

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

    private func setupAppSwitchHandler() {
        appSwitchMonitor.onAppSwitch = { [weak self] app in
            guard let self, let bundleID = app.bundleIdentifier else { return }

            if let rule = self.ruleEngine.matchRule(for: bundleID) {
                let targetID = rule.inputSourceID
                if self.inputSourceManager.currentInputSourceID != targetID {
                    if self.inputSourceManager.switchTo(id: targetID) {
                        self.guardEngine.setExpectedInputSource(targetID)
                        self.soundManager.playSwitch()
                        self.notificationManager.sendSwitchNotification(
                            to: self.inputSourceManager.inputSourceName(for: targetID) ?? targetID,
                            app: app.localizedName ?? bundleID
                        )
                    }
                } else {
                    self.guardEngine.setExpectedInputSource(targetID)
                }
            } else if let fallbackID = self.ruleEngine.fallbackInputSourceID {
                if self.inputSourceManager.currentInputSourceID != fallbackID {
                    if self.inputSourceManager.switchTo(id: fallbackID) {
                        self.guardEngine.setExpectedInputSource(fallbackID)
                        self.soundManager.playSwitch()
                        self.notificationManager.sendSwitchNotification(
                            to: self.inputSourceManager.inputSourceName(for: fallbackID) ?? fallbackID,
                            app: app.localizedName ?? bundleID
                        )
                    }
                } else {
                    self.guardEngine.setExpectedInputSource(fallbackID)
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
        guardEngine.startGuarding()
    }

    private func setupHotkey() {
        hotkeyManager.onToggleGuard = { [weak self] in
            self?.guardEngine.toggleGuard()
            self?.statusBarController?.refreshMenu()
        }
        hotkeyManager.startListening()
    }
}
