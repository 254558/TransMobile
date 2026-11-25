import SwiftUI

// MARK: - 老电视 CRT 扫描线覆盖层
// 参数照搬 squid-game-price-board 的 crt preset「consumer-tv」：
// 扫描线 300 线、厚度 0.68、暗化到 38%、向上缓慢滚动（速度 0.8）

struct TVScanlines: View {
    /// 非 nil 时渲染静态的一帧（用于 PDF 导出）
    var staticTime: Double? = nil
    var count: Double = 300.0       // 扫描线数量
    var thickness: Double = 0.68    // thicknessFactor = mix(0.05, 0.95, 0.7)
    var intensity: Double = 0.6
    var lineHeight: CGFloat = 1     // 单条线高度（PDF 导出加粗更明显）
    private let speed = 0.8         // lineSpeed

    // 闪烁：随机漫步式明暗抖动（不是周期正弦，节奏不重复）
    var flickerAmount: Double = 0.07
    var flickerRate: Double = 0.7     // 每秒变化频次，越低越慢

    private var minIntensity: Double {
        0.8 + (0.1 - 0.8) * intensity  // 0.38
    }

    var body: some View {
        Group {
            if let t = staticTime {
                canvas(at: t)
            } else {
                TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { context in
                    canvas(at: context.date.timeIntervalSinceReferenceDate)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func canvas(at t: Double) -> some View {
        Canvas { ctx, size in
            // 闪烁：整屏压黑，明暗随正弦起伏（夸张档非常明显）
            if flickerAmount > 0 {
                ctx.fill(Path(CGRect(origin: .zero, size: size)),
                         with: .color(.black.opacity(flickerLevel(t))))
            }

            var y: CGFloat = 0
            while y < size.height {
                // 与 shader 一致：animatedUV.y -= time * lineSpeed（向上滚动）
                let uvY = (Double(y) + 0.5) / Double(size.height) + t * speed
                let pattern = sin(uvY * count * .pi * 2.0)
                let mask = Self.smoothstep(-thickness, thickness, pattern)
                let offset = minIntensity + (1 - minIntensity) * mask
                let alpha = 1 - offset
                if alpha > 0.01 {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: lineHeight)),
                             with: .color(.black.opacity(alpha)))
                }
                y += lineHeight
            }
        }
    }

    /// 缓慢、无规律的明暗值：在相邻两个随机点之间平滑插值（哈希噪声）
    private func flickerLevel(_ t: Double) -> Double {
        let x = t * flickerRate
        let i = floor(x)
        let f = x - i
        let smooth = f * f * (3 - 2 * f)
        let a = Self.hashNoise(i)
        let b = Self.hashNoise(i + 1)
        return (a + (b - a) * smooth) * flickerAmount
    }

    private static func hashNoise(_ n: Double) -> Double {
        let v = sin(n * 12.9898) * 43758.5453
        return v - floor(v)
    }

    private static func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - e0) / (e1 - e0)))
        return t * t * (3 - 2 * t)
    }
}

// MARK: - CRT 暗角（自实现：像素块径向渐变，模拟显像管立体感）

struct CRTVignette: View {
    var cell: CGFloat = 8                // 像素块大小
    var inner: Double = 0.62             // 内圈（不暗）
    var strength: Double = 0.38          // 边缘暗化强度

    var body: some View {
        Canvas { ctx, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let maxDist = hypot(size.width / 2, size.height / 2)
            var gy: CGFloat = 0
            while gy < size.height {
                var gx: CGFloat = 0
                while gx < size.width {
                    let d = hypot(gx + cell / 2 - center.x, gy + cell / 2 - center.y) / maxDist
                    let a = Self.smoothstep(inner, 1.0, d) * strength
                    if a > 0.005 {
                        ctx.fill(Path(CGRect(x: gx, y: gy, width: cell, height: cell)),
                                 with: .color(.black.opacity(a)))
                    }
                    gx += cell
                }
                gy += cell
            }
        }
        .allowsHitTesting(false)
    }

    private static func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - e0) / (e1 - e0)))
        return t * t * (3 - 2 * t)
    }
}

// MARK: - CRT 文字效果（自实现：色差红蓝错位 + 磷光辉光）

struct CRTTextEffect: ViewModifier {
    var glowRadius: CGFloat = 1.2
    var glowOpacity: Double = 0.25
    var shift: CGFloat = 0.5   // 色差错位量
    var enabled: Bool = true

    func body(content: Content) -> some View {
        if !enabled {
            content
        } else {
            ZStack {
                // 仅保留磷光辉光（柔光），去掉彩色描边，避免每个字都带红绿边
                content
                    .blur(radius: glowRadius)
                    .opacity(glowOpacity)
                content
            }
        }
    }
}

extension View {
    func crtText(enabled: Bool = true,
                 glowRadius: CGFloat = 1.2,
                 glowOpacity: Double = 0.25,
                 shift: CGFloat = 0.5) -> some View {
        modifier(CRTTextEffect(glowRadius: glowRadius,
                               glowOpacity: glowOpacity,
                               shift: shift,
                               enabled: enabled))
    }
}

// MARK: - 加载动画（省略号）

struct LoadingDots: View {
    let text: String

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.3)) { context in
            let n = Int(context.date.timeIntervalSinceReferenceDate / 0.3) % 4
            HStack(spacing: 0) {
                Text(text)
                Text(String(repeating: ".", count: n))
            }
            .font(PixelFont.font(18))
            .foregroundColor(.pxInk2)
        }
    }
}

// MARK: - 方向标签

struct DirectionChip: View {
    let source: String
    let target: String

    var body: some View {
        HStack(spacing: 4) {
            Text(langName(source))
            Text(">")
            Text(langName(target))
        }
        .font(PixelFont.font(14))
        .foregroundColor(.sgGreen)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
    }

    private func langName(_ code: String) -> String {
        switch code {
        case "zh": return "中"
        case "en": return "英"
        case "ja": return "日"
        default: return code
        }
    }
}

// MARK: - 像素图标（最近邻放大保锐利）

struct PixelIcon: View {
    let name: String
    var size: CGFloat = 26

    var body: some View {
        Image(name)
            .resizable()
            .interpolation(.none)
            .frame(width: size, height: size)
    }
}

// MARK: - 弧面管（明显版）
// 用「沿圆角轮廓向内逐渐变暗的多层描边」模拟显像管鼓起的边缘：
// 直线边缘窄、四角宽，视觉上就是玻璃曲面；再补一道外缘高光当玻璃反光。

struct CRTCurve: View {
    var cornerRadius: CGFloat = 44     // 屏幕圆角（越大越像球面）
    var layers: Int = 30               // 暗带层数
    var thickness: CGFloat = 2.4       // 每层线宽
    var darkness: Double = 0.62        // 最外层暗度
    var rimLight: Double = 0.16        // 玻璃边缘反光强度

    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in
                drawCurveBand(ctx, size)
                drawRim(ctx, size)
            }
        }
        .allowsHitTesting(false)
    }

    /// 沿圆角矩形轮廓由外向内叠加暗描边，形成曲面暗带
    private func drawCurveBand(_ ctx: GraphicsContext, _ size: CGSize) {
        guard layers > 0, size.width > 0, size.height > 0 else { return }
        for i in 0..<layers {
            let progress = CGFloat(i) / CGFloat(max(layers - 1, 1))
            let inset = CGFloat(i) * thickness * 0.9
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: inset, dy: inset)
            guard rect.width > 4, rect.height > 4 else { break }
            let radius = max(6, cornerRadius - inset * 0.85)
            let path = Path(roundedRect: rect, cornerRadius: radius, style: .continuous)
            // 越靠外越暗，向内快速衰减
            let alpha = darkness * pow(1 - Double(progress), 2.2)
            if alpha > 0.004 {
                ctx.stroke(path, with: .color(.black.opacity(alpha)), lineWidth: thickness)
            }
        }
    }

    /// 外缘高光：玻璃反光
    private func drawRim(_ ctx: GraphicsContext, _ size: CGSize) {
        guard rimLight > 0 else { return }
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: 0.75, dy: 0.75)
        let path = Path(roundedRect: rect, cornerRadius: cornerRadius, style: .continuous)
        ctx.stroke(path, with: .color(.white.opacity(rimLight)), lineWidth: 1.5)
    }
}

