import AppKit
import ApplicationServices
import SwiftUI

class IndicatorWindowController {
    private var window: NSWindow?
    /// 复用 hosting view，避免每次显示指示器都重建 SwiftUI 容器
    private var hostView: NSHostingView<IndicatorView>?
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
        hideTimer?.invalidate()

        if window == nil {
            createWindow()
        }

        if let hostView {
            hostView.rootView = IndicatorView(inputSourceName: inputSourceName)
        } else {
            let view = NSHostingView(rootView: IndicatorView(inputSourceName: inputSourceName))
            view.frame = NSRect(x: 0, y: 0, width: 200, height: 60)
            hostView = view
            window?.contentView = view
        }

        window?.setFrameOrigin(indicatorOrigin())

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

    // MARK: - 定位

    private let indicatorSize = NSSize(width: 200, height: 60)

    /// 指示器优先出现在当前输入框/光标附近，其次鼠标位置，最后屏幕顶部中央
    private func indicatorOrigin() -> NSPoint {
        let size = indicatorSize
        var anchor: NSPoint?
        let elemFrame = focusedElementGlobalFrame()
        if let ef = elemFrame {
            let padded = ef.insetBy(dx: -80, dy: -80)
            // kAXBoundsForRange 的坐标系各应用实现不一：既可能是屏幕绝对坐标，
            // 也可能是相对焦点元素的坐标。两种都试，取落在元素框附近的那一个。
            if let candidates = caretQuartzCandidates(), let first = candidates.first(where: { padded.contains($0) }) {
                anchor = first
            } else {
                anchor = NSPoint(x: ef.midX, y: ef.minY)
            }
        } else if let caret = caretQuartzCandidates()?.first {
            anchor = caret
        } else {
            anchor = NSEvent.mouseLocation
        }

        guard let a = anchor else {
            let vf = NSScreen.main?.visibleFrame ?? .zero
            return NSPoint(x: vf.midX - size.width / 2, y: vf.maxY - size.height - 20)
        }

        var origin = NSPoint(x: a.x - size.width / 2, y: a.y - size.height - 8)
        let screen = NSScreen.screens.first { $0.frame.contains(a) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            if origin.y < vf.minY { origin.y = a.y + 8 }
            origin.x = min(max(origin.x, vf.minX + 4), vf.maxX - size.width - 4)
            origin.y = min(max(origin.y, vf.minY + 4), vf.maxY - size.height - 4)
        }
        return origin
    }

    /// 当前焦点元素的外框（AppKit 全局坐标），通过辅助功能读取
    private func focusedElementGlobalFrame() -> CGRect? {
        guard let element = focusedAXElement() else { return nil }
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let p = posRef, let s = sizeRef,
              CFGetTypeID(p) == AXValueGetTypeID(), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        let bottom = cocoaGlobal(fromQuartz: NSPoint(x: point.x + size.width / 2, y: point.y + size.height))
        let top = cocoaGlobal(fromQuartz: NSPoint(x: point.x, y: point.y))
        return CGRect(x: bottom.x - size.width / 2, y: bottom.y, width: size.width, height: top.y - bottom.y)
    }

    /// 文本光标可能的屏幕位置（AppKit 全局坐标），按可能性排序；非文本输入框返回 nil
    private func caretQuartzCandidates() -> [NSPoint]? {
        guard let element = focusedAXElement() else { return nil }
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &rangeRef) == .success,
              let r = rangeRef, CFGetTypeID(r) == AXValueGetTypeID() else { return nil }
        var boundsRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXBoundsForRangeParameterizedAttribute as CFString,
            r,
            &boundsRef
        ) == .success, let b = boundsRef, CFGetTypeID(b) == AXValueGetTypeID() else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(b as! AXValue, .cgRect, &rect), rect.height > 0 else { return nil }
        let caret = NSPoint(x: rect.midX, y: rect.maxY)
        var candidates: [NSPoint] = []
        // 先当作屏幕绝对坐标
        candidates.append(cocoaGlobal(fromQuartz: caret))
        // 再当作相对焦点元素的坐标，需叠加元素左上角
        var posRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
           let p = posRef, CFGetTypeID(p) == AXValueGetTypeID() {
            var elementOrigin = CGPoint.zero
            if AXValueGetValue(p as! AXValue, .cgPoint, &elementOrigin) {
                candidates.append(cocoaGlobal(fromQuartz: NSPoint(
                    x: elementOrigin.x + caret.x,
                    y: elementOrigin.y + caret.y
                )))
            }
        }
        return candidates
    }

    private func focusedAXElement() -> AXUIElement? {
        guard AXIsProcessTrusted(),
              let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let appElement = AXUIElementCreateApplication(app.processIdentifier)
        var focusedRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            appElement,
            kAXFocusedUIElementAttribute as CFString,
            &focusedRef
        ) == .success, let ref = focusedRef else { return nil }
        return (ref as! AXUIElement)
    }

    /// AX 坐标以主屏左上角为原点、y 向下；AppKit 以主屏左下角为原点、y 向上
    private func cocoaGlobal(fromQuartz point: NSPoint) -> NSPoint {
        // AX 坐标以主屏为基准，必须用 main 而非 screens.first（后者不一定是主屏，多屏时会错位）
        let primaryHeight = NSScreen.main?.frame.height ?? 0
        return NSPoint(x: point.x, y: primaryHeight - point.y)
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
