import SwiftUI

// MARK: - CRT 显像管玻璃（移植 aleclownes「CRT Display」的 CSS 方案）
// 原文：https://aleclownes.com/2017/02/01/crt-display.html
//
// CSS 里的三层合成：
// 1) 扫描线      linear-gradient(rgba(18,16,16,0) 50%, rgba(0,0,0,0.25) 50%)，2px 周期
// 2) 荫罩栅格    linear-gradient(90deg, rgba(255,0,0,.06), rgba(0,255,0,.02), rgba(0,0,255,.06))，3px 周期
// 3) 暗角        radial-gradient 压暗边缘
// 另加 overlay 的 flicker 动画（0.9 ↔ 1.0）

struct CRTGlass: View {
    var scanlineAlpha: Double = 0.25     // rgba(0,0,0,0.25)
    var grilleAlpha: Double = 0.06       // 红/蓝 0.06、绿 0.02
    var vignette: Double = 0.38
    var flicker: Double = 0.10           // 0.9 ↔ 1.0

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, size in
                drawScanlines(ctx, size)
                drawApertureGrille(ctx, size)
                drawVignette(ctx, size)
            }
            // flicker：整层透明度快速轻微抖动（对应 CSS 的 0.15s 无限动画）
            .opacity(1.0 - flicker + flicker * (0.5 + 0.5 * sin(t * 42)))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }

    /// 扫描线：2px 周期，下半 1px 压黑
    private func drawScanlines(_ ctx: GraphicsContext, _ size: CGSize) {
        let period: CGFloat = 2
        var y: CGFloat = 0
        while y < size.height {
            ctx.fill(Path(CGRect(x: 0, y: y + 1, width: size.width, height: 1)),
                     with: .color(.black.opacity(scanlineAlpha)))
            y += period
        }
    }

    /// 荫罩栅格：竖着 1px 的红/绿/蓝细条，3px 一个循环
    private func drawApertureGrille(_ ctx: GraphicsContext, _ size: CGSize) {
        let period: CGFloat = 3
        let colors: [(Color, Double)] = [
            (Color(red: 1, green: 0, blue: 0), grilleAlpha),
            (Color(red: 0, green: 1, blue: 0), grilleAlpha / 3),
            (Color(red: 0, green: 0, blue: 1), grilleAlpha)
        ]
        var x: CGFloat = 0
        var i = 0
        while x < size.width {
            let (color, alpha) = colors[i % colors.count]
            ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)),
                     with: .color(color.opacity(alpha)))
            x += period
            i += 1
        }
    }

    /// 暗角：中心透明，边缘压黑
    private func drawVignette(_ ctx: GraphicsContext, _ size: CGSize) {
        let gradient = Gradient(stops: [
            .init(color: .clear, location: 0),
            .init(color: .clear, location: 0.5),
            .init(color: .black.opacity(vignette), location: 1)
        ])
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(gradient,
                                       center: CGPoint(x: size.width / 2, y: size.height / 2),
                                       startRadius: 0,
                                       endRadius: max(size.width, size.height) * 0.72))
    }
}
