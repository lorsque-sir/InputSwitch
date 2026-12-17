import Foundation
import os

class Logger {
    static let shared = Logger()

    private let osLog = os.Logger(subsystem: Bundle.main.bundleIdentifier ?? "com.inputguard", category: "InputGuard")

    private init() {}

    func log(_ message: String) {
        osLog.info("\(message, privacy: .private)")
        #if DEBUG
        print("[InputGuard] \(message)")
        #endif
    }

    func error(_ message: String) {
        osLog.error("\(message, privacy: .private)")
        #if DEBUG
        print("[InputGuard ERROR] \(message)")
        #endif
    }
}
