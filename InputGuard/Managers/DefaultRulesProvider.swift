import Foundation
import AppKit

enum DefaultRulesProvider {

    struct Preset {
        let appBundleID: String
        let appName: String
        let inputSourceID: String
        let inputSourceName: String
        let category: Category
    }

    enum Category: String, CaseIterable {
        case devTool = "开发工具"
        case terminal = "终端"
        case communication = "通讯聊天"
        case noteWriting = "笔记写作"
        case browser = "浏览器"
        case aiAssistant = "AI 助手"
    }

    static let abc = "com.apple.keylayout.ABC"
    static let abcName = "ABC"
    static let weType = "com.tencent.inputmethod.wetype.pinyin"
    static let weTypeName = "微信输入法"

    static let allPresets: [Preset] = [
        // 开发工具 → 微信输入法（用户在 WeType 内用 Shift 切中英文，避免系统 ABC 被重置问题）
        Preset(appBundleID: "com.apple.dt.Xcode", appName: "Xcode", inputSourceID: weType, inputSourceName: weTypeName, category: .devTool),
        Preset(appBundleID: "com.todesktop.230313mzl4w4u92", appName: "Cursor", inputSourceID: weType, inputSourceName: weTypeName, category: .devTool),
        Preset(appBundleID: "com.microsoft.VSCode", appName: "Visual Studio Code", inputSourceID: weType, inputSourceName: weTypeName, category: .devTool),
        Preset(appBundleID: "com.google.android.studio", appName: "Android Studio", inputSourceID: weType, inputSourceName: weTypeName, category: .devTool),
        Preset(appBundleID: "dev.zed.Zed", appName: "Zed", inputSourceID: weType, inputSourceName: weTypeName, category: .devTool),
        Preset(appBundleID: "cn.trae.app", appName: "Trae CN", inputSourceID: weType, inputSourceName: weTypeName, category: .devTool),
        Preset(appBundleID: "com.trae.app", appName: "Trae", inputSourceID: weType, inputSourceName: weTypeName, category: .devTool),
        Preset(appBundleID: "com.torusknot.SourceTreeNotMAS", appName: "Sourcetree", inputSourceID: weType, inputSourceName: weTypeName, category: .devTool),
        Preset(appBundleID: "cn.apifox.app", appName: "Apifox", inputSourceID: weType, inputSourceName: weTypeName, category: .devTool),

        // 终端 → 微信输入法
        Preset(appBundleID: "com.apple.Terminal", appName: "Terminal", inputSourceID: weType, inputSourceName: weTypeName, category: .terminal),
        Preset(appBundleID: "com.googlecode.iterm2", appName: "iTerm2", inputSourceID: weType, inputSourceName: weTypeName, category: .terminal),
        Preset(appBundleID: "dev.warp.Warp-Stable", appName: "Warp", inputSourceID: weType, inputSourceName: weTypeName, category: .terminal),
        Preset(appBundleID: "com.mitchellh.ghostty", appName: "Ghostty", inputSourceID: weType, inputSourceName: weTypeName, category: .terminal),

        // 通讯聊天 → 微信输入法
        Preset(appBundleID: "com.tencent.xinWeChat", appName: "微信", inputSourceID: weType, inputSourceName: weTypeName, category: .communication),
        Preset(appBundleID: "com.tencent.qq", appName: "QQ", inputSourceID: weType, inputSourceName: weTypeName, category: .communication),
        Preset(appBundleID: "com.electron.lark", appName: "飞书", inputSourceID: weType, inputSourceName: weTypeName, category: .communication),
        Preset(appBundleID: "ru.keepcoder.Telegram", appName: "Telegram", inputSourceID: weType, inputSourceName: weTypeName, category: .communication),
        Preset(appBundleID: "com.apple.MobileSMS", appName: "信息", inputSourceID: weType, inputSourceName: weTypeName, category: .communication),

        // 笔记写作 → 微信输入法
        Preset(appBundleID: "notion.id", appName: "Notion", inputSourceID: weType, inputSourceName: weTypeName, category: .noteWriting),
        Preset(appBundleID: "md.obsidian", appName: "Obsidian", inputSourceID: weType, inputSourceName: weTypeName, category: .noteWriting),
        Preset(appBundleID: "com.apple.Notes", appName: "备忘录", inputSourceID: weType, inputSourceName: weTypeName, category: .noteWriting),
        Preset(appBundleID: "com.kingsoft.wpsoffice.mac.global", appName: "WPS Office", inputSourceID: weType, inputSourceName: weTypeName, category: .noteWriting),
        Preset(appBundleID: "com.linnk.Linnk", appName: "Cubox", inputSourceID: weType, inputSourceName: weTypeName, category: .noteWriting),

        // AI 助手 → 微信输入法
        Preset(appBundleID: "com.bot.pc.doubao", appName: "豆包", inputSourceID: weType, inputSourceName: weTypeName, category: .aiAssistant),
        Preset(appBundleID: "com.google.GeminiMacOS", appName: "Gemini", inputSourceID: weType, inputSourceName: weTypeName, category: .aiAssistant),
    ]

    static func detectInstalledPresets() -> [Preset] {
        allPresets.filter { preset in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: preset.appBundleID) != nil
        }
    }

    static func generateDefaultRules() -> [AppRule] {
        detectInstalledPresets().map { preset in
            AppRule(
                appBundleID: preset.appBundleID,
                appName: preset.appName,
                inputSourceID: preset.inputSourceID,
                inputSourceName: preset.inputSourceName
            )
        }
    }

    static func presetsByCategory() -> [(Category, [Preset])] {
        let installed = detectInstalledPresets()
        return Category.allCases.compactMap { category in
            let presets = installed.filter { $0.category == category }
            return presets.isEmpty ? nil : (category, presets)
        }
    }
}
