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

    @AppStorage(Constants.menuBarFlagEnabledKey) private var showFlag: Bool = false {
        didSet { updateIcon() }
    }
    /// 菜单中展示的应用图标只需缩放一次，避免每次输入法变化重复 lockFocus/draw
    private var cachedAppIcon: NSImage?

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
                if cachedAppIcon == nil {
                    let size = NSSize(width: 18, height: 18)
                    let resized = NSImage(size: size)
                    resized.lockFocus()
                    appIcon.draw(in: NSRect(origin: .zero, size: size),
                                 from: NSRect(origin: .zero, size: appIcon.size),
                                 operation: .sourceOver,
                                 fraction: 1.0)
                    resized.unlockFocus()
                    resized.isTemplate = false
                    cachedAppIcon = resized
                }
                button.image = cachedAppIcon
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
        // 构建菜单时主动刷新，避免缓存到过期的输入法（如误显示 ABC）
        inputSourceManager.refreshCurrentSource()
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
                    title: String(format: String(localized: "  ... and %d more"), ruleEngine.rules.count - 5),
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
        // 通过 static 引用调用（@NSApplicationDelegateAdaptor 下 NSApp.delegate 不可强转为 AppDelegate）
        DispatchQueue.main.async {
            AppDelegate.shared?.openSettingsWindow()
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
