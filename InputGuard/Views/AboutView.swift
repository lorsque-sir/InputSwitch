import SwiftUI

struct AboutView: View {
    @EnvironmentObject var permissionManager: PermissionManager

    var body: some View {
        VStack(spacing: 20) {
            Spacer()

            Image(systemName: "keyboard.badge.ellipsis")
                .font(.system(size: 64))
                .foregroundStyle(Color.accentColor)

            Text("InputGuard")
                .font(.title)
                .fontWeight(.bold)

            Text("Version \(Constants.appVersion) (\(Constants.buildNumber))")
                .font(.body)
                .foregroundStyle(.secondary)

            Text(String(localized: "Automatically switch and guard your input sources on macOS."))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Text(String(localized: "Independent Implementation Notice"))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Divider()
                .padding(.horizontal, 40)

            VStack(spacing: 8) {
                featureRow(icon: "checkmark.shield", text: String(localized: "Prevents system input source resets"))
                featureRow(icon: "arrow.triangle.swap", text: String(localized: "Per-app automatic switching"))
                featureRow(icon: "lock.shield", text: String(localized: "100% local, no data collection"))
            }

            Divider()
                .padding(.horizontal, 40)

            Button(String(localized: "Check for Updates")) {
                AppDelegate.shared?.updateManager.checkForUpdates()
            }

            Spacer()

            Text("© 2026 InputGuard. Licensed under MIT.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding()
    }

    private func featureRow(icon: String, text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .foregroundStyle(Color.accentColor)
                .frame(width: 20)
            Text(text)
                .font(.body)
        }
    }
}
