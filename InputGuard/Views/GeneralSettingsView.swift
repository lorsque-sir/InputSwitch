import SwiftUI

struct GeneralSettingsView: View {
    @EnvironmentObject var inputSourceManager: InputSourceManager
    @EnvironmentObject var ruleEngine: RuleEngine
    @EnvironmentObject var permissionManager: PermissionManager
    @EnvironmentObject var soundManager: SoundManager
    @EnvironmentObject var notificationManager: NotificationManager
    @EnvironmentObject var launchAtLoginManager: LaunchAtLoginManager

    @AppStorage(Constants.indicatorEnabledKey) private var indicatorEnabled = true
    @AppStorage(Constants.indicatorOnAppSwitchEnabledKey) private var indicatorOnAppSwitchEnabled = true
    @AppStorage(Constants.menuBarFlagEnabledKey) private var menuBarFlagEnabled = false

    var body: some View {
        Form {
            Section(String(localized: "Fallback Behavior")) {
                Picker(String(localized: "Default Input Source"), selection: fallbackBinding) {
                    Text(String(localized: "None (Do nothing)")).tag("")
                    ForEach(inputSourceManager.installedInputSources) { source in
                        Text(source.localizedName).tag(source.id)
                    }
                }
                Text(String(localized: "If no rule matches the active app, switch to this input source."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(String(localized: "Startup")) {
                Toggle(String(localized: "Launch at Login"), isOn: Binding(
                    get: { launchAtLoginManager.isEnabled },
                    set: { _ in launchAtLoginManager.toggle() }
                ))
                Text(String(localized: "Automatically start when you log in."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(String(localized: "Feedback")) {
                Toggle(String(localized: "Sound Effects"), isOn: $soundManager.isEnabled)
                Text(String(localized: "Subtle audio cues when input source switches."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle(String(localized: "Visual Indicator"), isOn: $indicatorEnabled)
                Text(String(localized: "Show a floating indicator briefly when input source changes."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle(String(localized: "Show on App Switch"), isOn: $indicatorOnAppSwitchEnabled)
                Text(String(localized: "Show the current input source indicator every time you switch apps."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Toggle(String(localized: "Menu Bar Flag"), isOn: $menuBarFlagEnabled)
                Text(String(localized: "Show country flag emoji instead of app icon in the menu bar."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(String(localized: "Notifications")) {
                Toggle(String(localized: "Show System Notification"), isOn: $notificationManager.isEnabled)
                Text(String(localized: "Show a system notification when input source switches."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section(String(localized: "Accessibility")) {
                Text(String(localized: "Accessibility Usage Detail"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack {
                    Image(systemName: permissionManager.isAccessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(permissionManager.isAccessibilityGranted ? .green : .orange)
                    Text(permissionManager.isAccessibilityGranted
                         ? String(localized: "Accessibility: Granted")
                         : String(localized: "Accessibility: Not Granted"))
                    Spacer()
                    if !permissionManager.isAccessibilityGranted {
                        Button(String(localized: "Open Settings")) {
                            permissionManager.openAccessibilitySettings()
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding()
    }

    private var fallbackBinding: Binding<String> {
        Binding(
            get: { ruleEngine.fallbackInputSourceID ?? "" },
            set: { ruleEngine.fallbackInputSourceID = $0.isEmpty ? nil : $0 }
        )
    }
}
