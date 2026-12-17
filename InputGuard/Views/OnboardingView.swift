import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject var permissionManager: PermissionManager
    @Binding var isPresented: Bool
    @State private var currentPage = 0

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $currentPage) {
                welcomePage.tag(0)
                permissionPage.tag(1)
                guardPage.tag(2)
                readyPage.tag(3)
            }
            .tabViewStyle(.automatic)

            HStack {
                if currentPage > 0 {
                    Button(String(localized: "Back")) {
                        withAnimation { currentPage -= 1 }
                    }
                }

                Spacer()

                if currentPage < 3 {
                    Button(String(localized: "Next")) {
                        withAnimation { currentPage += 1 }
                    }
                    .buttonStyle(.borderedProminent)
                } else {
                    Button(String(localized: "Get Started")) {
                        // 未授予辅助功能权限时不能完成引导，跳回权限页
                        guard permissionManager.isAccessibilityGranted else {
                            withAnimation { currentPage = 1 }
                            return
                        }
                        UserDefaults.standard.set(true, forKey: Constants.hasCompletedOnboardingKey)
                        isPresented = false
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding()
        }
        .frame(width: 480, height: 400)
    }

    private var welcomePage: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "keyboard.badge.ellipsis")
                .font(.system(size: 64))
                .foregroundStyle(Color.accentColor)
            Text(String(localized: "Welcome to InputGuard"))
                .font(.title)
                .fontWeight(.bold)
            Text(String(localized: "Automatically switch and protect your input sources on macOS."))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding()
    }

    private var permissionPage: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: permissionManager.isAccessibilityGranted ? "checkmark.shield.fill" : "shield.exclamationmark")
                .font(.system(size: 48))
                .foregroundStyle(permissionManager.isAccessibilityGranted ? .green : .orange)
            Text(String(localized: "Accessibility Permission"))
                .font(.title2)
                .fontWeight(.bold)
            Text(String(localized: "Accessibility Permission Notice"))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            if permissionManager.isAccessibilityGranted {
                Label(String(localized: "Permission granted!"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button(String(localized: "Grant Accessibility Permission")) {
                    permissionManager.promptForAccessibility()
                }
                .buttonStyle(.borderedProminent)
            }
            Spacer()
        }
        .padding()
        .onAppear {
            permissionManager.startPolling()
        }
        .onDisappear {
            permissionManager.stopPolling()
        }
    }

    private var guardPage: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "shield.checkered")
                .font(.system(size: 48))
                .foregroundStyle(Color.accentColor)
            Text(String(localized: "Input Source Guard"))
                .font(.title2)
                .fontWeight(.bold)
            Text(String(localized: "InputGuard monitors your input source in real-time. If macOS silently resets it, InputGuard restores it automatically."))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            VStack(alignment: .leading, spacing: 8) {
                featureRow(icon: "arrow.triangle.swap", text: String(localized: "Per-app automatic switching"))
                featureRow(icon: "shield", text: String(localized: "Anti-reset protection"))
                featureRow(icon: "lock", text: String(localized: "Input source lock mode"))
                featureRow(icon: "command", text: String(localized: "⌘⌥P to pause/resume"))
            }
            Spacer()
        }
        .padding()
    }

    private var readyPage: some View {
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 64))
                .foregroundStyle(.green)
            Text(String(localized: "You're All Set!"))
                .font(.title)
                .fontWeight(.bold)
            Text(String(localized: "Open Settings from the menu bar to add your first rule. InputGuard will start guarding your input source immediately."))
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)
            Spacer()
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
