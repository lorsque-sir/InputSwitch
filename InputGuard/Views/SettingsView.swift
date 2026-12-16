import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var inputSourceManager: InputSourceManager
    @EnvironmentObject var ruleEngine: RuleEngine
    @EnvironmentObject var guardEngine: InputGuardEngine
    @EnvironmentObject var permissionManager: PermissionManager
    @EnvironmentObject var soundManager: SoundManager
    @EnvironmentObject var notificationManager: NotificationManager
    @EnvironmentObject var launchAtLoginManager: LaunchAtLoginManager

    var body: some View {
        TabView {
            RuleListView()
                .tabItem {
                    Label(String(localized: "Rules"), systemImage: "list.bullet")
                }

            GeneralSettingsView()
                .tabItem {
                    Label(String(localized: "General"), systemImage: "gear")
                }

            GuardSettingsView()
                .tabItem {
                    Label(String(localized: "Guard"), systemImage: "shield")
                }

            AboutView()
                .tabItem {
                    Label(String(localized: "About"), systemImage: "info.circle")
                }
        }
        .frame(width: 520, height: 440)
    }
}
