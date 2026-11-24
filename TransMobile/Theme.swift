import SwiftUI
import CoreText

// MARK: - 调色板

extension Color {
    static let pxInk2 = Color(hex: 0x4A5B8C)    // 次要蓝灰
    static let pxCyan = Color(hex: 0x1E7FE0)    // 蓝（词性/操作）
    static let lcdText = Color(hex: 0x9BBC0F)   // 光标绿（备用）
    static let sgGreen = Color(hex: 0x66FF88)   // 鱿鱼奖金榜绿
    static let sgRed = Color(hex: 0xFF2B2B)     // 鱿鱼奖金榜红/音标/喇叭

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
