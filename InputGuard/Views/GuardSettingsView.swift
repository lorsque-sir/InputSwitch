import SwiftUI

struct GuardSettingsView: View {
    @EnvironmentObject var guardEngine: InputGuardEngine
    @EnvironmentObject var inputSourceManager: InputSourceManager

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Image(systemName: "shield.checkered")
                            .font(.title)
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading) {
                            Text(String(localized: "Input Guard"))
                                .font(.headline)
                            Text(String(localized: "Prevents macOS from silently resetting your input source."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section(String(localized: "Guard Mode")) {
                Toggle(String(localized: "Enable Guard"), isOn: $guardEngine.isGuardEnabled)
                Text(String(localized: "When enabled, InputGuard will automatically restore your input source if macOS resets it unexpectedly."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(String(localized: "Lock Mode")) {
                Toggle(String(localized: "Lock Input Source"), isOn: Binding(
                    get: { guardEngine.isLocked },
                    set: { _ in guardEngine.toggleLock() }
                ))
                Text(String(localized: "When locked, your current input source will be maintained regardless of app switching rules."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if guardEngine.isLocked {
                    HStack {
                        Image(systemName: "lock.fill")
                            .foregroundStyle(.orange)
                        // 显示锁定的目标输入法（期望值），而不是当前实际输入法：
                        // 被系统切走时这里仍应显示锁定目标，而不是让人误以为锁定目标变了
                        Text(String(format: String(localized: "Locked to: %@"), guardEngine.expectedInputSourceName ?? "—"))
                            .font(.body)
                    }
                }
            }

            Section(String(localized: "Hotkey")) {
                HStack {
                    Text(String(localized: "Toggle Guard"))
                    Spacer()
                    Text(Constants.defaultHotkey)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.secondary.opacity(0.15))
                        .cornerRadius(6)
                        .font(.system(.body, design: .monospaced))
                }
                Text(String(localized: "Press ⌘⌥P to quickly pause/resume auto-switching."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(String(localized: "How it works")) {
                VStack(alignment: .leading, spacing: 8) {
                    explanationRow(icon: "1.circle.fill", text: String(localized: "Monitors input source changes in real-time"))
                    explanationRow(icon: "2.circle.fill", text: String(localized: "Detects if macOS silently resets your input source"))
                    explanationRow(icon: "3.circle.fill", text: String(localized: "Automatically restores your preferred input source"))
                    explanationRow(icon: "4.circle.fill", text: String(localized: "Distinguishes your manual switches from system resets"))
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private func explanationRow(icon: String, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(Color.accentColor)
                .frame(width: 20)
            Text(text)
                .font(.caption)
        }
    }
}
