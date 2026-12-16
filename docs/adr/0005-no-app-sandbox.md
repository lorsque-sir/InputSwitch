# ADR-0005: 不使用 App Sandbox

## 状态

已采纳

## 背景

macOS App Sandbox 限制应用对系统资源的访问。InputGuard 需要多项系统级权限。

## 决策

禁用 App Sandbox（`com.apple.security.app-sandbox = false`）。

## 理由

InputGuard 的核心功能依赖以下系统 API，大部分在 Sandbox 下受限：
- `AXIsProcessTrusted()` — 辅助功能权限检测
- `TISSelectInputSource()` — 程序化切换输入法
- `NSEvent.addGlobalMonitorForEvents` — 全局键盘事件监听
- `NSWorkspace.didActivateApplicationNotification` — 应用切换监听
- `DistributedNotificationCenter` — 系统级通知监听

这些 API 在 Sandbox 环境下要么完全不可用，要么功能受限。InputSwitcher 同样未使用 Sandbox。

## 后果

- 无法上架 Mac App Store（要求 Sandbox）
- 通过直接下载 + Sparkle 自动更新分发
- 首次启动时 macOS Gatekeeper 会警告，需用户手动信任
- 应用对系统有完全访问权限，需要自律确保安全
