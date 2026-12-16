import Foundation
import AppKit

class AppSwitchMonitor: ObservableObject {
    @Published var activeApp: NSRunningApplication?

    var onAppSwitch: ((NSRunningApplication) -> Void)?

    private var observer: NSObjectProtocol?

    func startMonitoring() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self,
                  let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            else { return }

            self.activeApp = app
            self.onAppSwitch?(app)
        }
    }

    func stopMonitoring() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            self.observer = nil
        }
    }

    deinit {
        stopMonitoring()
    }
}
