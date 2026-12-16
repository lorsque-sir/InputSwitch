import Foundation
import UserNotifications

class NotificationManager: ObservableObject {
    @Published var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Constants.notificationEnabledKey) }
    }

    init() {
        isEnabled = UserDefaults.standard.object(forKey: Constants.notificationEnabledKey) as? Bool ?? false
    }

    func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
            if let error {
                Logger.shared.log("Notification permission error: \(error)")
            }
            Logger.shared.log("Notification permission granted: \(granted)")
        }
    }

    func sendSwitchNotification(to inputSourceName: String, app: String) {
        guard isEnabled else { return }

        let content = UNMutableNotificationContent()
        content.title = String(localized: "Input Source Switched")
        content.body = "\(app) → \(inputSourceName)"
        content.sound = nil

        let request = UNNotificationRequest(
            identifier: UUID().uuidString,
            content: content,
            trigger: nil
        )

        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                Logger.shared.log("Failed to send notification: \(error)")
            }
        }
    }
}
