import AppKit
import SwiftUI

class IndicatorWindowController {
    private var window: NSWindow?
    private var hideTimer: Timer?
    private let inputSourceManager: InputSourceManager

    @AppStorage(Constants.indicatorEnabledKey) private var isEnabled = true

    init(inputSourceManager: InputSourceManager) {
        self.inputSourceManager = inputSourceManager

        inputSourceManager.addInputSourceChangeHandler { [weak self] _, _ in
            guard let self, self.isEnabled else { return }
            DispatchQueue.main.async {
                self.show(inputSourceName: self.inputSourceManager.currentInputSourceName)
            }
        }
    }

    func show(inputSourceName: String) {
        guard isEnabled else { return }

        hideTimer?.invalidate()

        if window == nil {
            createWindow()
        }

        let hostView = NSHostingView(rootView: IndicatorView(inputSourceName: inputSourceName))
        hostView.frame = NSRect(x: 0, y: 0, width: 200, height: 60)
        window?.contentView = hostView

        guard let screen = NSScreen.main else { return }
        let screenFrame = screen.visibleFrame
        let x = screenFrame.midX - 100
        let y = screenFrame.maxY - 80
        window?.setFrameOrigin(NSPoint(x: x, y: y))

        window?.alphaValue = 0
        window?.orderFront(nil)

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            window?.animator().alphaValue = 1.0
        }

        hideTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.5
                self?.window?.animator().alphaValue = 0
            }, completionHandler: {
                self?.window?.orderOut(nil)
            })
        }
    }

    private func createWindow() {
        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 60),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        w.isOpaque = false
        w.backgroundColor = .clear
        w.level = .floating
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        w.ignoresMouseEvents = true
        w.hasShadow = true
        window = w
    }
}

struct IndicatorView: View {
    let inputSourceName: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "keyboard")
                .font(.title3)
            Text(inputSourceName)
                .font(.system(.body, weight: .medium))
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
    }
}
