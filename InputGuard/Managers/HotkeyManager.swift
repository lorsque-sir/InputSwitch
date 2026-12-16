import Foundation
import AppKit

class HotkeyManager: ObservableObject {
    var onToggleGuard: (() -> Void)?

    private var globalMonitor: Any?
    private var localMonitor: Any?

    func startListening() {
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyEvent(event)
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            self?.handleKeyEvent(event)
            return event
        }
    }

    func stopListening() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
    }

    private func handleKeyEvent(_ event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        // Command + Option + P
        if flags == [.command, .option] && event.charactersIgnoringModifiers == "p" {
            onToggleGuard?()
        }
    }

    deinit {
        stopListening()
    }
}
