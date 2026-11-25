import SwiftUI

// MARK: - 老电视 CRT 扫描线覆盖层
// 参数照搬 squid-game-price-board 的 crt preset「consumer-tv」：
// 扫描线 300 线、厚度 0.68、暗化到 38%、向上缓慢滚动（速度 0.8）

struct TVScanlines: View {
    /// 非 nil 时渲染静态的一帧（用于导出）
    var staticTime: Double? = nil

    // 扫描线
    var count: Double = 300.0
    var thickness: Double = 0.68
    var intensity: Double = 0.6
    var lineHeight: CGFloat = 1
    var speed: Double = 0.8

    // 竖向栅格（RGB 子像素）
    var grilleAlpha: Double = 0.032
    var grillePeriod: CGFloat = 3

    // 滚动刷新亮带
    var bandIntensity: Double = 0.035
    var bandCycle: Double = 8.0

    // 闪烁
    var flickerAmount: Double = 0.05
    var flickerHz: Double = 3.2

    private var minIntensity: Double {
        0.8 + (0.1 - 0.8) * intensity
    }

    var body: some View {
        Group {
            if let t = staticTime {
                screen(at: t, flicker: false)
            } else {
                TimelineView(.periodic(from: .now, by: 1.0 / 30.0)) { context in
                    screen(at: context.date.timeIntervalSinceReferenceDate, flicker: true)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    private func screen(at t: Double, flicker: Bool) -> some View {
        Canvas { ctx, size in
            drawGrille(ctx, size)
            drawScanlines(ctx, size, t)
            drawRollingBand(ctx, size, t)
        }
        // 闪烁：整层透明度轻微起伏（低频，不刺眼）
        .opacity(flicker
                 ? 1.0 - flickerAmount + flickerAmount * (0.5 + 0.5 * cos(t * flickerHz * 2 * .pi))
                 : 1.0)
    }

    /// 竖向栅格：1pt 宽的红/绿/蓝细条，3pt 一个循环
    private func drawGrille(_ ctx: GraphicsContext, _ size: CGSize) {
        guard grilleAlpha > 0 else { return }
        var x: CGFloat = 0
        var i = 0
        let colors: [(Color, Double)] = [
            (Color(red: 1, green: 0, blue: 0), grilleAlpha),
            (Color(red: 0, green: 1, blue: 0), grilleAlpha * 0.4),
            (Color(red: 0, green: 0, blue: 1), grilleAlpha)
        ]
        while x < size.width {
            let (color, alpha) = colors[i % 3]
            ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)),
                     with: .color(color.opacity(alpha)))
            x += grillePeriod
            i += 1
        }
    }

    /// 横向扫描线：正弦分布，缓慢向上漂移
    private func drawScanlines(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
        var y: CGFloat = 0
        while y < size.height {
            let uvY = (Double(y) + 0.5) / Double(size.height) + t * speed
            let pattern = sin(uvY * count * .pi * 2.0)
            let mask = Self.smoothstep(-thickness, thickness, pattern)
            let value = minIntensity + (1 - minIntensity) * mask
            let alpha = 1 - value
            if alpha > 0.01 {
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: lineHeight)),
                         with: .color(.black.opacity(alpha)))
            }
            y += lineHeight
        }
    }

    /// 滚动刷新亮带：一条很淡的亮带自下而上扫过
    private func drawRollingBand(_ ctx: GraphicsContext, _ size: CGSize, _ t: Double) {
        guard bandIntensity > 0, size.height > 0 else { return }
        let bandHeight = size.height * 0.32
        let progress = (t / bandCycle).truncatingRemainder(dividingBy: 1)
        let y = size.height - progress * (size.height + bandHeight)

        let gradient = Gradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .white.opacity(bandIntensity), location: 0.5),
            .init(color: .clear, location: 1)
        ])
        let rect = CGRect(x: 0, y: y, width: size.width, height: bandHeight)
        ctx.fill(Path(rect),
                 with: .linearGradient(gradient,
                                       startPoint: CGPoint(x: 0, y: rect.minY),
                                       endPoint: CGPoint(x: 0, y: rect.maxY)))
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
