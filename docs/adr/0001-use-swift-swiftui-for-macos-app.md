# ADR-0001: 使用 Swift + SwiftUI 构建 macOS 原生应用

## 状态

已采纳

## 背景

需要构建一个 macOS 菜单栏工具应用，用于自动切换输入法并防止系统重置。需要选择合适的技术栈。

候选方案：
1. Swift + SwiftUI + AppKit
2. Electron + Node.js
3. Objective-C + AppKit
4. Rust + Tauri

## 决策

采用 **Swift + SwiftUI + AppKit + Carbon** 组合。

## 理由

- **Carbon TIS API** 是操控 macOS 输入法的唯一官方途径（`TISSelectInputSource` 等），只能通过 Swift/ObjC 调用
- **SwiftUI** 提供现代声明式 UI，适合设置面板等界面，自动支持深色模式
- **AppKit** 提供 `NSStatusBar`、`NSWorkspace`、`NSEvent` 等菜单栏应用必需的 API
- **参考应用 InputSwitcher** 也采用相同技术栈，已验证可行性
- 原生应用体积小（< 10MB）、内存占用低、启动快

## 后果

- 仅支持 macOS 平台
- 需要 Xcode 开发环境
- Carbon API 属于遗留框架，但 TIS 系列函数仍是活跃维护的
- macOS 14.0+ 最低系统要求（SwiftUI 特性需要）
