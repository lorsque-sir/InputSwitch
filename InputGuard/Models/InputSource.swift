import Foundation
import Carbon

struct InputSource: Identifiable, Hashable {
    let id: String
    let localizedName: String
    let iconURL: URL?
    let tisInputSource: TISInputSource

    var isSelectCapable: Bool {
        guard let raw = TISGetInputSourceProperty(tisInputSource, kTISPropertyInputSourceIsSelectCapable) else {
            return false
        }
        return Unmanaged<CFBoolean>.fromOpaque(raw).takeUnretainedValue() == kCFBooleanTrue
    }

    var category: String? {
        guard let raw = TISGetInputSourceProperty(tisInputSource, kTISPropertyInputSourceCategory) else {
            return nil
        }
        return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    }

    var isKeyboardInputSource: Bool {
        category == (kTISCategoryKeyboardInputSource as String)
    }

    /// 第三方/系统输入法（输入模式），区别于纯键盘布局（ABC、U.S. 等）
    var isInputMethod: Bool {
        guard let raw = TISGetInputSourceProperty(tisInputSource, kTISPropertyInputSourceType) else {
            return false
        }
        let type = Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
        return type == (kTISTypeKeyboardInputMode as String)
            || type == (kTISTypeKeyboardInputMethodWithoutModes as String)
    }

    static func == (lhs: InputSource, rhs: InputSource) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}
