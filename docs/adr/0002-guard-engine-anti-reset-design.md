# ADR-0002: 输入法守护引擎 — 防重置核心设计

## 状态

已采纳；2026-12-18 修订（v1.0.11 / build 14，修复偶发回退 ABC 且无法切回）

## 背景

macOS 存在一个长期问题：系统会在某些情况下静默地将用户选择的第三方输入法（如微信输入法、搜狗输入法）重置为系统自带的 ABC 或 U.S. 键盘布局。这个问题在 Fn 键切换时尤为明显，且用户无法通过系统设置解决。

现有的 InputSwitcher 仅在应用切换时设置输入法，不能解决"使用过程中被系统重置"的问题。

### 1.0.10 之前设计的实际缺陷（2026-12-18 复盘）

用户配置全部指向微信输入法并开启锁定模式，仍偶发变为 ABC 且切不回去。定位到多条叠加原因：

1. **500ms 回声窗口吞掉真实重置**：旧 `handleInputSourceChange` 在判断锁定之前先检查 `now - lastProgrammaticSwitchTime < 0.5` 并直接 return。系统在 InputGuard 刚切完输入法后 500ms 内打回 ABC（恰恰是最高发时段）会被当作回声忽略，且不会安排恢复。
2. **只恢复一次、没有重试与看门狗**：旧逻辑 `scheduleRestore` 150ms 后调用一次 `restoreInputSource`，失败（`switchTo` 返回 false）即放弃；`switchTo` 只调用 `TISSelectInputSource` 且以 `noErr` 当作成功，不校验实际选中状态。一旦丢通知或一次失败，就永久停在 ABC。
3. **macOS 26 上后台进程 TISSelectInputSource 切入第三方输入法的 IMK 激活竞态**：`TISSelectInputSource` 返回成功后，焦点 App 的 `IMKInputController` 可能立刻被 `deactivateServer`，系统输入源状态显示为 ABC 或按键直通 ASCII。社区证据：rime/squirrel#1162（约 1200 次试验，1–8ms 内被 deactivate）、laishulu/macism 的 TSM 端口 workaround。这解释"切不回微信输入法"的体感。
4. **fallback 键名不一致**：`Constants.fallbackInputSourceKey` 为 `InputGuard_FallbackInputSource`，而 `RuleEngine` 实际读写 `InputGuard_FallbackInputSourceID`，用户旧值从未被加载，无规则 App 的兜底切换失效。
5. **期望值只在内存**：`expectedInputSourceID` 不持久化，重启或测试宿主启动后从当前（可能已是 ABC）重新开始；锁定开启时取的是"当前"而不是"期望目标"。
6. **无诊断日志**：Logger 仅用 `os.Logger` 的 `privacy: .private`，info 不落盘，事后无法追溯。

## 决策（v1.0.11 起）

### 核心机制

1. **统一 reconcile 状态机**：`InputGuardEngine.reconcileNow(trigger:)`，触发源 `inputSourceChange / rule / watchdog / manual / lockMode / guardEnabled`。删除 500ms 回声窗口与一次性防抖恢复。
2. **期望值持久化**：`expectedInputSourceID` 写入 `UserDefaults` 的 `InputGuard_ExpectedInputSource`；启动时 `seedExpectedIfNeeded` 决定初始值（已有持久化值保留；锁定模式优先使用已安装的偏好输入法 `preferredInputSourceID`，否则当前值；非锁定用当前值）。
3. **锁定模式最高优先**：任何偏离期望值都立即进入恢复流程，不受用户活动窗口限制；开启锁定时若已有期望目标则保留（不再用当前值覆盖），首次开启才取当前值。
4. **非锁定模式**：规则/兜底目标（`trigger == .rule`）强制恢复；输入源变更仅在 `isLikelySystemReset`（第三方输入法 → ABC/US 类键盘布局）且距最近用户活动 ≥350ms 时恢复，否则采纳当前值为新期望并持久化。
5. **看门狗**：0.5s 周期的 Timer（RunLoop `.common` 模式）调用 reconcile，覆盖通知丢失场景。
6. **恢复与退避重试**：每次恢复调用 `controller.switchTo(id:)` 并校验实际状态；失败则指数退避 0.25 → 0.5 → 1 → 2 → 4s（上限 4s）无限重试，直到成功；成功后稳定 1.5s 重置重试计数与 episode 通知状态；同一偏离 episode 只触发一次 `onGuardRestored`（锁定模式下若由输入源变更触发则同时 `onLockBlocked`）。
7. **切换通道**：第三方输入法（`isInputMethod`）优先走 `TSMInputSwitcher`：取焦点 App pid（`CPSGetKeyFocusProcess` / `GetProcessPID`），通过 `_CreateFlattenedInputSource` 扁平化源，向 `com.apple.tsm.portname` 发送消息 7 让焦点 App 自己切；成功后轮询 TIS 状态确认，未生效则回退 `TISSelectInputSource`；最后以 `currentInputSourceID == id` 作为成功判据。`pid == 自身` 时跳过 TSM 防自锁。已是目标且为输入法时用 `reassert` 补发一次 TSM 修复 IMK 激活。
8. **App 规则切换**：锁定模式下忽略规则/兜底只 reconcile；非锁定按规则或 fallback 目标切换，失败仍写入期望值由引擎重试。
9. **fallback 键迁移**：统一为 `InputGuard_FallbackInputSourceID`，启动时若新键为空则读取旧键 `InputGuard_FallbackInputSource` 并迁移写入。
10. **诊断日志**：`Logger` 同时写 `~/Library/Logs/InputGuard/inputguard.log`（时间戳、级别、2MB 轮转保留 2 个归档），记录启动参数、seed、每次偏离（含 secure input 状态）、恢复尝试结果与退避。
11. **可测试性**：`InputSourceControlling` 协议 + `InputGuardEngine(defaults:now:)` 注入，`RuleEngine(defaults:)` 注入，单元测试使用独立 UserDefaults suite 与可控时钟/Mock 控制器。

## 理由

- `kTISNotifySelectedKeyboardInputSourceChanged` 仍作为主通知源，但不再单独依赖它：0.5s 看门狗兜底丢失的通知。
- 锁定模式是用户明确表达的强意图，不应被任何时间窗口削弱；时间启发式只保留在非锁定模式用于区分用户主动切到 ABC 与系统重置。
- TSM 端口让焦点 App 自己切，规避 macOS 26 上后台进程 `TISSelectInputSource` 的 IMK 激活竞态；TIS 回退与状态校验保证成功率与可观测性。
- 指数退避 + 无限重试 + 稳定期重置，既避免失败时高频刷屏/死循环，又保证系统恢复后能自动回到期望输入法。
- 文件日志对排查"偶发"问题必不可少（`os.Logger` 的 private 信息不落盘）。

## 后果

- 非锁定模式下启发式仍可能误判（用户 350ms 内快速切到 ABC 会被当作系统重置切回），锁定模式则不做任何妥协。
- 恢复失败时最多每 4s 重试一次，日志持续记录，便于事后定位是系统拒绝还是输入法进程异常。
- TSM 使用未公开的私有符号（`dlsym` 解析），若未来 macOS 移除则自动回退 `TISSelectInputSource`，不会崩溃。
- 锁定模式会覆盖所有规则，需要明确的 UI 提示避免用户困惑（设置页现显示持久化的锁定目标名而非当前值）。
- 新增 `InputGuard_ExpectedInputSource` 与 `InputGuard_FallbackInputSourceID` 两个偏好键；旧键 `InputGuard_FallbackInputSource` 仅在新键为空时读取一次用于迁移，之后不再使用。

## 备选方案（未采用）

- **保留 500ms 回声窗口并加大恢复延迟/次数**：不解决根因，仍会在最高发时段吞掉真实重置，且延迟越大用户感知越差。
- **只靠高频轮询（如 100–200ms）**：能覆盖丢通知，但每次轮询都读 TIS 状态、增加唤醒，且无法区分用户主动切换与系统重置；故只保留 0.5s 看门狗作为通知的兜底。
- **模拟按键切换（CGEvent 发 Fn / Control+Space）**：需要额外辅助功能权限、受 Secure Input 影响、可能触发用户自定义快捷键，且难以指定目标输入法，未采用。
- **只用 TSM 端口、不做 TIS 回退**：TSM 依赖私有符号，且实测存在 TSM 返回成功但 TIS 状态未变化的情况（见 ADR-0006），必须保留 TIS 回退与实际状态校验。
- **非锁定模式也一律强制恢复**：会把用户主动切到 ABC 的行为也切回，破坏非锁定模式的意义；锁定模式才承担“无条件恢复”。

## 迁移与兼容性

- 升级后首次启动：若存在旧键 `InputGuard_FallbackInputSource` 且新键为空，自动迁移写入 `InputGuard_FallbackInputSourceID`（旧键保留不删）。
- 若 `InputGuard_ExpectedInputSource` 不存在：锁定开启时取已安装的 `preferredInputSourceID`（fallback 优先，其次规则中出现最多的目标，最后默认输入法），否则取当前输入法，并立即持久化。
- 旧版本回退运行：旧版本不识别新键，会回退到其原有行为；旧键仍在，不丢配置。
- 最低系统仍为 macOS 14.0；TSM 私有符号不可用时自动退化为纯 TIS 路径。

## 验证

- 单元测试（`xcodebuild test`，32 个用例全部通过）：覆盖程序切换后 0.1s 内系统打回 ABC 的恢复、用户活动窗口内锁定仍恢复、看门狗恢复、退避序列与 4s 封顶、稳定期重置、单 episode 只通知一次、期望值持久化重启、启动 seed、锁定开关保留目标、旧 fallback 键迁移等。
- 真实环境注入：以独立进程调用 `TISSelectInputSource` 强制切到 ABC，守护在约 80ms 内恢复微信输入法，日志完整记录偏离、TSM 结果、TIS 回退与恢复结果；连续快速强制 ABC 同样恢复。

## 相关 ADR

- [ADR-0006](0006-tsm-input-source-switching-channel.md)：第三方输入法切换通道（TSM 端口优先 + TIS 回退）
- [ADR-0007](0007-file-logging-for-diagnostics.md)：诊断日志落盘与轮转
- [ADR-0005](0005-no-app-sandbox.md)：不使用 App Sandbox（允许使用 TIS 与 dlsym 私有符号）