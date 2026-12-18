# ADR-0007: 诊断日志落盘 — 文件日志 + 轮转

## 状态

已采纳（v1.0.11 / build 14）

## 背景

“偶发回退 ABC 且无法切回”难以复现，需要事后证据判断是通知丢失、切换失败、TSM 未生效还是 IMK 竞态。旧实现只有 `os.Logger`，且消息带 `privacy: .private`，info 级别不落盘，Console 中也难以回溯历史。

## 决策

- `Logger` 保留 `os.Logger` 与 DEBUG `print`，同时追加写入 `~/Library/Logs/InputGuard/inputguard.log`。
- 行格式：`<yyyy-MM-dd HH:mm:ss.SSS> [INFO|ERROR] <message>`；启动时写 header `===== InputGuard <version> (<build>) launched pid=<pid> =====`。
- 通过串行 `DispatchQueue(label: "com.inputguard.logger", qos: .utility)` 异步写入，不阻塞主线程；文件不存在则创建，存在则追加。
- 单文件达到 2MB 时轮转：删除 `.2`、`.1 → .2`、当前 → `.1`，保留 2 个归档。
- 记录内容：版本/build、启动时当前/期望输入法与锁定状态、seed 决策、每次输入源变更（old → new）、偏离检测（trigger、expected、current、locked、secure input 布尔）、每次恢复尝试（before/after、switchTo、restored、耗时）、重试退避、TSM 调用结果与回退原因、规则迁移与错误。
- 不记录按键内容、输入文本、剪贴板或任何用户数据。

## 理由

- 定位偶发问题必须有事后证据；`~/Library/Logs` 是 macOS 约定位置，用户和开发者都可直接访问。
- 简单、无第三方依赖、写入失败静默，不影响守护主流程。

## 后果

- 磁盘占用上限约 6MB（当前文件 2MB + 2 个归档）。
- 日志包含输入源 id、应用 bundle id（通知中）与焦点进程 pid，不含用户输入内容；若后续认为敏感可增加开关。
- 轮转与写入均在日志队列内完成，避免与主线程竞争。

## 相关 ADR

- [ADR-0002](0002-guard-engine-anti-reset-design.md)：防重置守护引擎设计