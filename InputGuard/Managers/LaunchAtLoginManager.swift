import Foundation
import ServiceManagement

class LaunchAtLoginManager: ObservableObject {
    @Published var isEnabled: Bool = false

    init() {
        isEnabled = SMAppService.mainApp.status == .enabled
    }

    func toggle() {
        do {
            if isEnabled {
                try SMAppService.mainApp.unregister()
                isEnabled = false
                Logger.shared.log("Launch at login disabled")
            } else {
                try SMAppService.mainApp.register()
                isEnabled = true
                Logger.shared.log("Launch at login enabled")
            }
        } catch {
            Logger.shared.log("Launch at login toggle failed: \(error)")
        }
    }
}
