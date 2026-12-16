# ADR-0003: 基于本地安装应用的智能默认规则

## 状态

已采纳

## 背景

用户首次使用时需要手动为每个应用配置输入法规则，体验较差。InputSwitcher 没有提供默认规则，用户必须从零开始配置。

## 决策

实现 `DefaultRulesProvider`，在首次启动时自动扫描本地安装的应用，并按以下分类策略生成默认规则：

| 分类 | 默认输入法 | 典型应用 |
|------|-----------|---------|
| 开发工具 | ABC（英文） | Xcode, Cursor, VS Code, Android Studio, Zed, Trae |
| 终端 | ABC（英文） | Terminal, iTerm2, Warp, Ghostty |
| 通讯聊天 | 微信输入法 | 微信, QQ, 飞书, Telegram, 信息 |
| 笔记写作 | 微信输入法 | Notion, Obsidian, 备忘录, WPS |
| AI 助手 | 微信输入法 | 豆包；Gemini 用 ABC |

### 检测逻辑

- 通过 `NSWorkspace.shared.urlForApplication(withBundleIdentifier:)` 检测应用是否安装
- 仅为实际安装的应用生成规则
- 首次加载后标记 `hasLoadedDefaultRules`，后续不会自动覆盖用户修改
- 提供「重置为默认规则」按钮，可随时恢复

## 理由

- 大幅降低首次使用门槛，开箱即用
- 分类逻辑符合开发者的典型工作流（代码用英文，聊天用中文）
- 仅检测已安装应用，不会生成无效规则
- 用户可自由修改/删除任何默认规则

## 后果

- 默认规则基于中文开发者的典型使用场景，可能不适合所有用户
- 预设列表需要定期维护，新应用需要手动添加到 `allPresets`
- 微信输入法（WeType）必须已启用才能正常工作
