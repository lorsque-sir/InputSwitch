import SwiftUI

/// 侧边栏导航风格的设置窗口（类似 InputSwitcher / 系统偏好设置）
struct SettingsView: View {
    @EnvironmentObject var inputSourceManager: InputSourceManager
    @EnvironmentObject var ruleEngine: RuleEngine
    @EnvironmentObject var guardEngine: InputGuardEngine
    @EnvironmentObject var permissionManager: PermissionManager
    @EnvironmentObject var soundManager: SoundManager
    @EnvironmentObject var notificationManager: NotificationManager
    @EnvironmentObject var launchAtLoginManager: LaunchAtLoginManager

    enum SettingsTab: String, CaseIterable, Identifiable {
        case rules = "rules"
        case general = "general"
        case guard_ = "guard"
        case about = "about"

        var id: String { rawValue }

        var title: String {
            switch self {
            case .rules: String(localized: "Rules")
            case .general: String(localized: "General")
            case .guard_: String(localized: "Guard")
            case .about: String(localized: "About")
            }
        }

        var icon: String {
            switch self {
            case .rules: "list.bullet.rectangle"
            case .general: "gearshape"
            case .guard_: "shield.checkered"
            case .about: "info.circle"
            }
        }
    }

    @State private var selectedTab: SettingsTab = .rules

    var body: some View {
        NavigationSplitView {
            List(SettingsTab.allCases, selection: $selectedTab) { tab in
                Label(tab.title, systemImage: tab.icon)
                    .tag(tab)
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(min: 160, ideal: 180, max: 220)
        } detail: {
            Group {
                switch selectedTab {
                case .rules:
                    RuleListView()
                case .general:
                    GeneralSettingsView()
                case .guard_:
                    GuardSettingsView()
                case .about:
                    AboutView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
