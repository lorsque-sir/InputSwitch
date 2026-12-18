InputGuard 开发方案

1. 同类工具架构调研：InputSwitcher 的设计参考

通过公开资料和产品调研，了解到同类工具的技术栈和架构如下：

技术栈: Swift + SwiftUI + AppKit + Carbon (TIS APIs) + Combine
构建环境: Xcode 27, Swift 6.3, 最低支持 macOS 14.0, Universal Binary (x86_64 + arm64)
应用类型: LSUIElement = true（无 Dock 图标的菜单栏应用）

核心类结构（基于公开信息与行为观察推测）:





InputSourceManager — 封装 Carbon TIS API，管理输入法的读取/切换



WindowWatcher — 监听活跃应用切换（NSWorkspace 通知）



RuleEngine — 按应用匹配输入法规则



GlobalHotkeyManager — 全局快捷键（Command+Option+P 暂停/恢复）



MenuBarIndicatorController — 菜单栏图标和菜单管理



InputSourceIndicatorController — 浮动输入法指示器



SoundEffectManager — 音效反馈



LaunchAtLoginManager — 开机自启（ServiceManagement）



PermissionsManager — 辅助功能权限检查



RulesExportManager — JSON 规则导入导出



EntitlementManager — Pro 功能门控



UpdateManager — Sparkle 自动更新

核心 macOS API（基于公开文档整理）:





TISCopyCurrentKeyboardInputSource() — 获取当前输入法



TISCreateInputSourceList() — 列出所有可用输入法



TISSelectInputSource() — 程序化切换输入法



TISGetInputSourceProperty() + kTISPropertyInputSourceID — 获取输入法标识



kTISNotifySelectedKeyboardInputSourceChanged — 输入法变更通知



NSWorkspace.didActivateApplicationNotification — 应用激活通知



NSEvent.addGlobalMonitorForEvents(matching:) — 全局事件监听



AXIsProcessTrusted() — 辅助功能权限



2. InputGuard 的差异化定位

InputSwitcher 仅在应用切换时设置输入法；InputGuard 额外增加输入法守护模式，实时监控系统是否私自重置输入法并自动恢复。







维度



InputSwitcher



InputGuard（计划）





按应用切换



有



有





防重置守护



无



核心差异化功能





输入法锁定



无



支持锁定某个输入法





规则数量



免费 3 条，Pro 无限



全部免费无限制





付费模式



Creem License Key



暂不做，后续决定





自动更新



Sparkle



Sparkle





系统通知



有（可选）



有（可选）





深色模式



有



有（SwiftUI 原生）





多语言



10 语言



Phase 1: 中英文，后续扩展



3. 项目架构设计

3.1 Xcode 项目结构

InputGuard/
  InputGuardApp.swift          # SwiftUI App 入口
  Models/
    AppRule.swift               # 应用 -> 输入法规则模型
    InputSource.swift           # 输入法封装模型
  Managers/
    InputSourceManager.swift    # Carbon TIS API 封装（核心）
    AppSwitchMonitor.swift      # 应用切换监听器
    InputGuardEngine.swift      # 输入法守护引擎（防重置核心）
    RuleEngine.swift            # 规则匹配引擎
    HotkeyManager.swift         # 全局快捷键管理
    LaunchAtLoginManager.swift  # 开机自启管理
    SoundManager.swift          # 音效管理
    PermissionManager.swift     # 权限管理
    NotificationManager.swift   # 系统通知管理（新增）
    UpdateManager.swift         # Sparkle 自动更新管理（新增）
  Views/
    MenuBarView.swift           # 菜单栏图标 + 下拉菜单
    SettingsView.swift          # 设置窗口（主面板）
    RuleListView.swift          # 规则列表
    AddRuleView.swift           # 添加/编辑规则
    GeneralSettingsView.swift   # 通用设置
    GuardSettingsView.swift     # 守护模式设置
    NotificationSettingsView.swift # 通知设置（新增）
    IndicatorView.swift         # 浮动输入法指示器
    OnboardingView.swift        # 首次使用引导
    AboutView.swift             # 关于页面（含检查更新按钮）（新增）
  Utilities/
    Logger.swift                # 日志工具
    Constants.swift             # 常量定义
  Resources/
    Assets.xcassets             # 图标和图片资源（含 Dark Mode 色板）
    Localizable.xcstrings       # 多语言字符串（Phase 1: 中/英）
    Sounds/                     # 音效文件

3.2 核心模块详细设计

模块 A: InputSourceManager（输入法管理器）

封装 Carbon TIS* API，提供 Swift 友好接口：

import Carbon

class InputSourceManager: ObservableObject {
    @Published var currentInputSource: InputSource?
    @Published var installedInputSources: [InputSource] = []

    // 获取当前输入法
    func getCurrentInputSource() -> InputSource?
    // 列出所有可用输入法
    func listInputSources() -> [InputSource]
    // 切换到指定输入法
    func switchTo(_ inputSource: InputSource) -> Bool
    // 监听输入法变更通知
    func startObserving()
    func stopObserving()
}

关键 API 调用链：





TISCreateInputSourceList(nil, false) -> 获取可选输入法列表



TISGetInputSourceProperty(source, kTISPropertyInputSourceID) -> 获取输入法 ID



TISSelectInputSource(source) -> 切换输入法



DistributedNotificationCenter.default().addObserver(forName: kTISNotifySelectedKeyboardInputSourceChanged) -> 监听变更

模块 B: AppSwitchMonitor（应用切换监听器）

监听 macOS 应用激活事件：

class AppSwitchMonitor: ObservableObject {
    @Published var activeApp: NSRunningApplication?

    func startMonitoring() {
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, ...
        )
    }
}

模块 C: InputGuardEngine（输入法守护引擎 — 核心差异化）

这是区别于 InputSwitcher 的核心创新：

class InputGuardEngine: ObservableObject {
    @Published var isGuardEnabled: Bool = true
    @Published var guardedInputSourceID: String?  // 被守护的输入法
    @Published var isLocked: Bool = false          // 是否锁定模式

    // 核心逻辑：当检测到输入法被系统私自切换时，自动切回
    func handleUnexpectedSwitch(from expected: String, to actual: String) {
        // 1. 判断是否为用户主动切换（通过时间窗口 + 事件来源判断）
        // 2. 如果是系统自动重置，立即切回 expected
        // 3. 记录日志供调试
    }
}

防重置核心逻辑（v1.0.11 起；完整决策见 ADR-0002 / ADR-0006 / ADR-0007）:

- 监听 kTISNotifySelectedKeyboardInputSourceChanged 通知，并以 0.5s 看门狗兜底丢失的通知
- 统一 reconcileNow(trigger:) 状态机：对比当前输入法与持久化的期望输入法（InputGuard_ExpectedInputSource）
- 锁定模式：任何偏离立即恢复；非锁定模式：规则目标强制恢复，输入源变更仅在疑似系统重置（IME → ABC/US 布局）且距用户活动 ≥350ms 时恢复，否则采纳当前值
- 恢复失败指数退避重试（0.25s 起、4s 封顶，直到成功）；成功后稳定 1.5s 重置重试状态
- 切换通道：第三方输入法优先走 TSM 端口让焦点 App 自己切，未生效则回退 TISSelectInputSource，以实际选中状态为成功判据
- 日志写入 ~/Library/Logs/InputGuard/inputguard.log（2MB 轮转，保留 2 个归档）

模块 D: RuleEngine（规则引擎）

class RuleEngine: ObservableObject {
    @Published var rules: [AppRule] = []
    @Published var fallbackInputSourceID: String?

    func matchRule(for bundleID: String) -> AppRule?
    func saveRules()   // UserDefaults 持久化
    func loadRules()
    func exportRules() -> Data   // JSON 导出
    func importRules(from data: Data) throws
}

3.3 数据流架构

flowchart TB
    subgraph events [事件源]
        AppSwitch["应用切换事件\n(NSWorkspace)"]
        InputChange["输入法变更事件\n(TIS通知)"]
        UserHotkey["用户快捷键\n(NSEvent)"]
    end

    subgraph core [核心引擎]
        RuleEngine["RuleEngine\n规则匹配"]
        GuardEngine["InputGuardEngine\n守护引擎"]
        InputMgr["InputSourceManager\nTIS API封装"]
    end

    subgraph output [输出]
        SwitchAction["TISSelectInputSource\n切换输入法"]
        MenuBar["菜单栏状态更新"]
        Indicator["浮动指示器"]
        Sound["音效反馈"]
    end

    AppSwitch --> RuleEngine
    RuleEngine -->|"匹配到规则"| InputMgr
    RuleEngine -->|"无匹配,用fallback"| InputMgr
    InputChange --> GuardEngine
    GuardEngine -->|"检测到系统重置"| InputMgr
    GuardEngine -->|"用户主动切换"| MenuBar
    InputMgr --> SwitchAction
    InputMgr --> MenuBar
    InputMgr --> Indicator
    InputMgr --> Sound
    UserHotkey --> GuardEngine

3.4 补充模块设计

模块 E: NotificationManager（系统通知）

InputSwitcher 在设置中有 "Show System Notification" 选项，输入法切换时发送 macOS 系统通知。

import UserNotifications

class NotificationManager {
    var isEnabled: Bool  // UserDefaults 持久化

    func sendSwitchNotification(from: String, to: String, app: String) {
        guard isEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = "输入法已切换"
        content.body = "\(app) → \(to)"
        // ...
    }
}

模块 F: UpdateManager（自动更新 — Sparkle）

InputSwitcher 使用 Sparkle 2.8.1 框架。我们同样集成 Sparkle：





通过 SPM 添加 https://github.com/sparkle-project/Sparkle



Info.plist 配置 SUFeedURL（指向自己的 appcast.xml）



Info.plist 配置 SUPublicEDKey（EdDSA 公钥）



设置页面提供 "检查更新" 按钮调用 SPUStandardUpdaterController.checkForUpdates()



支持 SUEnableAutomaticChecks 自动检查

模块 G: 深色模式适配

SwiftUI 原生支持深色模式，但需确保：





Assets.xcassets 中所有自定义颜色配置 Any Appearance / Dark Appearance 两套色值



菜单栏图标（NSImage）使用 isTemplate = true 自动适配



浮动指示器窗口在深色背景下可读性



4. 集成测试策略（聚焦微信输入法）

测试以微信输入法（com.tencent.inputmethod.wetype）为主要输入法进行验证：

4.1 核心测试场景





场景 A — 规则切换：规则设定 Xcode -> ABC, 微信 -> 微信输入法。来回切换 Xcode 和微信，验证输入法自动切换



场景 B — Fallback：无规则的 App（如 Finder）切换到前台，验证 fallback 输入法生效



场景 C — 防重置守护：在微信中使用微信输入法时，模拟/等待系统将输入法重置为 ABC，验证 InputGuard 自动恢复



场景 D — 锁定模式：锁定微信输入法，切换到任何 App 都保持微信输入法不变



场景 E — 快捷键暂停：按快捷键暂停守护，验证自动切换停止，再次按恢复



场景 F — 浮动指示器：每次切换时验证浮动窗口正确显示输入法名称并自动淡出



场景 G — 音效：每次切换验证音效播放



场景 H — 系统通知：开启通知后，验证切换时系统通知正确弹出



场景 I — Fn 键兼容：用户按 Fn 手动切换输入法时，守护引擎应识别为用户主动操作，不要切回

4.2 边缘场景





微信输入法未安装时的降级处理



快速连续切换 App（< 200ms）时的防抖



应用从后台恢复 vs 新启动时的行为差异



多显示器环境下的 App 切换



全屏 App 的切换



macOS 系统弹窗（Spotlight、通知中心）激活时的处理
