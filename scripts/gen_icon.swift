// 生成 1024x1024 的 App 图标：靛紫渐变底 + 白色「译」字
// 用法: swift gen_icon.swift <输出路径>
// 注意: 用 NSBitmapImageRep 固定像素尺寸，避免 Retina 屏幕把图渲染成 2x
import AppKit

let size = 1024
guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else { exit(1) }

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
guard let ctx = NSGraphicsContext.current?.cgContext else { exit(1) }

let f = CGFloat(size)

// 渐变背景
let colors = [
    NSColor(calibratedRed: 0.42, green: 0.39, blue: 0.96, alpha: 1).cgColor,
    NSColor(calibratedRed: 0.61, green: 0.36, blue: 0.94, alpha: 1).cgColor
] as CFArray
let gradient = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: colors,
    locations: [0, 1]
)!
ctx.drawLinearGradient(
    gradient,
    start: CGPoint(x: 0, y: f),
    end: CGPoint(x: f, y: 0),
    options: []
)

// 右上角装饰圆
ctx.setFillColor(NSColor.white.withAlphaComponent(0.10).cgColor)
ctx.fillEllipse(in: CGRect(x: f * 0.62, y: -f * 0.28, width: f * 0.65, height: f * 0.65))

// 左下角装饰圆
ctx.setFillColor(NSColor.black.withAlphaComponent(0.08).cgColor)
ctx.fillEllipse(in: CGRect(x: -f * 0.25, y: f * 0.60, width: f * 0.60, height: f * 0.60))

// 中央「译」字
let font = NSFont.systemFont(ofSize: 560, weight: .bold)
let attrs: [NSAttributedString.Key: Any] = [
    .font: font,
    .foregroundColor: NSColor.white
]
let text = "译" as NSString
let textSize = text.size(withAttributes: attrs)
text.draw(
    at: NSPoint(x: (f - textSize.width) / 2, y: (f - textSize.height) / 2),
    withAttributes: attrs
)

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try! png.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("icon written to \(CommandLine.arguments[1])")
