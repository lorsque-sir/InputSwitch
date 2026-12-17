import Foundation
import AppKit
import AudioToolbox

class SoundManager: ObservableObject {
    @Published var isEnabled: Bool {
        didSet { UserDefaults.standard.set(isEnabled, forKey: Constants.soundEnabledKey) }
    }
    private var cachedSwitchSound: NSSound?

    init() {
        isEnabled = UserDefaults.standard.object(forKey: Constants.soundEnabledKey) as? Bool ?? true
    }

    func playSwitch() {
        guard isEnabled else { return }

        if cachedSwitchSound == nil {
            cachedSwitchSound = NSSound(named: .init("Tink"))
            cachedSwitchSound?.volume = 0.3
        }
        if let sound = cachedSwitchSound {
            sound.volume = 0.3
            sound.play()
        } else {
            AudioServicesPlaySystemSound(1104)
        }
    }
}
