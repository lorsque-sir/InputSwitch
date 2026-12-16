# ADR-0004: 使用 Sparkle 实现自动更新

## 状态

已采纳

## 背景

应用以直接分发方式（非 Mac App Store）发布，需要自动更新机制。

## 决策

集成 Sparkle 2.x 框架（通过 SPM），使用 EdDSA 签名的 appcast.xml 分发更新。

## 理由

- Sparkle 是 macOS 非 App Store 应用的事实标准更新框架
- InputSwitcher 也使用 Sparkle 2.8.1，已验证可行性
- SPM 集成简单，无需 CocoaPods/Carthage
- 支持增量更新、回滚、自动检查

## 后果

- 需要搭建 appcast.xml 托管服务
- 需要生成 EdDSA 密钥对用于签名
- 应用体积增加约 2MB（Sparkle.framework）
