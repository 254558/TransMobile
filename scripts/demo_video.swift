// 随译 App 演示视频生成器（程序化逐帧渲染 → mp4）
// 用法: swift demo_video.swift <字体ttf路径> <喇叭png路径> <输出mp4路径>
import SwiftUI
import AppKit
import AVFoundation
import CoreText

// MARK: - 准备

let fontPath = CommandLine.arguments[1]
let speakerPath = CommandLine.arguments[2]
let outPath = CommandLine.arguments[3]

CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: fontPath) as CFURL, .process, nil)

let FONT = "Fusion-Pixel-12px-Mono-zh-Hans-Regular"
func pxFont(_ s: CGFloat) -> Font { .custom(FONT, size: s) }

let green = Color(red: 0x9B / 255.0, green: 0xBC / 255.0, blue: 0x0F / 255.0)
let cyan = Color(red: 0x1E / 255.0, green: 0x7F / 255.0, blue: 0xE0 / 255.0)
let gray = Color(red: 0x4A / 255.0, green: 0x5B / 255.0, blue: 0x8C / 255.0)

let speakerImage: NSImage = {
    let img = NSImage(contentsOfFile: speakerPath) ?? NSImage(size: NSSize(width: 24, height: 24))
    img.isTemplate = true
    return img
}()

// MARK: - 演示数据（真实 API 结果）

let sentence = "你有两三千词就可以表达大多数你想表达的意思了"
let translation = "Two or three thousand words is enough to say most of what you want to say."

struct WordData {
    let word: String
    let phonetic: String
    let meanings: [String]
    let example: String
    let exampleTranslation: String
}

let thousand = WordData(
    word: "thousand",
    phonetic: "/ˈθaʊznd/",
    meanings: ["① 一千", "② 成千上万（表示很多）"],
    example: "I've told you a thousand times to clean your room!",
    exampleTranslation: "我跟你说过一千遍了，让你收拾房间！"
)

let clean = WordData(
    word: "clean",
    phonetic: "/kliːn/",
    meanings: ["① 干净的，不脏的", "② 打扫，弄干净", "③ 清白的，没做坏事的"],
    example: "I need to clean my room before my mom gets home.",
    exampleTranslation: "我妈回家前我得把房间打扫干净。"
)

// MARK: - 时间轴（秒）

let typeStart = 0.8
let typeCharsPerSec = 7.0
let typeEnd = typeStart + Double(sentence.count) / typeCharsPerSec
let thinkEnd = typeEnd + 0.9
let loadingEnd = thinkEnd + 1.1
let scrambleEnd = loadingEnd + 0.6
let settleEnd = scrambleEnd + 0.9
let tap1End = settleEnd + 0.5
let card1End = tap1End + 3.0
let tap2End = card1End + 0.5
let total = tap2End + 3.2

let W: CGFloat = 390
let H: CGFloat = 844
let fps = 30

// MARK: - 视图

struct DemoView: View {
    let t: Double

    private var typedCount: Int {
        if t < typeStart { return 0 }
        return min(sentence.count, Int((t - typeStart) * typeCharsPerSec))
    }

    private var caretOn: Bool {
        t < loadingEnd && Int(t * 2) % 2 == 0
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black
            VStack(alignment: .leading, spacing: 0) {
                inputLine
                resultArea
            }
            .padding(.horizontal, 16)
            .padding(.top, 70)
        }
        .frame(width: W, height: H)
    }

    // 输入行：已打出的字 + 绿色闪烁光标
    private var inputLine: some View {
        var attr = AttributedString(String(sentence.prefix(typedCount)))
        attr.font = .custom(FONT, size: 20)
        attr.foregroundColor = .white
        if caretOn {
            var caret = AttributedString("|")
            caret.font = .custom(FONT, size: 20)
            caret.foregroundColor = green
            attr += caret
        }
        return Text(attr)
    }

    @ViewBuilder
    private var resultArea: some View {
        if t >= loadingEnd {
            VStack(alignment: .leading, spacing: 14) {
                // 方向标签
                Text("中 > 英")
                    .font(pxFont(12))
                    .foregroundColor(cyan)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)

                if t < scrambleEnd {
                    // 乱码解码阶段
                    Text(scrambled)
                        .font(pxFont(20))
                        .foregroundColor(.white)
                        .lineSpacing(8)
                } else {
                    // 翻译正文（点击 thousand 时高亮）
                    Text(translationAttr)
                        .font(pxFont(20))
                        .foregroundColor(.white)
                        .lineSpacing(8)
                }

                // thousand 词卡
                if t >= tap1End {
                    wordCard(thousand, highlight: ("thousand", settleEnd, tap1End))
                        .padding(.leading, 20)
                        .opacity(fade(tap1End))
                        .offset(y: (1 - fade(tap1End)) * 8)

                    // clean 嵌套词卡
                    if t >= tap2End {
                        wordCard(clean, highlight: ("clean", card1End, tap2End))
                            .padding(.leading, 40)
                            .padding(.top, 16)
                            .opacity(fade(tap2End))
                            .offset(y: (1 - fade(tap2End)) * 8)
                    }
                }
            }
        } else if t >= thinkEnd {
            // 翻译中…
            let n = Int(t * 4) % 4
            Text("翻译中" + String(repeating: ".", count: n))
                .font(pxFont(14))
                .foregroundColor(gray)
        }
    }

    private func fade(_ from: Double) -> Double {
        min(1, (t - from) / 0.3)
    }

    /// 乱码阶段的随机字母（与译文等长）
    private var scrambled: String {
        let pool = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
        return String(translation.map { ch in
            ch == " " ? " " : pool.randomElement()!
        })
    }

    /// 翻译正文，点击窗口期内目标词变绿
    private var translationAttr: AttributedString {
        var attr = AttributedString(translation)
        attr.font = .custom(FONT, size: 20)
        attr.foregroundColor = .white
        if t >= settleEnd && t <= tap1End {
            if let r = attr.range(of: "thousand") {
                attr[r].foregroundColor = green
            }
        }
        return attr
    }

    /// 词卡（音标绿 + 喇叭图标；例句里可高亮词）
    @ViewBuilder
    private func wordCard(_ d: WordData, highlight: (word: String, from: Double, to: Double)) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(d.word)
                .font(pxFont(20))
                .foregroundColor(.white)
            HStack(alignment: .bottom, spacing: 8) {
                Text(d.phonetic)
                    .font(pxFont(14))
                    .foregroundColor(green)
                Image(nsImage: speakerImage)
                    .renderingMode(.template)
                    .foregroundColor(green)
                    .frame(width: 15, height: 15)
            }
            .padding(.top, 6)

            VStack(alignment: .leading, spacing: 8) {
                ForEach(d.meanings, id: \.self) { m in
                    Text(m)
                        .font(pxFont(16))
                        .foregroundColor(.white)
                        .lineSpacing(7)
                }
            }
            .padding(.top, 14)

            VStack(alignment: .leading, spacing: 8) {
                Text(exampleHighlighted(d))
                    .font(pxFont(16))
                    .foregroundColor(.white)
                    .lineSpacing(6)
                Text(d.exampleTranslation)
                    .font(pxFont(14))
                    .foregroundColor(gray)
                    .lineSpacing(5)
            }
            .padding(.top, 14)
        }
    }

    private func exampleHighlighted(_ d: WordData) -> AttributedString {
        var attr = AttributedString(d.example)
        attr.font = .custom(FONT, size: 16)
        attr.foregroundColor = .white
        // 嵌套点击 clean 时高亮例句里的 clean
        if d.word == "thousand", t >= card1End, t <= tap2End,
           let r = attr.range(of: "clean") {
            attr[r].foregroundColor = green
        }
        return attr
    }
}

// MARK: - 帧渲染 + 合成 mp4

func cgImage(at t: Double) -> CGImage? {
    // 脚本顶层即主线程，用 assumeIsolated 同步渲染
    let ns = MainActor.assumeIsolated { () -> NSImage? in
        let renderer = ImageRenderer(content: DemoView(t: t))
        renderer.scale = 1
        return renderer.nsImage
    }
    guard let image = ns else { return nil }
    return image.cgImage(forProposedRect: nil, context: nil, hints: nil)
}

func pixelBuffer(from cg: CGImage) -> CVPixelBuffer? {
    var pb: CVPixelBuffer?
    let attrs: [String: Any] = [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
        kCVPixelBufferWidthKey as String: Int(W),
        kCVPixelBufferHeightKey as String: Int(H)
    ]
    CVPixelBufferCreate(kCFAllocatorDefault, Int(W), Int(H),
                        kCVPixelFormatType_32ARGB, attrs as CFDictionary, &pb)
    guard let buffer = pb else { return nil }
    CVPixelBufferLockBaseAddress(buffer, [])
    let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer),
                        width: Int(W), height: Int(H),
                        bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue)
    ctx?.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
    CVPixelBufferUnlockBaseAddress(buffer, [])
    return buffer
}

let outURL = URL(fileURLWithPath: outPath)
try? FileManager.default.removeItem(at: outURL)
let writer = try! AVAssetWriter(outputURL: outURL, fileType: .mp4)
let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264,
    AVVideoWidthKey: Int(W),
    AVVideoHeightKey: Int(H)
])
let adaptor = AVAssetWriterInputPixelBufferAdaptor(
    assetWriterInput: input,
    sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
        kCVPixelBufferWidthKey as String: Int(W),
        kCVPixelBufferHeightKey as String: Int(H)
    ])
writer.add(input)
writer.startWriting()
writer.startSession(atSourceTime: .zero)

let totalFrames = Int(ceil(total * Double(fps)))

// 主线程顺序渲染并写入（避免 ImageRenderer 与后台队列死锁）
for frame in 0..<totalFrames {
    autoreleasepool {
        let t = Double(frame) / Double(fps)
        if let cg = cgImage(at: t), let pb = pixelBuffer(from: cg) {
            while !input.isReadyForMoreMediaData {
                Thread.sleep(forTimeInterval: 0.005)
            }
            adaptor.append(pb, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps)))
        }
    }
    if frame % 60 == 0 {
        print("渲染中… \(frame)/\(totalFrames)")
    }
}
input.markAsFinished()
var finished = false
writer.finishWriting { finished = true }
while !finished {
    RunLoop.current.run(until: Date().addingTimeInterval(0.05))
}
print("完成: \(outPath)，时长 \(String(format: "%.1f", total)) 秒，\(totalFrames) 帧")
