# ADR-0006: 第三方输入法切换通道 — TSM 端口优先，TIS 回退

## 状态

已采纳（v1.0.11 / build 14）

## 背景

守护恢复与规则切换都依赖“把系统输入法切到目标”。旧实现只调用 `TISSelectInputSource` 并以 `OSStatus == noErr` 判成功，存在两个问题：

1. **返回成功不等于真的切成了**：系统可能接受了请求但实际选中状态未变，旧实现直接当成功返回，后续不会重试。
2. **macOS 26 起第三方输入法的 IMK 激活竞态**：后台进程调用 `TISSelectInputSource` 切入第三方输入法（如微信输入法）时，焦点 App 的 `IMKInputController` 可能立刻被 `deactivateServer`，按键仍走 ASCII。社区证据：rime/squirrel#1162（约 1200 次试验，多在 `activateServer` 后 1–8ms 被 deactivate；从键盘布局切入输入法失败率约 82%）；laishulu/macism 的 workaround 是对输入法类型优先走 TSM 私有端口，让焦点 App 自己执行切换。

## 决策

1. **输入法判定**：输入源类型为 `kTISTypeKeyboardInputMode` 或 `kTISTypeKeyboardInputMethodWithoutModes` 时视为输入法（`InputSource.isInputMethod`），走 TSM 优先通道；键盘布局（ABC/US 等）仍直接走 `TISSelectInputSource`。
2. **动态解析私有符号**：`dlsym(UnsafeMutableRawPointer(bitPattern: -2), ...)` 解析 `CPSGetKeyFocusProcess`、`GetProcessPID`、`CFMessagePortCreatePerProcessRemote`、`_CreateFlattenedInputSource`；任一缺失则 `TSMInputSwitcher.isAvailable == false`，直接回退 TIS，不崩溃。
3. **焦点进程判定**：用 `CPSGetKeyFocusProcess` + `GetProcessPID` 取当前键盘焦点进程 pid；若 `pid == getpid()` 则跳过 TSM（避免 InputGuard 自己是焦点 App 时自锁），直接回退 TIS。发送前通过 `_ = NSApplication.shared` 建立与 window server 的连接（与 macism 一致）。
4. **TSM 请求构造**：用 `_CreateFlattenedInputSource` 扁平化目标输入源，构造 `["tsmInputSourceSelectedInpSrcKey": flat]`，XML plist 序列化后通过 `CFMessagePortSendRequest` 发送到 `com.apple.tsm.portname`，消息 id 7，发送/接收超时均 0.3s；reply 中 `tsmInputModeReplyToServerErrorKey` 非 0 或发送失败均视为失败，并记录具体 detail（焦点 pid、失败分支）。
5. **结果以实际状态为准**：TSM 返回成功后最多 6 次 × 10ms 轮询刷新 TIS 状态；若 `currentInputSourceID != 目标 id`，记录 `TSM reported success but TIS state is ...; trying TIS fallback` 并回退 `TISSelectInputSource`；最终 `switchTo` 返回 `currentInputSourceID == id`。
6. **reassert**：目标已是期望值且为输入法时，`InputSourceManager.reassert(id:)` 补发一次 TSM，用于修复“系统状态已是微信输入法但 IMK 控制器未激活”的情况；失败仅记日志，不改变状态。

## 备选方案（未采用）

- **只用 TIS**：即旧实现，受 IMK 激活竞态影响，且不校验实际状态。
- **只用 TSM**：依赖未公开私有符号，系统升级可能失效；且实测出现 TSM 返回成功但 TIS 状态未变（焦点 App 未采纳），必须保留回退与校验。
- **模拟按键（CGEvent 发 Fn / Control+Space）**：需要额外辅助功能权限、受 Secure Input 影响、可能触发用户自定义快捷键、难以指定目标输入法。
- **TSM 失败后继续等待/重试 TSM**：实测 60ms 内状态未变时等待无益，直接回退 TIS 更可靠。

## 理由

- 让焦点 App 自己切输入法，符合 macOS 输入法状态机的预期路径，规避后台进程直接改 TIS 引发的 IMK 激活竞态。
- 无论 TSM 还是 TIS，最终都以 TIS 实际选中状态作为成功判据，杜绝“报成功但没切成”。
- 私有符号动态解析 + 失败回退，使系统升级移除符号时仍可工作。

## 后果

- **正向**：切换成功率与可观测性提升；每次 TSM 调用都记录 success 与 detail（含焦点 pid 或失败原因）。
- **负向**：依赖未公开的 TSM 端口名、消息 id 7、扁平化 plist 键与四个私有符号，无 Apple 文档保证；macOS 更新可能破坏该路径——破坏时自动回退 TIS，不会崩溃。
- **实测记录**：真实环境注入 ABC 重置后，日志显示 `TSM switch ... success=true, TSM selected in focused app pid N`，随后 `TSM reported success but TIS state is com.apple.keylayout.ABC ...; trying TIS fallback`，最终 `Switched to 微信输入法 via TIS`，`restored=true, elapsed=0.081s`。
- **安全**：只向系统 TSM 端口发送扁平化的输入源选择消息，不注入按键事件、不读取用户输入内容。

## 相关 ADR

- [ADR-0002](0002-guard-engine-anti-reset-design.md)：防重置守护引擎设计
- [ADR-0005](0005-no-app-sandbox.md)：不使用 App Sandbox（允许使用 TIS 与 dlsym 私有符号）