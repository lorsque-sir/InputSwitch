import Foundation
import AppKit
import AudioToolbox

class SoundManager: ObservableObject {
    @Published var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Constants.soundEnabledKey) }
    }

    init() {
        isEnabled = UserDefaults.standard.object(forKey: Constants.soundEnabledKey) as? Bool ?? true
    }

    func playSwitch() {
        guard isEnabled else { return }

        if let sound = NSSound(named: .init("Tink")) {
            sound.volume = 0.3
            sound.play()
        } else {
            AudioServicesPlaySystemSound(1104)
        }
    }
}
