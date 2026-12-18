# InputGuard

macOS 输入法守护应用 — 自动切换 + 防止系统重置。

## 解决什么问题

macOS 在某些情况下会静默地将第三方输入法（微信输入法、搜狗等）重置为系统自带的 ABC 键盘，且 Fn 键无法正常切回。InputGuard 通过实时监控输入法状态，自动恢复被重置的输入法，同时支持按应用自动切换。

## 核心特性

| 特性 | 说明 |
|------|------|
| 按应用自动切换 | Xcode/终端自动切 ABC，微信/QQ 自动切中文输入法 |
| 防重置守护 | 检测到系统重置输入法时自动恢复 |
| 输入法锁定 | 强制保持某个输入法，不受任何规则影响 |
| 智能默认规则 | 首次启动自动扫描已安装应用生成规则 |
| 全局快捷键 | ⌘⌥P 暂停/恢复守护 |
| 浮动指示器 | 切换应用/输入法时短暂显示当前输入法（可在设置中关闭） |
| 菜单栏国旗 | 显示当前输入法对应的国旗 |
| 音效反馈 | 切换时播放提示音 |
| 系统通知 | 可选的 macOS 通知 |
| 规则导入导出 | JSON 格式备份和恢复 |
| 开机自启 | ServiceManagement 实现 |
| 自动更新 | Sparkle 框架 |
| 多语言 | 中文 / 英文 |

## 技术栈

- **语言**: Swift 5.9+
- **UI**: SwiftUI + AppKit
- **输入法 API**: Carbon TIS (`TISSelectInputSource` 等)；第三方输入法切换优先走 TSM 端口，失败回退 TIS（见 ADR-0006）
- **最低系统**: macOS 14.0
- **架构**: Universal Binary (Intel + Apple Silicon)
- **依赖**: Sparkle 2.x (SPM)
- **构建工具**: XcodeGen + Xcode 16+

## 项目结构

```
InputGuard/
├── InputGuardApp.swift              # App 入口 + AppDelegate
├── Models/
│   ├── AppRule.swift                # 应用→输入法规则模型
│   └── InputSource.swift            # TISInputSource Swift 封装
├── Managers/
│   ├── InputSourceManager.swift     # Carbon TIS API 封装
│   ├── TSMInputSwitcher.swift       # TSM 端口切换（私有符号动态解析，TIS 回退）
│   ├── AppSwitchMonitor.swift       # NSWorkspace 应用切换监听
│   ├── InputGuardEngine.swift       # 防重置守护引擎（核心）
│   ├── RuleEngine.swift             # 规则匹配 + 持久化
│   ├── DefaultRulesProvider.swift   # 智能默认规则生成
│   ├── HotkeyManager.swift          # 全局快捷键
│   ├── PermissionManager.swift      # 辅助功能权限
│   ├── SoundManager.swift           # 音效
│   ├── NotificationManager.swift    # 系统通知
│   ├── UpdateManager.swift          # Sparkle 更新
│   └── LaunchAtLoginManager.swift   # 开机自启
├── Views/
│   ├── StatusBarController.swift    # 菜单栏
│   ├── SettingsView.swift           # 设置主面板
│   ├── RuleListView.swift           # 规则列表
│   ├── AddRuleView.swift            # 添加/编辑规则
│   ├── GeneralSettingsView.swift    # 通用设置
│   ├── GuardSettingsView.swift      # 守护设置
│   ├── IndicatorWindowController.swift  # 浮动指示器
│   ├── OnboardingView.swift         # 首次使用引导
│   └── AboutView.swift              # 关于
├── Utilities/
│   ├── Logger.swift                 # os.Logger + 文件日志（~/Library/Logs/InputGuard，2MB 轮转）
│   └── Constants.swift              # UserDefaults keys
└── Resources/
    ├── Assets.xcassets              # 图标/颜色
    └── Localizable.xcstrings        # 中英文翻译
```

## 开发

### 环境要求

- macOS 14.0+
- Xcode 16.0+
- Swift 5.9+

### 构建

```bash
# 生成 Xcode 项目（修改 project.yml 后需要重新生成）
xcodegen generate

# 构建
xcodebuild -project InputGuard.xcodeproj -scheme InputGuard build

# 打包 Release
xcodebuild -project InputGuard.xcodeproj -scheme InputGuard \
  -configuration Release \
  -archivePath build/InputGuard.xcarchive archive

xcodebuild -exportArchive \
  -archivePath build/InputGuard.xcarchive \
  -exportPath build/export \
  -exportOptionsPlist ExportOptions.plist
```

### 运行

1. 在 Xcode 中打开 `InputGuard.xcodeproj`
2. ⌘R 运行
3. 授权辅助功能权限
4. 菜单栏出现键盘图标

## 排查

守护日志写入 `~/Library/Logs/InputGuard/inputguard.log`（单文件 2MB 轮转，保留 2 个归档）。其中记录输入源变更、偏离检测（触发源、期望/当前输入法、锁定状态、secure input）、TSM/TIS 切换结果与重试退避；不记录按键内容。

## 默认规则

首次启动时自动检测已安装应用并生成规则：

| 分类 | 默认输入法 | 应用 |
|------|-----------|------|
| 开发工具 | ABC | Xcode, Cursor, VS Code, Android Studio, Zed, Trae, Sourcetree, Apifox |
| 终端 | ABC | Terminal, iTerm2, Warp, Ghostty |
| 通讯聊天 | 微信输入法 | 微信, QQ, 飞书, Telegram, 信息 |
| 笔记写作 | 微信输入法 | Notion, Obsidian, 备忘录, WPS, Cubox |
| AI 助手 | 微信输入法/ABC | 豆包(中文), Gemini(英文) |

## 架构决策记录 (ADR)

- [ADR-0001](docs/adr/0001-use-swift-swiftui-for-macos-app.md): 使用 Swift + SwiftUI
- [ADR-0002](docs/adr/0002-guard-engine-anti-reset-design.md): 防重置守护引擎设计
- [ADR-0003](docs/adr/0003-default-rules-based-on-installed-apps.md): 智能默认规则
- [ADR-0004](docs/adr/0004-sparkle-auto-update.md): Sparkle 自动更新
- [ADR-0005](docs/adr/0005-no-app-sandbox.md): 不使用 App Sandbox
- [ADR-0006](docs/adr/0006-tsm-input-source-switching-channel.md): 第三方输入法切换通道（TSM 端口优先 + TIS 回退）
- [ADR-0007](docs/adr/0007-file-logging-for-diagnostics.md): 诊断日志落盘与轮转

## 参考

功能设计参考了同类工具 [InputSwitcher](https://inputswitcher.com/) 的公开产品特性。InputGuard 是完全独立实现的开源项目，与 InputSwitcher 无任何关联，其差异化在于增加了防重置守护引擎和智能默认规则。

## License

本项目采用 [MIT License](LICENSE) 开源，可自由使用、修改和分发。
