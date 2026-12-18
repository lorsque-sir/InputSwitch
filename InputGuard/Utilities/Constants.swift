import Foundation

enum Constants {
    static let rulesKey = "InputGuard_Rules"
    /// 默认（无匹配规则时）输入法
    static let fallbackInputSourceKey = "InputGuard_FallbackInputSourceID"
    /// 旧版本使用的 fallback key，仅用于迁移读取
    static let legacyFallbackInputSourceKey = "InputGuard_FallbackInputSource"
    static let guardEnabledKey = "InputGuard_GuardEnabled"
    static let lockedEnabledKey = "InputGuard_LockedEnabled"
    /// 当前期望的输入法（规则/锁定/守护的恢复目标），持久化以便重启或更新后继续生效
    static let expectedInputSourceKey = "InputGuard_ExpectedInputSource"
    static let soundEnabledKey = "InputGuard_SoundEnabled"
    static let notificationEnabledKey = "InputGuard_NotificationEnabled"
    static let indicatorEnabledKey = "InputGuard_IndicatorEnabled"
    static let indicatorOnAppSwitchEnabledKey = "InputGuard_IndicatorOnAppSwitchEnabled"
    static let menuBarFlagEnabledKey = "InputGuard_MenuBarFlagEnabled"
    static let hasCompletedOnboardingKey = "InputGuard_HasCompletedOnboarding"
    static let hasLoadedDefaultRulesKey = "InputGuard_HasLoadedDefaultRules"

    static let defaultHotkey = "⌘⌥P"
    static let appVersion = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    static let buildNumber = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
}