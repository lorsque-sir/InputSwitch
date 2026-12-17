import Foundation

enum Constants {
    static let rulesKey = "InputGuard_Rules"
    static let fallbackInputSourceKey = "InputGuard_FallbackInputSource"
    static let guardEnabledKey = "InputGuard_GuardEnabled"
    static let lockedEnabledKey = "InputGuard_LockedEnabled"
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
