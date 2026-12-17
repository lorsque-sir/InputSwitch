import XCTest
@testable import InputGuard

final class InputGuardEngineTests: XCTestCase {
    func testSystemResetDetection() {
        let engine = InputGuardEngine()
        // 从中文输入法切到系统 ABC：视为系统重置
        XCTAssertTrue(engine.isLikelySystemReset(
            from: "com.apple.inputmethod.TCIM",
            to: "com.apple.keylayout.ABC"
        ))
        // 从 ABC 切到中文输入法：用户主动切换，不是重置
        XCTAssertFalse(engine.isLikelySystemReset(
            from: "com.apple.keylayout.ABC",
            to: "com.apple.inputmethod.TCIM"
        ))
        // 两个系统布局之间切换：不是重置
        XCTAssertFalse(engine.isLikelySystemReset(
            from: "com.apple.keylayout.ABC",
            to: "com.apple.keylayout.US"
        ))
        // 相同输入法：不是重置
        XCTAssertFalse(engine.isLikelySystemReset(
            from: "com.apple.inputmethod.TCIM",
            to: "com.apple.inputmethod.TCIM"
        ))
    }
}
