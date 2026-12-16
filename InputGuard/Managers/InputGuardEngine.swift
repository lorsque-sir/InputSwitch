import Foundation
import Combine

class InputGuardEngine: ObservableObject {
    @Published var isGuardEnabled: Bool {
        didSet { UserDefaults.standard.set(isGuardEnabled, forKey: Constants.guardEnabledKey) }
    }
    @Published var isLocked: Bool = false

    var inputSourceManager: InputSourceManager?
    var onGuardRestored: ((String) -> Void)?

    private var expectedInputSourceID: String?
    private var lastUserSwitchTime: Date = .distantPast
    private var lastProgrammaticSwitchTime: Date = .distantPast
    private var debounceTimer: Timer?

    private let debounceInterval: TimeInterval = 0.15

    init() {
        isGuardEnabled = UserDefaults.standard.object(forKey: Constants.guardEnabledKey) as? Bool ?? true
    }

    func startGuarding() {
        inputSourceManager?.addInputSourceChangeHandler { [weak self] oldID, newID in
            self?.handleInputSourceChange(from: oldID, to: newID)
        }
    }

    func setExpectedInputSource(_ id: String) {
        expectedInputSourceID = id
        lastProgrammaticSwitchTime = Date()
    }

    func toggleGuard() {
        isGuardEnabled.toggle()
        Logger.shared.log("Guard \(isGuardEnabled ? "enabled" : "disabled")")
    }

    func toggleLock() {
        isLocked.toggle()
        if isLocked, let currentID = inputSourceManager?.currentInputSourceID {
            expectedInputSourceID = currentID
        }
        Logger.shared.log("Lock mode \(isLocked ? "ON" : "OFF"), locked to: \(expectedInputSourceID ?? "none")")
    }

    private func handleInputSourceChange(from oldID: String, to newID: String) {
        guard isGuardEnabled else { return }
        guard let expected = expectedInputSourceID, newID != expected else { return }

        let timeSinceProgrammatic = Date().timeIntervalSince(lastProgrammaticSwitchTime)
        if timeSinceProgrammatic < 0.5 {
            return
        }

        let timeSinceLastUser = Date().timeIntervalSince(lastUserSwitchTime)
        if timeSinceLastUser < 0.3 {
            return
        }

        if isLocked {
            restoreInputSource(to: expected)
            return
        }

        if isLikelySystemReset(from: oldID, to: newID) {
            debounceTimer?.invalidate()
            debounceTimer = Timer.scheduledTimer(withTimeInterval: debounceInterval, repeats: false) { [weak self] _ in
                self?.restoreInputSource(to: expected)
            }
        } else {
            expectedInputSourceID = newID
            lastUserSwitchTime = Date()
        }
    }

    private func isLikelySystemReset(from oldID: String, to newID: String) -> Bool {
        let systemKeyboardIDs = [
            "com.apple.keylayout.ABC",
            "com.apple.keylayout.US",
            "com.apple.keylayout.USInternational-PC",
            "com.apple.keylayout.British",
        ]
        return systemKeyboardIDs.contains(newID) && !systemKeyboardIDs.contains(oldID)
    }

    private func restoreInputSource(to id: String) {
        lastProgrammaticSwitchTime = Date()
        if inputSourceManager?.switchTo(id: id) == true {
            Logger.shared.log("Guard restored input source to: \(id)")
            onGuardRestored?(id)
        }
    }
}
