import SwiftUI
import CoreText

// MARK: - 调色板

extension Color {
    // VSCode Dark+ 配色
    static let pxBg = Color(hex: 0x1E1E1E)      // 编辑器背景
    static let pxText = Color(hex: 0xD4D4D4)    // 主文字
    static let pxCursor = Color(hex: 0xAEAFAD)  // 光标
    static let pxInk2 = Color(hex: 0x808080)    // 次要灰（注释/例句翻译）
    static let pxCyan = Color(hex: 0x569CD6)    // 关键字蓝（标签/强调）
    static let lcdText = Color(hex: 0x9CDCFE)   // 变量浅蓝（音标）
    static let sgGreen = Color(hex: 0x4EC9B0)   // 类型青绿（词条/圆点/引用）
    static let sgRed = Color(hex: 0xCE9178)     // 字符串橙（词头/次要强调）
    static let pxCode = Color(hex: 0xB5CEA8)    // 数字/常量浅绿

    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

// MARK: - 点阵字体（缝合像素，OFL 协议）

enum PixelFont {
    static let postScriptName = "Fusion-Pixel-12px-Mono-zh-Hans-Regular"

    /// App 启动时调用一次
    static func register() {
        guard let url = Bundle.main.url(forResource: "fusion-pixel-12px-monospaced-zh_hans", withExtension: "ttf") else {
            NSLog("PixelFont: 找不到字体文件")
            return
        }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
    }

    static func font(_ size: CGFloat) -> Font {
        .custom(postScriptName, size: size)
    }
}
