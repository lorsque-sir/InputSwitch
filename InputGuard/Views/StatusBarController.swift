import AppKit
import SwiftUI

class StatusBarController {
    private var statusItem: NSStatusItem
    private var menu: NSMenu

    private let inputSourceManager: InputSourceManager
    private let ruleEngine: RuleEngine
    private let guardEngine: InputGuardEngine
    private let permissionManager: PermissionManager
    private let updateManager: UpdateManager

    @AppStorage(Constants.menuBarFlagEnabledKey) private var showFlag: Bool = false

    init(
        inputSourceManager: InputSourceManager,
        ruleEngine: RuleEngine,
        guardEngine: InputGuardEngine,
        permissionManager: PermissionManager,
        updateManager: UpdateManager
    ) {
        self.inputSourceManager = inputSourceManager
        self.ruleEngine = ruleEngine
        self.guardEngine = guardEngine
        self.permissionManager = permissionManager
        self.updateManager = updateManager

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu = NSMenu()

        setupStatusItem()
        buildMenu()

        inputSourceManager.addInputSourceChangeHandler { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.updateIcon()
            }
        }
    }

    private func setupStatusItem() {
        if let button = statusItem.button {
            let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
            if let image = NSImage(systemSymbolName: "keyboard.badge.ellipsis", accessibilityDescription: "InputGuard")?
                .withSymbolConfiguration(config) {
                image.isTemplate = true
                button.image = image
            } else {
                button.title = "⌨️"
            }
        }
        statusItem.menu = menu
        updateIcon()
    }

    func updateIcon() {
        guard let button = statusItem.button else { return }

        if showFlag {
            let flagEmoji = flagForInputSource(inputSourceManager.currentInputSourceID)
            button.title = flagEmoji
            button.image = nil
            button.imagePosition = .noImage
        } else {
            button.title = ""
            if let appIcon = NSApp.applicationIconImage {
                let size = NSSize(width: 18, height: 18)
                let resized = NSImage(size: size)
                resized.lockFocus()
                appIcon.draw(in: NSRect(origin: .zero, size: size),
                             from: NSRect(origin: .zero, size: appIcon.size),
                             operation: .sourceOver,
                             fraction: 1.0)
                resized.unlockFocus()
                resized.isTemplate = false
                button.image = resized
                button.imagePosition = .imageOnly
            } else {
                let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
                if let image = NSImage(systemSymbolName: "keyboard.badge.ellipsis", accessibilityDescription: "InputGuard")?
                    .withSymbolConfiguration(config) {
                    image.isTemplate = true
                    button.image = image
                    button.imagePosition = .imageOnly
                } else {
                    button.title = "⌨️"
                }
            }
        }
        buildMenu()
    }

    func refreshMenu() {
        buildMenu()
    }

    private func buildMenu() {
        menu.removeAllItems()

        let currentFlag = flagForInputSource(inputSourceManager.currentInputSourceID)
        let currentItem = NSMenuItem(
            title: "\(currentFlag) \(String(localized: "Current:")) \(inputSourceManager.currentInputSourceName)",
            action: nil,
            keyEquivalent: ""
        )
        currentItem.isEnabled = false
        menu.addItem(currentItem)

        menu.addItem(NSMenuItem.separator())

        let guardItem = NSMenuItem(
            title: guardEngine.isGuardEnabled
                ? String(localized: "Guard: ON")
                : String(localized: "Guard: OFF"),
            action: #selector(toggleGuard),
            keyEquivalent: ""
        )
        guardItem.target = self
        guardItem.state = guardEngine.isGuardEnabled ? .on : .off
        menu.addItem(guardItem)

        let lockItem = NSMenuItem(
            title: guardEngine.isLocked
                ? String(localized: "Lock Mode: ON")
                : String(localized: "Lock Mode: OFF"),
            action: #selector(toggleLock),
            keyEquivalent: ""
        )
        lockItem.target = self
        lockItem.state = guardEngine.isLocked ? .on : .off
        menu.addItem(lockItem)

        menu.addItem(NSMenuItem.separator())

        if !ruleEngine.rules.isEmpty {
            let rulesHeader = NSMenuItem(title: String(localized: "Rules"), action: nil, keyEquivalent: "")
            rulesHeader.isEnabled = false
            menu.addItem(rulesHeader)

            for rule in ruleEngine.rules.prefix(5) {
                let item = NSMenuItem(
                    title: "  \(rule.appName) → \(rule.inputSourceName)",
                    action: nil,
                    keyEquivalent: ""
                )
                item.isEnabled = false
                menu.addItem(item)
            }
            if ruleEngine.rules.count > 5 {
                let more = NSMenuItem(
                    title: String(localized: "  ... and \(ruleEngine.rules.count - 5) more"),
                    action: nil,
                    keyEquivalent: ""
                )
                more.isEnabled = false
                menu.addItem(more)
            }
            menu.addItem(NSMenuItem.separator())
        }

        let settingsItem = NSMenuItem(
            title: String(localized: "Settings..."),
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let checkUpdate = NSMenuItem(
            title: String(localized: "Check for Updates..."),
            action: #selector(checkForUpdates),
            keyEquivalent: ""
        )
        checkUpdate.target = self
        menu.addItem(checkUpdate)

        menu.addItem(NSMenuItem.separator())

        let quitItem = NSMenuItem(
            title: String(localized: "Quit InputGuard"),
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)
    }

    @objc private func toggleGuard() {
        guardEngine.toggleGuard()
        buildMenu()
    }

    @objc private func toggleLock() {
        guardEngine.toggleLock()
        buildMenu()
    }

    @objc private func openSettings() {
        // LSUIElement 应用需要临时切换为 regular 策略才能显示窗口
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)

        if #available(macOS 14.0, *) {
            NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        } else {
            NSApp.sendAction(Selector(("showPreferencesWindow:")), to: nil, from: nil)
        }

        // 监听设置窗口关闭后恢复为 accessory 策略（隐藏 Dock 图标）
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            self.observeSettingsWindowClose()
        }
    }

    private func observeSettingsWindowClose() {
        guard let settingsWindow = NSApp.windows.first(where: {
            $0.isVisible && $0.title.contains("Settings") || $0.title.contains("设置") || $0.identifier?.rawValue.contains("settings") == true
        }) ?? NSApp.windows.first(where: { $0.isVisible && $0 != NSApp.mainWindow }) else {
            return
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: settingsWindow,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            // 检查是否还有其他可见窗口，没有的话恢复 accessory 策略
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                let hasVisibleWindows = NSApp.windows.contains { $0.isVisible && !($0 is NSPanel) }
                if !hasVisibleWindows {
                    NSApp.setActivationPolicy(.accessory)
                }
            }
            NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: settingsWindow)
        }
    }

    @objc private func checkForUpdates() {
        updateManager.checkForUpdates()
    }

    private func flagForInputSource(_ id: String) -> String {
        if id.contains("Chinese") || id.contains("Pinyin") || id.contains("Wubi")
            || id.contains("wetype") || id.contains("sogou") || id.contains("baidu")
            || id.contains("QQInput") || id.contains("SCIM") {
            return "🇨🇳"
        } else if id.contains("Japanese") || id.contains("Kotoeri") {
            return "🇯🇵"
        } else if id.contains("Korean") || id.contains("Hangul") {
            return "🇰🇷"
        } else if id.contains("German") {
            return "🇩🇪"
        } else if id.contains("French") {
            return "🇫🇷"
        } else if id.contains("Spanish") {
            return "🇪🇸"
        } else if id.contains("Portuguese") {
            return "🇵🇹"
        } else if id.contains("Russian") {
            return "🇷🇺"
        } else {
            return "🇺🇸"
        }
    }
}
