import SwiftUI

// MARK: - 老电视 CRT 扫描线覆盖层
// 参数照搬 squid-game-price-board 的 crt preset「consumer-tv」：
// 扫描线 300 线、厚度 0.68、暗化到 38%、向上缓慢滚动（速度 0.8）

struct TVScanlines: View {
    /// 非 nil 时渲染静态的一帧（用于 PDF 导出 / Reduce Motion）
    var staticTime: Double? = nil
    /// false 时只渲染静态一帧（减弱动态效果），不跑 TimelineView
    var animated: Bool = true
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
            if let t = staticTime ?? (animated ? nil : 0.0) {
                canvas(at: t)
            } else {
                // 15fps：滚动很慢，视觉无差，省一半重绘
                TimelineView(.periodic(from: .now, by: 1.0 / 15.0)) { context in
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

/// 弯曲 5×5 棋盘矩阵 loader（借鉴 Curved Matrix：桶形曲率 + 棋盘圆角瓦片 + 亮度场）
/// state：generating（斜切扫描波）/ searching（游标探照）/ thinking（对角涟漪）
struct CurvedMatrixLoader: View {
    var size: CGFloat = 20
    var state: String = "generating"
    var tint: Color = .sgGreen
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            matrix(t: 0.6)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 20)) { context in
                matrix(t: context.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private func matrix(t: Double) -> some View {
        Canvas { ctx, _ in
            let curvature = 0.55
            let extent = 0.84
            let breathe = 1 + 0.016 * sin(t * 0.5)
            let rot = 0.048 * sin(t * 0.33)
            let cosR = cos(rot), sinR = sin(rot)
            let zoom: Double = state == "deciding" ? 1.05 : 1
            let tile = (size / 2.5) * 0.42

            func lum(_ gx0: Double, _ gy0: Double) -> Double {
                var gx = gx0
                if state == "generating" {
                    gx += 0.22 * sin(t * 3.2 - Double(Int(gy0)) * 1.1)
                }
                let dx = gx - 2.5, dy = gy0 - 2.5
                let dist = (dx * dx + dy * dy).squareRoot()
                let ang = atan2(dy, dx)

                switch state {
                case "searching":
                    // 亮底 + 暗色游标扫过：瓦片常亮，游标经过时从亮到暗
                    let path: [[Double]] = [[4.5, 3.5], [3.5, 4.5], [2.5, 3.5], [4.5, 1.5], [3.5, 2.5],
                                            [1.5, 4.5], [0.5, 3.5], [0.5, 1.5], [1.5, 2.5], [2.5, 1.5]]
                    let s = t * 1.5
                    let i = Int(s) % path.count
                    let j = (i + 1) % path.count
                    var f = s - Double(i)
                    f = f * f * (3 - 2 * f)
                    let px = path[i][0] + (path[j][0] - path[i][0]) * f
                    let py = path[i][1] + (path[j][1] - path[i][1]) * f
                    let q2 = (gx - px) * (gx - px) + (gy0 - py) * (gy0 - py)
                    return max(0.12, 0.92 * (1 - 0.88 * exp(-q2 / 1.2)))
                case "generating":
                    let w = 0.5 + 0.5 * sin(t * 2.8 - gy0 * 1.25 + gx * 0.22)
                    let sm = w * w * (3 - 2 * w)
                    return 0.15 + 0.85 * sm
                case "deciding":
                    let cx = 2.8 + 1.5 * sin(t * 0.85)
                    let cy = 2.5 + 1.3 * cos(t * 0.62)
                    let q2 = (gx - cx) * (gx - cx) + (gy0 - cy) * (gy0 - cy)
                    return 0.10 + 0.90 * exp(-q2 / 1.6) + 0.12 * (gx / 5)
                default: // thinking：对角涟漪
                    let w = 0.5 + 0.5 * sin(t * 2.2 - (gx * 1.05 + gy0 * 0.75))
                    let sm = w * w * (3 - 2 * w)
                    return 0.08 + 0.92 * sm
                }
                _ = dist; _ = ang; _ = dist
            }

            for row in 0..<5 {
                for col in 0..<5 {
                    guard (col + row) % 2 == 0 else { continue }   // 棋盘：12 块瓦片
                    let l = lum(Double(col) + 0.5, Double(row) + 0.5)
                    // 瓦片中心（域坐标 [-1,1]）→ 桶形曲率 → 缩放 → 旋转 → 屏幕坐标
                    var u = (Double(col) + 0.5) / 2.5 - 1
                    var v = (Double(row) + 0.5) / 2.5 - 1
                    let r2 = u * u + v * v
                    let k = curvature * 0.28
                    let factor = (1 + k * r2) / (1 + k * 0.68)
                    u *= factor / zoom
                    v *= factor / zoom
                    let ru = u * cosR - v * sinR
                    let rv = u * sinR + v * cosR
                    let sx = ((ru * extent * breathe) * 0.5 + 0.5) * size
                    let sy = ((rv * extent * breathe) * 0.5 + 0.5) * size
                    let rect = CGRect(x: sx - tile / 2, y: sy - tile / 2, width: tile, height: tile)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: tile * 0.28),
                             with: .color(tint.opacity(0.10 + 0.90 * l)))
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct LoadingDots: View {
    let text: String
    var matrix: String = "thinking"

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            CurvedMatrixLoader(size: 20, state: matrix)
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
}

// MARK: - 闪烁星屑文字（参考 magicui SparklesText）

/// magicui 的四角星路径（21×21 viewBox）
struct SparkleShape: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 21
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * s, y: rect.minY + y * s)
        }
        var p = Path()
        p.move(to: pt(9.82531, 0.843845))
        p.addCurve(to: pt(11.1746, 0.843845), control1: pt(10.0553, 0.215178), control2: pt(10.9446, 0.215178))
        p.addLine(to: pt(11.8618, 2.72026))
        p.addCurve(to: pt(13.5, 7.5), control1: pt(12.4006, 4.19229), control2: pt(12.3916, 6.39157))
        p.addCurve(to: pt(18.2797, 9.13822), control1: pt(14.6084, 8.60843), control2: pt(16.8077, 8.59935))
        p.addLine(to: pt(20.1561, 9.82534))
        p.addCurve(to: pt(20.1561, 11.1747), control1: pt(20.7858, 10.0553), control2: pt(20.7858, 10.9447))
        p.addLine(to: pt(18.2797, 11.8618))
        p.addCurve(to: pt(13.5, 13.5), control1: pt(16.8077, 12.4007), control2: pt(14.6084, 12.3916))
        p.addCurve(to: pt(11.8618, 18.2798), control1: pt(12.3916, 14.6084), control2: pt(12.4006, 16.8077))
        p.addLine(to: pt(11.1746, 20.1562))
        p.addCurve(to: pt(9.82531, 20.1562), control1: pt(10.9446, 20.7858), control2: pt(10.0553, 20.7858))
        p.addLine(to: pt(9.13819, 18.2798))
        p.addCurve(to: pt(7.5, 13.5), control1: pt(8.59932, 16.8077), control2: pt(8.60843, 14.6084))
        p.addCurve(to: pt(2.72023, 11.8618), control1: pt(6.39157, 12.3916), control2: pt(4.19225, 12.4007))
        p.addLine(to: pt(0.843814, 11.1747))
        p.addCurve(to: pt(0.843814, 9.82534), control1: pt(0.215148, 10.9447), control2: pt(0.215148, 10.0553))
        p.addLine(to: pt(2.72023, 9.13822))
        p.addCurve(to: pt(7.5, 7.5), control1: pt(4.19225, 8.59935), control2: pt(6.39157, 8.60843))
        p.addCurve(to: pt(9.13819, 2.72026), control1: pt(8.60843, 6.39157), control2: pt(8.59932, 4.19229))
        p.addLine(to: pt(9.82531, 0.843845))
        p.closeSubpath()
        return p
    }
}

/// Copied! 旁边的星屑：6 颗四角星，随机位置，1.2s 闪一次
struct CopiedSparkles: View {
    let rect: CGRect
    var count: Int = 6

    @State private var sparkles: [S] = []

    private struct S: Identifiable {
        let id: Int
        let x: CGFloat
        let y: CGFloat
        let colorIndex: Int
        let delay: Double
        let scale: CGFloat
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack(alignment: .topLeading) {
                ForEach(sparkles) { s in
                    sparkleView(s, time: t)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .allowsHitTesting(false)
        .onAppear {
            guard sparkles.isEmpty else { return }
            sparkles = (0..<count).map { i in
                S(id: i,
                  x: CGFloat.random(in: 0...1),
                  y: CGFloat.random(in: 0...1),
                  colorIndex: Int.random(in: 0...1),
                  delay: Double.random(in: 0...1.2),
                  scale: CGFloat.random(in: 0.4...1.2))
            }
        }
    }

    private func sparkleView(_ s: S, time: Double) -> some View {
        let cycle = 0.7
        var k = (time - s.delay).truncatingRemainder(dividingBy: cycle) / cycle
        if k < 0 { k += 1 }
        let twinkle = sin(k * .pi)
        return SparkleShape()
            .fill(s.colorIndex == 0 ? Color.pxPurple : Color.pxSky)
            .frame(width: 12, height: 12)
            .scaleEffect(max(0.001, s.scale * twinkle))
            .opacity(twinkle)
            .rotationEffect(.degrees(75 + 75 * k))
            .position(x: rect.minX + s.x * rect.width,
                      y: rect.minY + s.y * rect.height)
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
