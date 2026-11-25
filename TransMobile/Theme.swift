import SwiftUI
import CoreText

// MARK: - 调色板

extension Color {
    // 与 iPhone 版一致：纯黑底 + 白字 + 鱿鱼红绿
    static let pxBg = Color.black
    static let pxText = Color.white
    static let pxCursor = Color(hex: 0x66FF88)  // 光标绿
    static let pxInk2 = Color(hex: 0x4A5B8C)    // 次要蓝灰
    static let pxCyan = Color(hex: 0x1E7FE0)    // 蓝（标签/强调）
    static let lcdText = Color(hex: 0x9BBC0F)
    static let sgGreen = Color(hex: 0x66FF88)   // 鱿鱼绿（音标/圆点/引用）
    static let sgRed = Color(hex: 0xFF2B2B)     // 鱿鱼红
    static let pxPurple = Color(hex: 0xD8B4FE)   // 亮紫（查词词头）
    static let pxSky = Color(hex: 0x9CDCFE)      // 浅蓝（例句）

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
