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

/// 点阵 loading（参考 dotmatrix.zzzzshawn.cloud：5×5 圆点，从中心向外扩散的涟漪）
struct DotMatrixLoader: View {
    var size: CGFloat = 16
    var color: Color = .sgGreen

    private let cells = 5

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            Canvas { ctx, _ in
                let gap: CGFloat = 1.5
                let dot = (size - gap * CGFloat(cells - 1)) / CGFloat(cells)
                let mid = CGFloat(cells - 1) / 2
                let maxDist = mid * 1.41421356
                for row in 0..<cells {
                    for col in 0..<cells {
                        let dx = CGFloat(col) - mid
                        let dy = CGFloat(row) - mid
                        let dist = sqrt(dx * dx + dy * dy) / maxDist
                        var phase = (t * 1.15 - dist * 0.8).truncatingRemainder(dividingBy: 1)
                        if phase < 0 { phase += 1 }
                        let pulse = 0.5 + 0.5 * cos(phase * 2 * .pi)
                        let opacity = 0.12 + 0.88 * pulse
                        let rect = CGRect(x: CGFloat(col) * (dot + gap),
                                          y: CGFloat(row) * (dot + gap),
                                          width: dot, height: dot)
                        ctx.fill(Path(roundedRect: rect, cornerRadius: dot / 2),
                                 with: .color(color.opacity(opacity)))
                    }
                }
            }
            .frame(width: size, height: size)
        }
    }
}

struct LoadingDots: View {
    let text: String

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            DotMatrixLoader(size: 16)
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

// MARK: - 语法标注（手绘风，参考 rough-notation）

struct GrammarSegment: Identifiable {
    let id = UUID()
    let kind: String
    let rect: CGRect
    let order: Int
}

enum GrammarSegments {
    static func build(text: String, marks: [GrammarMark], width: CGFloat,
                      fontSize: CGFloat, lineSpacing: CGFloat) -> [GrammarSegment] {
        guard width > 0, !text.isEmpty, !marks.isEmpty else { return [] }
        #if os(iOS)
        let font = UIFont(name: PixelFont.postScriptName, size: fontSize)
            ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        #else
        let font = NSFont(name: PixelFont.postScriptName, size: fontSize)
            ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        #endif
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        let storage = NSTextStorage(string: text, attributes: [.font: font, .paragraphStyle: paragraph])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)

        let ns = text as NSString
        // 弯引号统一成直引号后再找，长度不变，range 仍可用于原文
        let normalized = text.replacingOccurrences(of: "’", with: "'")
        var resolved: [(kind: String, range: NSRange, order: Int)] = []
        for (idx, mark) in marks.enumerated() {
            guard !mark.text.isEmpty else { continue }
            let raw = mark.text
            var range = ns.range(of: raw)
            if range.location == NSNotFound {
                let normalizedMark = raw.replacingOccurrences(of: "’", with: "'")
                range = (normalized as NSString).range(of: normalizedMark)
            }
            if range.location == NSNotFound {
                range = ns.range(of: raw, options: .caseInsensitive)
            }
            if range.location == NSNotFound, mark.kind == "verb" {
                // 模型偶尔把缩写展开（will grab vs 'll grab）：退到最后一个词
                let words = raw.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "." })
                if words.count > 1, let last = words.last {
                    range = ns.range(of: String(last))
                }
            }
            guard range.location != NSNotFound else { continue }

            var adjusted = range
            switch mark.kind {
            case "connector":
                // 只允许真正的引导词；整段从句裁成开头那个词
                guard let len = Self.connectorPrefixLength(raw) else { continue }
                adjusted.length = min(adjusted.length, len)
            case "preposition":
                // 必须以介词开头（排除 me、last year 这类误标）
                guard Self.isPrepositionalPhrase(raw) else { continue }
            case "verb":
                // 去掉模型偶尔带上的主语代词（I'm sitting → 'm sitting）
                if let prefix = Self.subjectPrefixLength(raw), prefix < adjusted.length {
                    adjusted.location += prefix
                    adjusted.length -= prefix
                }
            default:
                break
            }
            guard adjusted.length > 0 else { continue }
            resolved.append((mark.kind, adjusted, idx))
        }

        // 同一片文字不重复标：
        // 1) 嵌套的介词短语只留最外层（on my way to work 里的 to work 不再单独标）
        // 2) 介词短语里被误判成不定式的 "to ..." 不画方框
        func contains(_ outer: NSRange, _ inner: NSRange) -> Bool {
            outer.location <= inner.location && NSMaxRange(inner) <= NSMaxRange(outer)
        }
        let prepRanges = resolved.filter { $0.kind == "preposition" }.map { $0.range }
        let kept = resolved.filter { item in
            if item.kind == "preposition" {
                return !prepRanges.contains { $0 != item.range && contains($0, item.range) }
            }
            if item.kind == "nonfinite", ns.substring(with: item.range).hasPrefix("to ") {
                return !prepRanges.contains { contains($0, item.range) }
            }
            return true
        }

        var out: [GrammarSegment] = []
        for item in kept {
            let glyphRange = layout.glyphRange(forCharacterRange: item.range, actualCharacterRange: nil)
            layout.enumerateEnclosingRects(forGlyphRange: glyphRange,
                                           withinSelectedGlyphRange: NSRange(location: NSNotFound, length: 0),
                                           in: container) { rect, _ in
                out.append(GrammarSegment(kind: item.kind, rect: rect, order: item.order))
            }
        }
        return out.sorted {
            $0.rect.minY == $1.rect.minY ? $0.rect.minX < $1.rect.minX : $0.rect.minY < $1.rect.minY
        }
    }

    // MARK: 标注校验

    /// 已知引导词/关系词（长的放前面，便于 "as soon as" 优先于 "as"）
    private static let connectorWords: [String] = [
        "even though", "as soon as", "as long as", "as far as", "as much as",
        "in order that", "provided that", "supposing that", "assuming that",
        "given that", "no matter", "rather than", "in case", "now that",
        "even if", "so that", "such that",
        "that", "which", "who", "whom", "whose", "why", "when", "where",
        "whether", "because", "if", "although", "though", "while", "whilst",
        "since", "as", "unless", "until", "till", "before", "after", "so",
        "once", "whenever", "wherever", "whereas", "whereby", "however", "than", "lest"
    ].sorted { $0.count > $1.count }

    /// 返回开头的引导词长度（UTF-16），不是引导词就返回 nil
    static func connectorPrefixLength(_ text: String) -> Int? {
        let lower = text.lowercased()
        for word in connectorWords {
            guard lower.hasPrefix(word) else { continue }
            let end = text.index(text.startIndex, offsetBy: word.count)
            if end == text.endIndex { return word.utf16.count }
            let next = text[end]
            let boundary = next == " " || next == "\n" || next == "," || next == "." ||
                           next == ";" || next == ":" || next == "!" || next == "?"
            if boundary { return word.utf16.count }
        }
        return nil
    }

    private static let singleWordPrepositions: Set<String> = [
        "in", "on", "at", "with", "by", "for", "of", "to", "from", "about",
        "after", "before", "during", "through", "throughout", "into", "over",
        "under", "between", "among", "across", "along", "around", "behind",
        "below", "beneath", "beside", "besides", "beyond", "despite", "down",
        "except", "inside", "near", "off", "onto", "outside", "past", "per",
        "since", "toward", "towards", "until", "up", "upon", "within", "without",
        "via", "opposite", "like", "plus", "than", "unlike", "including",
        "excluding", "amid", "amidst", "atop", "barring", "concerning",
        "considering", "given", "pending", "regarding", "versus", "worth",
        "notwithstanding", "unto", "minus", "following", "save"
    ]

    private static let multiWordPrepositions: [String] = [
        "because of", "due to", "thanks to", "according to", "instead of",
        "next to", "out of", "ahead of", "apart from", "as for", "as to",
        "in front of", "on top of", "in spite of", "regardless of",
        "prior to", "close to", "along with", "together with", "up to",
        "away from"
    ]

    /// 介词短语必须以介词开头；me、last year 这类不算
    static func isPrepositionalPhrase(_ text: String) -> Bool {
        let lower = text.lowercased()
        for p in multiWordPrepositions {
            if lower == p || lower.hasPrefix(p + " ") { return true }
        }
        let first = lower.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
        return singleWordPrepositions.contains(first)
    }

    /// 谓语动词前误带主语代词时，返回要去掉的长度；I'm → 1，I am → 2
    static func subjectPrefixLength(_ text: String) -> Int? {
        let lower = text.lowercased()
        for pronoun in ["you", "they", "she", "he", "we", "it", "i"] {
            guard lower.hasPrefix(pronoun) else { continue }
            let idx = text.index(text.startIndex, offsetBy: pronoun.count)
            guard idx < text.endIndex else { continue }
            let ch = text[idx]
            if ch == " " {
                let rest = text[text.index(after: idx)...]
                guard !rest.isEmpty else { return nil }
                return text.utf16.count - rest.utf16.count
            }
            if ch == "'" || ch == "’" {
                let rest = text[idx...]
                guard !rest.isEmpty else { return nil }
                return text.utf16.count - rest.utf16.count
            }
        }
        return nil
    }
}

/// 手绘标注层：引导词=琥珀色块，谓语动词=绿圈，非谓语=紫框，介词短语=浅蓝下划线
struct GrammarAnnotationsView: View {
    let segments: [GrammarSegment]
    var fontSize: CGFloat = 32
    var progress: CGFloat = 1
    /// 画布上下多出来的空间（px）：椭圆会探出字形框，不留白会被裁掉
    var verticalInset: CGFloat = 0

    var body: some View {
        Canvas { context, size in
            let p = max(0, min(1, progress))
            guard p > 0, !segments.isEmpty else { return }
            var c = context
            var clip = Path()
            clip.addRect(CGRect(x: 0, y: 0, width: size.width * p + 2, height: size.height))
            c.clip(to: clip)
            // 画布比文字高出 inset，往下移，让文字坐标 0 对齐
            c.translateBy(x: 0, y: verticalInset)
            for seg in segments {
                var rng = RoughRNG(seed: seg.order * 131 + 17)
                switch seg.kind {
                case "connector": fillHighlight(&c, seg.rect, &rng)
                case "verb": strokeCircle(&c, seg.rect, &rng)
                case "nonfinite": strokeBox(&c, seg.rect, &rng)
                case "preposition": strokeUnderline(&c, seg.rect, &rng)
                default: break
                }
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: 手绘笔触（rough.js / rough-notation 原版算法）

    private struct RoughRNG {
        var state: UInt64
        init(seed: Int) {
            state = UInt64(bitPattern: Int64(seed)) | 1
        }
        mutating func unit() -> CGFloat {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return CGFloat((state >> 33) & 0x7FFF_FFFF) / CGFloat(0x7FFF_FFFF)
        }
        /// rough.js 的 _offset(min, max, o, gain) = roughness * gain * (random * (max-min) + min)
        mutating func offset(_ min: CGFloat, _ max: CGFloat,
                             _ roughness: CGFloat, _ gain: CGFloat = 1) -> CGFloat {
            roughness * gain * (unit() * (max - min) + min)
        }
        /// rough.js 的 _offsetOpt(x, o) = _offset(-x, x, o)
        mutating func offsetOpt(_ x: CGFloat,
                                _ roughness: CGFloat, _ gain: CGFloat = 1) -> CGFloat {
            offset(-x, x, roughness, gain)
        }
    }

    /// rough.js 的 _line：一笔近似直线。overlay = false 用全偏移，overlay = true 用半偏移。
    private func roughLine(_ a: CGPoint, _ b: CGPoint, roughness: CGFloat,
                           overlay: Bool, rng: inout RoughRNG) -> Path {
        let lengthSq = pow(a.x - b.x, 2) + pow(a.y - b.y, 2)
        let length = sqrt(lengthSq)
        var gain: CGFloat = 1
        if length > 500 { gain = 0.4 }
        else if length > 200 { gain = -0.0016668 * length + 1.233334 }

        var offset: CGFloat = 2                     // maxRandomnessOffset
        if offset * offset * 100 > lengthSq { offset = length / 10 }
        let p = overlay ? offset / 2 : offset
        let diverge = 0.2 + rng.unit() * 0.2
        // bowing * maxRandomnessOffset * (dy / dx) / 200
        let midDispX = rng.offsetOpt(2 * (b.y - a.y) / 200, roughness, gain)
        let midDispY = rng.offsetOpt(2 * (a.x - b.x) / 200, roughness, gain)

        func off() -> CGFloat { rng.offsetOpt(p, roughness, gain) }

        var path = Path()
        let startX = a.x + off()
        let startY = a.y + off()
        path.move(to: CGPoint(x: startX, y: startY))
        let c1x = midDispX + a.x + (b.x - a.x) * diverge + off()
        let c1y = midDispY + a.y + (b.y - a.y) * diverge + off()
        let c2x = midDispX + a.x + 2 * (b.x - a.x) * diverge + off()
        let c2y = midDispY + a.y + 2 * (b.y - a.y) * diverge + off()
        let endX = b.x + off()
        let endY = b.y + off()
        path.addCurve(to: CGPoint(x: endX, y: endY),
                      control1: CGPoint(x: c1x, y: c1y),
                      control2: CGPoint(x: c2x, y: c2y))
        return path
    }

    /// rough.js 的 _doubleLine：disableMultiStroke 时只画一笔。
    private func roughLinePaths(_ a: CGPoint, _ b: CGPoint, roughness: CGFloat = 1.5,
                                disableMultiStroke: Bool = false,
                                rng: inout RoughRNG) -> [Path] {
        var paths = [roughLine(a, b, roughness: roughness, overlay: false, rng: &rng)]
        if !disableMultiStroke {
            paths.append(roughLine(a, b, roughness: roughness, overlay: true, rng: &rng))
        }
        return paths
    }

    private func drawRoughLine(_ c: inout GraphicsContext, _ a: CGPoint, _ b: CGPoint,
                               color: Color, width: CGFloat, opacity: CGFloat = 0.9,
                               roughness: CGFloat = 1.5, disableMultiStroke: Bool = false,
                               rng: inout RoughRNG) {
        for path in roughLinePaths(a, b, roughness: roughness,
                                   disableMultiStroke: disableMultiStroke, rng: &rng) {
            c.stroke(path, with: .color(color.opacity(opacity)), lineWidth: width)
        }
    }

    private func strokeUnderline(_ c: inout GraphicsContext, _ rect: CGRect, _ rng: inout RoughRNG) {
        let y = rect.minY + fontSize + 1
        let x0 = rect.minX - 1
        let x1 = rect.maxX + 1
        // rough-notation：iterations = 2，每轮一笔（single），一来一回
        for iteration in 0..<2 {
            let ltr = iteration % 2 == 0
            drawRoughLine(&c,
                          CGPoint(x: ltr ? x0 : x1, y: y),
                          CGPoint(x: ltr ? x1 : x0, y: y),
                          color: .pxSky, width: 1.8,
                          disableMultiStroke: true, rng: &rng)
        }
    }

    /// rough-notation 的 highlight：roughness 3 的粗线穿过文字中线，
    /// 线宽 = 0.95 × 字高，iterations = 2（一来一回），画在文字下方。
    private func fillHighlight(_ c: inout GraphicsContext, _ rect: CGRect, _ rng: inout RoughRNG) {
        let y = rect.minY + fontSize / 2
        let x0 = rect.minX - 1
        let x1 = rect.maxX + 1
        let band = fontSize * 0.95
        for iteration in 0..<2 {
            let ltr = iteration % 2 == 0
            for path in roughLinePaths(CGPoint(x: ltr ? x0 : x1, y: y),
                                       CGPoint(x: ltr ? x1 : x0, y: y),
                                       roughness: 3, disableMultiStroke: true, rng: &rng) {
                c.stroke(path, with: .color(Color.pxAmber.opacity(0.30)),
                         style: StrokeStyle(lineWidth: band, lineCap: .butt, lineJoin: .round))
            }
        }
    }

    /// rough.js 的 ellipse：generateEllipseParams + _computeEllipsePoints + _curve。
    /// rough-notation 的 circle 用 double 模式（两圈曲线叠加）。
    private func roughEllipsePaths(cx: CGFloat, cy: CGFloat, width: CGFloat, height: CGFloat,
                                   roughness: CGFloat, rng: inout RoughRNG) -> [Path] {
        let psq = sqrt(2 * .pi * sqrt((pow(width / 2, 2) + pow(height / 2, 2)) / 2))
        let stepCount = max(9, 9 / sqrt(200) * psq)
        let increment = 2 * .pi / stepCount
        var rx = abs(width / 2)
        var ry = abs(height / 2)
        let curveFitRandomness = 1 - 0.95
        rx += rng.offsetOpt(rx * curveFitRandomness, roughness)
        ry += rng.offsetOpt(ry * curveFitRandomness, roughness)

        func compute(offset: CGFloat, overlap: CGFloat) -> [CGPoint] {
            let radOffset = rng.offsetOpt(0.5, roughness) - .pi / 2
            func point(_ angle: CGFloat, _ scaleX: CGFloat = 1, _ scaleY: CGFloat = 1) -> CGPoint {
                let x = rng.offsetOpt(offset, roughness) + cx + scaleX * rx * cos(angle)
                let y = rng.offsetOpt(offset, roughness) + cy + scaleY * ry * sin(angle)
                return CGPoint(x: x, y: y)
            }
            var all: [CGPoint] = []
            all.append(point(radOffset - increment, 0.9, 0.9))
            var angle = radOffset
            while angle < 2 * .pi + radOffset - 0.01 {
                all.append(point(angle))
                angle += increment
            }
            all.append(point(radOffset + 2 * .pi + overlap * 0.5))
            all.append(point(radOffset + overlap, 0.98, 0.98))
            all.append(point(radOffset + overlap * 0.5, 0.9, 0.9))
            return all
        }

        func curve(_ pts: [CGPoint]) -> Path {
            var path = Path()
            let n = pts.count
            if n > 3 {
                let tightness = 1 - 0.0     // curveTightness = 0
                path.move(to: pts[1])
                for i in 1..<(n - 2) {
                    let b1 = CGPoint(x: pts[i].x + (tightness * pts[i + 1].x - tightness * pts[i - 1].x) / 6,
                                     y: pts[i].y + (tightness * pts[i + 1].y - tightness * pts[i - 1].y) / 6)
                    let b2 = CGPoint(x: pts[i + 1].x + (tightness * pts[i].x - tightness * pts[i + 2].x) / 6,
                                     y: pts[i + 1].y + (tightness * pts[i].y - tightness * pts[i + 2].y) / 6)
                    path.addCurve(to: pts[i + 1], control1: b1, control2: b2)
                }
            } else if n == 3 {
                path.move(to: pts[1])
                path.addCurve(to: pts[2], control1: pts[1], control2: pts[2])
            }
            return path
        }

        let inner = rng.offset(0.4, 1, roughness)
        let overlap = increment * rng.offset(0.1, inner, roughness)
        let first = curve(compute(offset: 1, overlap: overlap))
        let second = curve(compute(offset: 1.5, overlap: 0))
        return [first, second]
    }

    private func strokeCircle(_ c: inout GraphicsContext, _ rect: CGRect, _ rng: inout RoughRNG) {
        // rough-notation：padding 4，circle 用 "double" 参数（两圈），strokeWidth 1.8
        let dx = rect.width / 2 + 4
        let dy = fontSize / 2 + 4
        for path in roughEllipsePaths(cx: rect.midX, cy: rect.minY + fontSize / 2,
                                      width: dx * 2, height: dy * 2,
                                      roughness: 1.5, rng: &rng) {
            c.stroke(path, with: .color(Color.sgGreen.opacity(0.9)), lineWidth: 1.8)
        }
    }

    private func strokeBox(_ c: inout GraphicsContext, _ rect: CGRect, _ rng: inout RoughRNG) {
        let r = CGRect(x: rect.minX - 4, y: rect.minY + 1,
                       width: rect.width + 8, height: fontSize + 2)
        let color = Color.pxPurple
        // rough-notation：box = 一个 rectangle，iterations = 2，每边一笔（single）
        for _ in 0..<2 {
            drawRoughLine(&c, CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
                          color: color, width: 1.8, disableMultiStroke: true, rng: &rng)
            drawRoughLine(&c, CGPoint(x: r.maxX, y: r.minY), CGPoint(x: r.maxX, y: r.maxY),
                          color: color, width: 1.8, disableMultiStroke: true, rng: &rng)
            drawRoughLine(&c, CGPoint(x: r.maxX, y: r.maxY), CGPoint(x: r.minX, y: r.maxY),
                          color: color, width: 1.8, disableMultiStroke: true, rng: &rng)
            drawRoughLine(&c, CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.minX, y: r.minY),
                          color: color, width: 1.8, disableMultiStroke: true, rng: &rng)
        }
    }
}

/// 手绘标注背景：画布比文字上下各大 inset，圈和方框不会被文字边界裁掉
struct GrammarAnnotationsBackground: View {
    let segments: [GrammarSegment]
    var fontSize: CGFloat = 32
    var progress: CGFloat = 1
    var inset: CGFloat = 10

    var body: some View {
        GeometryReader { geo in
            GrammarAnnotationsView(segments: segments,
                                   fontSize: fontSize,
                                   progress: progress,
                                   verticalInset: inset)
                .frame(width: geo.size.width, height: geo.size.height + inset * 2)
                .offset(y: -inset)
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
