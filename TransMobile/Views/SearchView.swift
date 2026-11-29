import SwiftUI
import Combine
#if os(iOS)
import UIKit
#else
import AppKit
#endif

private struct InputHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

private struct ScrollMetrics: Equatable {
    var offset: CGFloat
    var height: CGFloat
}

private struct ScrollMetricsKey: PreferenceKey {
    static var defaultValue = ScrollMetrics(offset: 0, height: 0)
    static func reduce(value: inout ScrollMetrics, nextValue: () -> ScrollMetrics) {
        value = nextValue()
    }
}

/// Typora 风格：上面是打字画布（光标闪烁、直接输入），
/// 下面是自动搜索出的结果（词→词典，句→翻译）。
/// 停止输入约 0.9 秒后自动搜索；翻译结果以乱码解码动画更新。
struct EditorView: View {
    @Binding var text: String

    @State private var phase: Phase = .idle
    @State private var searchTask: Task<Void, Never>?
    @State private var trailingTask: Task<Void, Never>?
    @State private var lastFiredAt: Date = .distantPast
    @State private var deleteEventTimes: [Date] = []
    @State private var lastTranslation: TranslationResult?
    @State private var inputHeight: CGFloat = 34
    @State private var lastCopyAt: Date = .distantPast
    @State private var pullDistance: CGFloat = 0
    @State private var waveTrigger = 0
    @State private var didCopyThisPull = false
    @State private var scrollOffset: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var inputBlockHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0
    @State private var isDragging = false
    @State private var dragStartedAtTop = false
    @State private var dragStartedAtBottom = false
    /// 本地模型下载进度（首次使用时下载 ~1GB）
    @ObservedObject private var modelStatus = LocalModelStatus.shared
    #if os(iOS)
    @State private var keyboardVisible = false
    #endif

    /// 连续打字时的最小搜索间隔（节流）：打字过程中也会定期刷新
    private let minInterval: TimeInterval = 0.6

    /// iOS 下拉触发阈值（pt）
    private static let pullThreshold: CGFloat = 110
    /// macOS 两指下拉触发阈值（比手机灵敏，拉一小段就够）
    private static let macPullThreshold: CGFloat = 16

    /// 长按退格清空：1 秒内连续删除 ≥ 8 次视为长按（系统自动连删约 30 字/秒）
    private let deleteWindow: TimeInterval = 1.0
    private let deleteThreshold = 8

    enum Phase {
        case idle
        case loading(QueryKind)
        case word(DictionaryResult)
        case translation(TranslationResult)
        case failed(String, QueryKind)
    }

    private var isAtTop: Bool { scrollOffset >= -24 }

    /// 内容已经滚到底（内容不足一屏时视为一直在底部）
    private var isAtBottom: Bool {
        guard contentHeight > 0, viewportHeight > 0 else { return true }
        let maxOffset = min(0, viewportHeight - contentHeight)
        return scrollOffset <= maxOffset + 24
    }

    private func dismissKeyboard() {
        #if os(iOS)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        #else
        NSApp.keyWindow?.makeFirstResponder(nil)
        #endif
    }

    /// 输入框长得快占满可见区时，让页面滚到输入框底部，保证正在打的那一行可见
    private func scrollInputIntoViewIfNeeded(_ proxy: ScrollViewProxy) {
        #if os(iOS)
        guard keyboardVisible, viewportHeight > 0, inputBlockHeight > viewportHeight - 60 else { return }
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: 0.18)) {
                proxy.scrollTo("inputBlock", anchor: .bottom)
            }
        }
        #endif
    }

    var body: some View {
        // 输入与结果放进同一个滚动视图：下拉时整页一起移动
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    #if os(macOS)
                    TerminalInput(text: $text, height: $inputHeight, fontSize: 26)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: inputHeight)
                        .padding(.horizontal, 12)
                        .id("inputBlock")
                    #else
                    TerminalTextInput(text: $text, fontSize: 26)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .id("inputBlock")
                        .background(
                            GeometryReader { geo in
                                Color.clear.preference(key: InputHeightKey.self, value: geo.size.height)
                            }
                        )
                    #endif

                    resultArea
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.top, 18)
                        .contentShape(Rectangle())
                        .onTapGesture { dismissKeyboard() }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .id("top")
                .background(
                    GeometryReader { geo in
                        Color.clear.preference(
                            key: ScrollMetricsKey.self,
                            value: ScrollMetrics(
                                offset: geo.frame(in: .named("scroll")).minY,
                                height: geo.size.height
                            )
                        )
                    }
                )
            }
            .coordinateSpace(name: "scroll")
            .scrollIndicators(.hidden)
            .scrollDismissesKeyboard(.never)   // 键盘只由「到底再上滑」或点结果收起
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear { viewportHeight = geo.size.height }
                        .onChange(of: geo.size.height) { _, h in viewportHeight = h }
                }
            )
            .onPreferenceChange(ScrollMetricsKey.self) { m in
                scrollOffset = m.offset
                contentHeight = m.height
            }
            #if os(iOS)
            .scrollBounceBehavior(.always, axes: .vertical)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                keyboardVisible = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardVisible = false
            }
            // 只有从顶部往下拉才复制；已经在底部再往上滑就收键盘
            .simultaneousGesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        if !isDragging {
                            isDragging = true
                            dragStartedAtTop = isAtTop
                            dragStartedAtBottom = isAtBottom
                        }
                        let d = value.translation.height
                        if dragStartedAtTop && d > Self.pullThreshold && !didCopyThisPull {
                            didCopyThisPull = true
                            Task { await pullToCopyWithFeedback() }
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.72)) {
                                proxy.scrollTo("top", anchor: .top)
                            }
                        }
                        if dragStartedAtBottom && d < -60 && keyboardVisible {
                            dragStartedAtBottom = false
                            dismissKeyboard()
                        }
                    }
                    .onEnded { _ in
                        isDragging = false
                        pullDistance = 0
                        didCopyThisPull = false
                    }
            )
            #endif
            #if os(macOS)
            .modifier(MacPullDetector(threshold: Self.macPullThreshold) {
                Task { await pullToCopyWithFeedback() }
            })
            #endif
            .onChange(of: text) { oldValue, newValue in
                handleLongPressDelete(oldValue, newValue)
                scheduleSearch()
            }
            .onChange(of: inputBlockHeight) { _, _ in
                scrollInputIntoViewIfNeeded(proxy)
            }
            .onChange(of: viewportHeight) { _, _ in
                scrollInputIntoViewIfNeeded(proxy)
            }
        }
    }

    /// 本地模型正在下载时优先显示下载进度
    private func loadingText(_ kind: QueryKind) -> String {
        if let message = modelStatus.message, kind == .sentence {
            return message
        }
        return kind == .word ? "查询中" : "翻译中"
    }

    /// 长按退格 → 全部清空（靠检测系统自动连删的速度来判定）
    private func handleLongPressDelete(_ oldValue: String, _ newValue: String) {
        guard newValue.count < oldValue.count else {
            deleteEventTimes.removeAll()  // 非删除操作打断
            return
        }
        let now = Date()
        deleteEventTimes.append(now)
        deleteEventTimes = deleteEventTimes.filter { now.timeIntervalSince($0) < deleteWindow }
        if deleteEventTimes.count >= deleteThreshold {
            text = ""
            deleteEventTimes.removeAll()
        }
    }

    // MARK: - 结果区
    // 打字即响应：输入先给乱码占位（draft），真实结果在同一个 ResultCard 里
    // 原地逐字解码替换——ScrambleText 实例不变是解码动画能衔接的关键。

    @State private var draft: String?

    private var activeResult: TranslationResult? {
        if case .translation(let r) = phase { return r }
        return nil
    }

    /// 界面是否在显示乱码占位（模型下载进度优先于乱码）
    private var showingDraft: Bool {
        draft != nil && modelStatus.message == nil
    }

    /// 界面上显示的结果是否就是当前输入（是则不需要乱码占位）
    private func matchesDisplayedResult(_ input: String) -> Bool {
        switch phase {
        case .word(let result): return result.word == input
        case .translation(let result): return result.original == input
        default: return false
        }
    }

    /// 伪英文乱码：长度和输入的汉字数差不多，一眼假、不误导
    private static func garbage(for input: String) -> String {
        let pool = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
        let target = min(max(input.count, 8), 72)
        var out = ""
        while out.count < target {
            let n = Int.random(in: 2...6)
            out += String((0..<n).map { _ in pool.randomElement()! }) + " "
        }
        return String(out.dropLast())
    }

    /// 没有真实结果时的占位结果：方向标签按输入推断
    private var placeholderResult: TranslationResult {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return TranslationResult(
            original: input, translation: draft ?? "",
            sourceLanguage: LanguageDetect.source(of: input),
            targetLanguage: LanguageDetect.target(of: input))
    }

    @ViewBuilder
    private var resultArea: some View {
        if activeResult != nil || draft != nil {
            ResultCard(result: activeResult ?? placeholderResult,
                       waveTrigger: waveTrigger,
                       draft: showingDraft ? draft : nil)
        } else {
            switch phase {
            case .loading(let kind):
                // 只在模型下载时露出（有乱码占位时乱码本身就是反馈）
                LoadingDots(text: loadingText(kind))
            case .word(let result):
                WordCard(result: result)
            case .failed(let message, _):
                RetryCard(message: message) { runSearch() }
            default:
                EmptyView()
            }
        }
    }

    // MARK: - 自动搜索（节流：打字过程中每 0.6 秒搜一次）

    private func scheduleSearch() {
        trailingTask?.cancel()
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            draft = nil
            searchTask?.cancel()
            withAnimation { phase = .idle }
            return
        }
        // 输入即响应：立刻给一段乱码占位，真实结果好了在原地解码替换
        if !matchesDisplayedResult(input) {
            let g = Self.garbage(for: input)
            NSLog("LocalModel: 乱码占位 「" + g.prefix(24) + "…」")
            draft = g
        }
        // 停顿 ≥350ms 才真正开搜：打字过程中乱码占位就是反馈，
        // 避免半句话的「错误翻译」闪进结果区
        trailingTask?.cancel()
        trailingTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            let elapsed = Date().timeIntervalSince(lastFiredAt)
            if elapsed < minInterval {
                try? await Task.sleep(for: .seconds(minInterval - elapsed))
                guard !Task.isCancelled else { return }
            }
            runSearch()
        }
    }

    // MARK: - 执行搜索

    private func runSearch() {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        searchTask?.cancel()
        lastFiredAt = Date()
        let kind = LanguageDetect.classify(input)
        // 已有翻译结果时静默刷新：不切 loading，保持结果视图身份，
        // 内容相同则完全不闪，内容变化才触发乱码解码
        var showingTranslation = false
        if case .translation = phase { showingTranslation = true }
        if !(kind == .sentence && showingTranslation && lastTranslation != nil) {
            withAnimation { phase = .loading(kind) }
        }
        searchTask = Task { @MainActor in
            var attempt = 0
            while true {
                do {
                    switch kind {
                    case .word:
                        // 查词优先内置词库：3.7 万常用词完全离线、零费用
                        if let local = ECDICTStore.shared.lookup(input) {
                            guard !Task.isCancelled else { return }
                            draft = nil
                            withAnimation { phase = .word(local) }
                            return
                        }
                        // 词库未收录的生僻词才联网查
                        do {
                            let result = try await DeepSeekService.shared.lookup(input)
                            guard !Task.isCancelled else { return }
                            draft = nil
                            withAnimation { phase = .word(result) }
                        } catch is CancellationError {
                            return
                        } catch let e as URLError where e.code == .cancelled {
                            return
                        } catch {
                            guard !Task.isCancelled else { return }
                            #if os(macOS)
                            // API 失败 → 系统离线词典兜底（没装词典才走错误卡）
                            if let offline = OfflineDictionary.lookup(input) {
                                withAnimation { phase = .word(offline) }
                                return
                            }
                            #endif
                            throw error
                        }
                    case .sentence:
                        // 句子翻译走设备端本地模型；查词才用 DeepSeek API
                        let result = try await LocalTranslationService.shared.translate(input)
                        guard !Task.isCancelled else { return }
                        lastTranslation = result
                        draft = nil
                        withAnimation { phase = .translation(result) }
                    }
                    return
                } catch is CancellationError {
                    // 被新搜索取消：静默
                    return
                } catch let e as URLError where e.code == .cancelled {
                    // 被新搜索取消：静默
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    // 超时、断网、5xx 自动重试一次，其余直接给错误态
                    if attempt < 1, Self.isTransient(error) {
                        attempt += 1
                        try? await Task.sleep(for: .milliseconds(800))
                        guard !Task.isCancelled else { return }
                        continue
                    }
                    // 有旧译文时保持旧结果；否则显示可重试的错误，不能一直转圈
                    draft = nil
                    if case .sentence = kind, let last = lastTranslation {
                        withAnimation { phase = .translation(last) }
                    } else {
                        withAnimation { phase = .failed(Self.friendlyError(error), kind) }
                    }
                    return
                }
            }
        }
    }

    /// 网络抖动类错误值得自动重试一次
    private static func isTransient(_ error: Error) -> Bool {
        if let e = error as? DeepSeekError, case .badStatus(let code) = e {
            return code == 429 || (500...599).contains(code)
        }
        if let e = error as? URLError {
            switch e.code {
            case .timedOut, .networkConnectionLost, .cannotConnectToHost,
                 .cannotFindHost, .dnsLookupFailed, .notConnectedToInternet:
                return true
            default:
                return false
            }
        }
        return false
    }

    private static func friendlyError(_ error: Error) -> String {
        if let e = error as? DeepSeekError { return e.errorDescription ?? "出错了" }
        if let e = error as? URLError {
            switch e.code {
            case .notConnectedToInternet: return "没有网络连接"
            case .timedOut: return "请求超时"
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed: return "连不上服务器"
            default: return "网络开小差了"
            }
        }
        return "出错了，稍后再试"
    }

    // MARK: - 下拉复制

    /// 当前结果里的英文内容
    private var currentEnglish: String? {
        switch phase {
        case .translation(let r): return r.translation
        case .word(let r): return r.word
        default: return nil
        }
    }

    /// 在「刷新」手势的位置触发：复制英文
    private func pullToCopyWithFeedback() async {
        let now = Date()
        guard now.timeIntervalSince(lastCopyAt) > 0.45 else { return }
        lastCopyAt = now
        guard let english = currentEnglish, !english.isEmpty else { return }
        await MainActor.run {
            #if os(iOS)
            UIPasteboard.general.string = english
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            #else
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(english, forType: .string)
            #endif
            waveTrigger += 1        // 译文跑一遍字符波纹
        }
    }
}

// MARK: - 翻译结果（与打字区同风格：白字黑底；点击单词可在下方追加查词）

struct ResultCard: View {
    let result: TranslationResult
    var waveTrigger: Int = 0
    /// 非 nil 时显示乱码占位（打字即响应），真实结果好了在同一个 ScrambleText 里原地解码
    var draft: String? = nil

    @State private var lookups: [LookupEntry] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            DirectionChip(source: result.sourceLanguage, target: result.targetLanguage)
            ScrambleText(text: draft ?? result.translation,
                         waveTrigger: waveTrigger,
                         preferShuffle: draft != nil,
                         alwaysCascade: draft == nil,
                         onWordTap: draft == nil ? { word in
                appendLookup(word)
            } : nil)
            // 点过的单词逐个追加（缩进像 markdown 定义列表）；乱码阶段不显示
            if draft == nil {
                ForEach(lookups) { entry in
                    lookupSection(entry)
                        .padding(.leading, 20)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onChange(of: result.translation) { _, _ in
            // 翻译变了，旧的单词解释作废
            lookups.removeAll()
        }
    }

    @ViewBuilder
    private func lookupSection(_ entry: LookupEntry) -> some View {
        if let dictResult = entry.result {
            WordCard(result: dictResult)
        } else {
            LoadingDots(text: "查询中")
        }
    }

    private func appendLookup(_ word: String) {
        guard !lookups.contains(where: { $0.word == word }) else { return }
        let entry = LookupEntry(word: word, result: nil)
        lookups.append(entry)
        let id = entry.id
        Task { @MainActor in
            do {
                let dictResult = try await DeepSeekService.shared.lookup(word)
                guard let idx = lookups.firstIndex(where: { $0.id == id }) else { return }
                lookups[idx].result = dictResult
            } catch {
                lookups.removeAll { $0.id == id }
            }
        }
    }
}

// MARK: - 乱码解码文本（参考 vercel-ship-vue 两种字符更新效果）
// 按变化类型自适应：
// - 新增文字（句子变长）：逐字解码效果（ShipCity_ShuffleText，
//   从第一个变化的字符开始，每个相差 1 帧乱码 2 帧，从左到右落定，30fps）
// - 修改文字（只改已有字符）：洗牌效果（HelloWorld_ShuffleCode，
//   LDN/BER 徽章式：变化的字符同时乱码 12 步 × 35ms，然后一起落定）
// 未变化的字符始终原地不动；结果完全相同时零动画。

struct ScrambleText: View {
    let text: String
    var fontSize: CGFloat = 32
    var color: Color = .pxText
    var useEnglishFont: Bool = true
    /// 每次 +1 触发一次字符波纹（下拉复制时用）
    var waveTrigger: Int = 0
    /// true 时任何文本变化都用徽章洗牌过渡（乱码占位用），不突然替换
    var preferShuffle: Bool = false
    /// true 时任何文本变化都用逐字解码（乱码→正确翻译的最终解码用）
    var alwaysCascade: Bool = false
    var onWordTap: ((String) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var display: [Character] = []
    @State private var scrambleTask: Task<Void, Never>?
    /// 乱码等待态的持续翻滚循环（示意「还在解密中」）
    @State private var churnTask: Task<Void, Never>?
    @State private var glitched: Set<Int> = []
    @State private var waveRunning = false
    @State private var waveRad: Double = .infinity   // 当前波纹半径（pt；infinity = 全部扫完）
    @State private var waveTask: Task<Void, Never>?
    @State private var textWidth: CGFloat = 0
    @State private var charCenters: [CGPoint] = []   // text + Copied! 每个字符的版面中心
    @State private var waveCenter: CGPoint = .zero   // 这一轮波纹的落点
    private static let pool = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ")
    /// soulwire Text Scramble 的噪声字符集（dud）
    private static let dudPool = Array("!<>-_\\/[]{}—=+*^?#")

    private var fontName: String {
        useEnglishFont ? PixelFont.englishPostScriptName : PixelFont.postScriptName
    }

    /// 波纹结束后 Copied! 所占的区域（给星屑定位）
    private var copiedRect: CGRect? {
        guard waveRunning, waveRad == .infinity, !charCenters.isEmpty else { return nil }
        let base = text.count
        let suffixLen = Self.copySuffix.count
        // 跳过 " Copied!" 前面的空格：它会留在上一行末尾，把星屑区域拉得满屏都是
        let startIdx = base + 1
        let endIdx = base + suffixLen
        guard charCenters.count >= endIdx, startIdx < endIdx else { return nil }
        var pts = Array(charCenters[startIdx..<endIdx])
        // 万一 Copied! 自己也被折行，只取字数最多的那一行
        if let minY = pts.map({ $0.y }).min(), let maxY = pts.map({ $0.y }).max(),
           maxY - minY > fontSize * 1.2 {
            let groups = Dictionary(grouping: pts, by: { Int($0.y.rounded()) })
            if let best = groups.max(by: { $0.value.count < $1.value.count })?.value {
                pts = best
            }
        }
        guard let minX = pts.map({ $0.x }).min(), let maxX = pts.map({ $0.x }).max(),
              let minY = pts.map({ $0.y }).min(), let maxY = pts.map({ $0.y }).max() else { return nil }
        return CGRect(x: minX - 14, y: minY - 15,
                      width: maxX - minX + 28, height: maxY - minY + 30)
    }
    private var font: Font {
        useEnglishFont ? PixelFont.english(fontSize) : PixelFont.font(fontSize)
    }

    /// 逐字符着色：以随机落点为圆心，360° 圆形波纹扫过的字变紫；
    /// 正文不隐藏，只有末尾 Copied! 等波前扫到才出现
    private var attributedDisplay: AttributedString {
        var out = AttributedString()
        let baseCount = text.count
        let fallbackCenter = Double(display.count - 1) / 2
        let centers = charCenters
        for (i, ch) in display.enumerated() {
            var piece = AttributedString(String(ch))
            piece.font = font
            let dist: Double
            if i < centers.count, !centers.isEmpty {
                let p = centers[i]
                dist = hypot(Double(p.x - waveCenter.x), Double(p.y - waveCenter.y))
            } else {
                dist = abs(Double(i) - fallbackCenter) * Double(fontSize)
            }
            let swept = (waveRad == .infinity) || dist <= waveRad
            if i >= baseCount {
                // Copied! 后缀：波前扫到才出现，跟着圆环长出来
                piece.foregroundColor = swept ? Color.pxAmber : .clear
            } else if waveRunning {
                // 正文一直都在：扫过的变紫，没扫到的保持原色
                piece.foregroundColor = swept ? Color.pxPurple : color
            } else {
                piece.foregroundColor = color
            }
            out += piece
        }
        return out
    }

    // MARK: - 字符波纹（移植 ascii-glitch-vue 的 useASCIIShift）

    private static let wavePool = Array(".,·-─~+:;=*π┐┌┘┴┬╗╔╝╚╬╠╣╩╦║░▒▓█▄▀▌▐■!?&#$@0123456789*")
    private static let waveStepMs: UInt64 = 40      // 25fps
    /// 波纹扩散速度（pt/秒）：像石子入水，从随机一点 360° 往外扩
    private static let wavePointsPerSecond: Double = 380
    /// 波前乱码环带的宽度（pt）
    private static let waveBand: Double = 34
    private static let waveMinDuration: Double = 0.9

    /// 复制指示：追加在译文末尾，跟着波纹一起扩散
    private static let copySuffix = " Copied!"

    /// 译文行距
    private static let textLineSpacing: CGFloat = 12

    private func runWave() {
        let base = Array(text)
        let chars = base + Array(Self.copySuffix)
        guard !base.isEmpty else { return }

        // 减弱动态效果：不跑波纹，Copied! 直接出现
        if reduceMotion {
            charCenters = Self.characterCenters(for: String(chars), width: textWidth,
                                                fontSize: fontSize, useEnglishFont: useEnglishFont,
                                                lineSpacing: Self.textLineSpacing)
            display = chars
            waveRunning = true
            waveRad = .infinity
            return
        }
        waveTask?.cancel()

        // 按当前排版算出每个字符的中心点（含 Copied! 后缀）
        let centers = Self.characterCenters(for: String(chars), width: textWidth,
                                            fontSize: fontSize, useEnglishFont: useEnglishFont,
                                            lineSpacing: Self.textLineSpacing)
        // 随机选一个非空格字符作为「石子落水点」
        var drop = CGPoint.zero
        if !centers.isEmpty {
            let candidates = base.indices.filter { base[$0] != " " }
            let pick = candidates.randomElement() ?? base.count / 2
            if pick < centers.count { drop = centers[pick] }
        }
        // 每个字符到落点的距离（pt）；排版量不到时退回一维距离
        var distances: [Double]
        if centers.count == chars.count {
            distances = (0..<chars.count).map { i in
                hypot(Double(centers[i].x - drop.x), Double(centers[i].y - drop.y))
            }
        } else {
            let c = Double(chars.count - 1) / 2
            distances = (0..<chars.count).map { abs(Double($0) - c) * Double(fontSize) }
        }
        let maxDist = distances.max() ?? 0
        let duration = max(Self.waveMinDuration, maxDist / Self.wavePointsPerSecond + 0.3)
        let steps = Int(duration / (Double(Self.waveStepMs) / 1000))

        charCenters = centers
        waveCenter = drop

        waveTask = Task { @MainActor in
            waveRunning = true
            waveRad = 0
            for step in 0...steps {
                if Task.isCancelled { break }
                let age = Double(step) * Double(Self.waveStepMs) / 1000
                let rad = age * Self.wavePointsPerSecond

                var next = chars
                var nextGlitch: Set<Int> = []
                for (i, ch) in chars.enumerated() {
                    if ch == " " { continue }
                    let dist = distances[i]
                    guard dist <= rad else { continue }
                    let intens = rad - dist
                    guard intens <= Self.waveBand, intens > 0 else { continue }
                    let idx = (i * 3 + step) % Self.wavePool.count
                    next[i] = Self.wavePool[idx]
                    nextGlitch.insert(i)
                }
                display = next
                glitched = nextGlitch
                waveRad = rad
                try? await Task.sleep(for: .milliseconds(Self.waveStepMs))
            }
            if !Task.isCancelled {
                // 波纹扫完：译文保持紫色、Copied 常驻，直到译文变化
                display = base + Array(Self.copySuffix)
                glitched = []
                waveRunning = true
                waveRad = .infinity
            }
        }
    }

    /// 用 TextKit 把每个字符排到 (x, y)，与 Text 的实际排版一致
    private static func characterCenters(for string: String, width: CGFloat,
                                         fontSize: CGFloat, useEnglishFont: Bool,
                                         lineSpacing: CGFloat) -> [CGPoint] {
        guard width > 0, !string.isEmpty else { return [] }
        let name = useEnglishFont ? PixelFont.englishPostScriptName : PixelFont.postScriptName
        #if os(iOS)
        let font = UIFont(name: name, size: fontSize) ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        #else
        let font = NSFont(name: name, size: fontSize) ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        #endif
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        let storage = NSTextStorage(string: string, attributes: [.font: font, .paragraphStyle: paragraph])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)

        let advance = ("M" as NSString).size(withAttributes: [.font: font]).width
        let count = string.count
        var centers: [CGPoint] = []
        centers.reserveCapacity(count)
        for i in 0..<count {
            let glyph = layout.glyphIndexForCharacter(at: i)
            let line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let loc = layout.location(forGlyphAt: glyph)
            centers.append(CGPoint(x: loc.x + advance / 2, y: line.midY))
        }
        return centers
    }

    // 洗牌模式（ShuffleCode，修改文字用）
    private static let shuffleMaxSteps = 13
    private static let shuffleStepMs: UInt64 = 55   // 13×55≈715ms：慢一点更看得清

    // 解码模式（ShuffleText，新增文字用）
    private static let cascadeFrameMs: UInt64 = 33
    private static let cascadeDelay = 1
    private static let cascadeDuration = 2

    var body: some View {
        Text(attributedDisplay)
            .lineSpacing(Self.textLineSpacing)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 3)
            .background(
                GeometryReader { geo in
                    Color.clear
                        .onAppear {
                            textWidth = geo.size.width
                        }
                        .onChange(of: geo.size.width) { _, w in
                            textWidth = w
                        }
                }
            )
            .crtText()
            .tappableText(String(display), fontSize: fontSize, lineSpacing: Self.textLineSpacing,
                          fontName: fontName) { word in
                onWordTap?(word)
            }
            .overlay(alignment: .topLeading) {
                if let rect = copiedRect {
                    CopiedSparkles(rect: rect)
                }
            }
            .onChange(of: text) { _, newValue in scramble(to: newValue) }
            .onChange(of: waveTrigger) { _, _ in
                runWave()
            }
            .onAppear {
                if display.isEmpty {
                    if preferShuffle, !reduceMotion, !text.isEmpty {
                        // 首次出现也徽章洗牌进场：先同长度随机字符占位，再洗牌落定进翻滚
                        display = (0..<text.count).map { _ in Self.pool.randomElement()! }
                        let idxs = Array(display.indices)
                        scrambleTask = Task { @MainActor in
                            await runShuffle(Array(text), idxs)
                            guard !Task.isCancelled else { return }
                            await churnLoop()
                        }
                    } else {
                        display = Array(text)
                    }
                }
            }
            .onDisappear {
                scrambleTask?.cancel()
                churnTask?.cancel()
            }
    }

    private func scramble(to newText: String) {
        // 新译文：恢复常规颜色，清掉波纹残留
        waveRunning = false
        waveRad = .infinity
        glitched = []
        let newChars = Array(newText)

        // 减弱动态效果：直接落定，不跑乱码
        if reduceMotion {
            display = newChars
            return
        }

        // 正确翻译的最终解码：永远逐字解码（长度变短也走 cascade）
        if alwaysCascade {
            // 占位乱码直接按真译文的排版生成：字母随机替换、空格和标点保持原位——
            // 解码期间行宽和最终结果完全一致，不会出现「单词后面大片空白、
            // 乱码被整块挤到下一行」的折行跳动
            let cjkPool = Array("的一是不了在人有我这中来到上大为和个")
            let work: [Character] = newChars.map { ch in
                guard ch.isLetter || ch.isNumber else { return ch }
                let isCJK = ch.unicodeScalars.first.map { $0.properties.isIdeographic } ?? false
                return isCJK ? cjkPool.randomElement()! : Self.pool.randomElement()!
            }
            display = work
            let idxs = work.indices.filter { work[$0] != newChars[$0] }
            guard !idxs.isEmpty else { return }
            scrambleTask?.cancel()
            churnTask?.cancel()
            scrambleTask = Task { @MainActor in
                await runCascade(newChars, idxs)
            }
            return
        }

        // 乱码占位模式：增/删/改都走徽章洗牌，长度先补齐截齐（新增位直接乱码），再整体洗牌落定
        if preferShuffle {
            var work = display
            if work.count < newChars.count {
                work.append(contentsOf: (0..<(newChars.count - work.count)).map { _ in Self.pool.randomElement()! })
            } else if work.count > newChars.count {
                work.removeLast(work.count - newChars.count)
            }
            display = work
            let idxs = (0..<min(work.count, newChars.count)).filter { work[$0] != newChars[$0] }
            guard !idxs.isEmpty else { return }
            scrambleTask?.cancel()
            churnTask?.cancel()
            scrambleTask = Task { @MainActor in
                await runShuffle(newChars, idxs)
                guard !Task.isCancelled else { return }
                // 洗牌落定后进入等待态：一小部分字符持续翻滚不落定
                await churnLoop()
            }
            return
        }

        // 长度变短：直接截断
        if display.count > newChars.count {
            display.removeLast(display.count - newChars.count)
        }

        // 找出变化的索引；区分「新增」与「修改」
        var changedIdx: [Int] = []
        var hasAppended = false
        for i in 0..<newChars.count {
            if i >= display.count {
                display.append(" ")
                changedIdx.append(i)
                hasAppended = true
            } else if display[i] != newChars[i] {
                changedIdx.append(i)
            }
        }
        guard !changedIdx.isEmpty else { return }

        scrambleTask?.cancel()
        scrambleTask = Task { @MainActor in
            if hasAppended {
                await runCascade(newChars, changedIdx)   // 新增：逐字解码
            } else {
                await runShuffle(newChars, changedIdx)   // 修改：徽章洗牌
            }
        }
    }

    /// 乱码等待态（借鉴 soulwire Text Scramble 的 queue 机制）：
    /// 随机点燃若干「噪声字符」（dud，取自 !<>-_\/[]{}—=+*^?#），
    /// 每个有 1–3 帧的随机存续期，期间 40% 概率换字，到期落回随机字母。
    /// 空格不动（避免折行跳动）；真译文到达时由 alwaysCascade 取消并锁定。
    private func churnLoop() async {
        var dudEnds: [Int: Int] = [:]
        var tick = 0
        while !Task.isCancelled, preferShuffle, !reduceMotion, !display.isEmpty {
            // 110ms/帧：翻滚更密，等待观感更"在动"、不显得卡
            try? await Task.sleep(for: .milliseconds(110))
            if Task.isCancelled || !preferShuffle || reduceMotion { break }
            tick += 1
            var next = display
            // 到期的 dud 落回随机字母
            let expired = dudEnds.filter { tick >= $1 }.map(\.key)
            for pos in expired {
                if next.indices.contains(pos), next[pos] != " " {
                    next[pos] = Self.pool.randomElement()!
                }
            }
            expired.forEach { dudEnds.removeValue(forKey: $0) }
            // 存续期内的 dud：40% 概率换一个噪声字符（原版是每帧 28%）
            for pos in dudEnds.keys {
                if next.indices.contains(pos), next[pos] != " ",
                   Double.random(in: 0...1) < 0.5 {
                    next[pos] = Self.dudPool.randomElement()!
                }
            }
            // 随机点燃 2–4 个新的 dud
            let candidates = next.indices.filter { next[$0] != " " && dudEnds[$0] == nil }
            let n = min(Int.random(in: 3...6), candidates.count)
            for _ in 0..<n {
                guard let pos = candidates.randomElement() else { break }
                next[pos] = Self.dudPool.randomElement()!
                dudEnds[pos] = tick + Int.random(in: 2...4)
            }
            display = next
        }
    }

    /// 洗牌：变化的字符同时乱码若干步，然后一起落定
    private func runShuffle(_ newChars: [Character], _ idxs: [Int]) async {
        var step = 0
        while step < Self.shuffleMaxSteps && !Task.isCancelled {
            var next = display
            for i in idxs {
                next[i] = Self.pool.randomElement()!
            }
            display = next
            try? await Task.sleep(for: .milliseconds(Self.shuffleStepMs))
            step += 1
        }
        if !Task.isCancelled {
            display = newChars
        }
    }

    /// 逐字解码：从第一个变化的字符开始，从左到右逐个乱码后落定
    private func runCascade(_ newChars: [Character], _ idxs: [Int]) async {
        let base = idxs.first!
        let totalTicks = (idxs.last! - base) * Self.cascadeDelay + Self.cascadeDuration + 1
        var tick = 0
        while tick <= totalTicks && !Task.isCancelled {
            var next = display
            for i in idxs {
                let start = (i - base) * Self.cascadeDelay
                let end = start + Self.cascadeDuration
                if tick >= start && tick < end {
                    next[i] = Self.pool.randomElement()!
                } else if tick >= end {
                    next[i] = newChars[i]
                }
            }
            display = next
            try? await Task.sleep(for: .milliseconds(Self.cascadeFrameMs))
            tick += 1
        }
        if !Task.isCancelled {
            display = newChars
        }
    }
}

// MARK: - 文本宽度传递

private struct TextWidthKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

// MARK: - 追加的查词条目

private struct LookupEntry: Identifiable {
    let id = UUID()
    let word: String
    var result: DictionaryResult?  // nil = 查询中
}

// MARK: - 请求失败（可重试）

private struct RetryCard: View {
    let message: String
    let onRetry: () -> Void

    var body: some View {
        Button(action: onRetry) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text("!")
                        .foregroundColor(.sgRed)
                    Text(message)
                        .foregroundColor(.pxInk2)
                }
                Text("[ 点按重试 ]")
                    .foregroundColor(.sgGreen)
            }
            .font(PixelFont.font(18))
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
            .crtText()
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
    }
}

// MARK: - 点词检测（TextKit 命中测试）

private struct TappableText: ViewModifier {
    let text: String
    let fontSize: CGFloat
    let lineSpacing: CGFloat
    var fontName: String = PixelFont.postScriptName
    let onWordTap: (String) -> Void

    @State private var measuredWidth: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: TextWidthKey.self, value: geo.size.width)
                }
            )
            .onPreferenceChange(TextWidthKey.self) { measuredWidth = $0 }
            .contentShape(Rectangle())
            .onTapGesture { location in
                guard let word = Self.hitWord(in: text, at: location, width: measuredWidth,
                                              fontSize: fontSize, lineSpacing: lineSpacing,
                                              fontName: fontName) else { return }
                onWordTap(word)
            }
    }

    /// 把点击位置换算成字符，截取所在单词（自动去掉首尾标点）
    static func hitWord(in text: String, at point: CGPoint, width: CGFloat,
                        fontSize: CGFloat, lineSpacing: CGFloat,
                        fontName: String = PixelFont.postScriptName) -> String? {
        guard !text.isEmpty, width > 0 else { return nil }
        #if os(iOS)
        let font = UIFont(name: fontName, size: fontSize) ?? .systemFont(ofSize: fontSize)
        #else
        let font = NSFont(name: fontName, size: fontSize) ?? .systemFont(ofSize: fontSize)
        #endif
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        let storage = NSTextStorage(string: text, attributes: [.font: font, .paragraphStyle: paragraph])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)

        let index = layout.characterIndex(for: point, in: container,
                                          fractionOfDistanceBetweenInsertionPoints: nil)
        let chars = Array(text)
        guard index >= 0, index < chars.count else { return nil }
        guard !chars[index].isWhitespace,
              let scalar = chars[index].unicodeScalars.first,
              !CharacterSet.punctuationCharacters.contains(scalar) else { return nil }

        var start = index, end = index
        while start > 0, !chars[start - 1].isWhitespace { start -= 1 }
        while end < chars.count - 1, !chars[end + 1].isWhitespace { end += 1 }
        let hit = String(chars[start...end]).trimmingCharacters(in: .punctuationCharacters)
        // 中文是母语：中文不参与查词，只有英文词可点
        guard !hit.unicodeScalars.contains(where: { $0.properties.isIdeographic }) else { return nil }
        return hit
    }
}

private extension View {
    func tappableText(_ text: String, fontSize: CGFloat, lineSpacing: CGFloat = 0,
                      fontName: String = PixelFont.postScriptName,
                      onWordTap: @escaping (String) -> Void) -> some View {
        modifier(TappableText(text: text, fontSize: fontSize, lineSpacing: lineSpacing,
                              fontName: fontName, onWordTap: onWordTap))
    }
}

// MARK: - 查词结果（与翻译一样自然平铺；释义/例句可继续点词嵌套查词）

struct WordCard: View {
    let result: DictionaryResult

    @State private var nested: [LookupEntry] = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 单词单独一行（绿色，点击发音）
            Button {
                speak()
            } label: {
                Text(result.word.isEmpty ? "—" : result.word)
                    // 英文词用 DOS VGA；中文词必须用中文字体，否则回退到苹方会被裁顶
                    .font(isChineseWord ? PixelFont.font(32) : PixelFont.english(32))
                    .foregroundColor(.sgGreen)
                    .fixedSize(horizontal: false, vertical: true)
                    .crtText()
            }
            .buttonStyle(.plain)
            // 音标 + 词性一行（点击发音）
            if !result.phonetic.isEmpty || !result.pos.isEmpty {
                Button {
                    speak()
                } label: {
                    HStack(spacing: 10) {
                        if !result.phonetic.isEmpty {
                            Text(result.phonetic)
                                .font(PixelFont.font(18))
                                .foregroundColor(.pxSky)
                        }
                        if !result.pos.isEmpty {
                            Text(result.pos)
                                .font(PixelFont.font(18))
                                .foregroundColor(.sgGreen)
                        }
                    }
                }
                .buttonStyle(.plain)
                .padding(.top, 6)
            }
            if !result.meaning.isEmpty && !isChineseWord {
                // 多条释义按 ①②③ 拆成独立段落，像 Markdown 列表；中文释义不参与查词
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(meaningItems(result.meaning).enumerated()), id: \.offset) { _, item in
                        Text(item)
                            .font(PixelFont.font(22))
                            .foregroundColor(.pxText)
                            .lineSpacing(7)
                            .crtText()
                    }
                }
                .padding(.top, 14)
            }
            if !result.example.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    // 例句：平铺文本，可点词嵌套查词
                    Text(result.example)
                        .font(PixelFont.english(22))
                        .foregroundColor(.pxSky)
                        .lineSpacing(6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .tappableText(result.example, fontSize: 22, lineSpacing: 6,
                                      fontName: PixelFont.englishPostScriptName) { word in
                            appendLookup(word)
                        }
                    if !result.exampleTranslation.isEmpty {
                        Text(result.exampleTranslation)
                            .font(PixelFont.font(18))
                            .foregroundColor(.pxInk2)
                            .lineSpacing(5)
                    }
                }
                .padding(.top, 14)
            }
            // 继续点词：无限向下追加（缩进像 markdown 嵌套列表）
            ForEach(nested) { entry in
                Group {
                    if let dictResult = entry.result {
                        WordCard(result: dictResult)
                    } else {
                        LoadingDots(text: "查询中")
                    }
                }
                .padding(.top, 16)
                .padding(.leading, 20)
            }
        }
    }

    private func appendLookup(_ word: String) {
        guard !nested.contains(where: { $0.word == word }) else { return }
        let entry = LookupEntry(word: word, result: nil)
        nested.append(entry)
        let id = entry.id
        Task { @MainActor in
            do {
                let dictResult = try await DeepSeekService.shared.lookup(word)
                guard let idx = nested.firstIndex(where: { $0.id == id }) else { return }
                nested[idx].result = dictResult
            } catch {
                nested.removeAll { $0.id == id }
            }
        }
    }

    /// 朗读：中文词读对应英文词，英文词读词条本身
    private func speak() {
        let target = pronunciationWord
        let cjk = target.unicodeScalars.filter { $0.properties.isIdeographic }.count
        let english = Double(cjk) / Double(max(target.count, 1)) <= 0.3
        SpeechService.speak(target, english: english)
    }

    /// 查的是中文词（结果词条含汉字）：不显示释义，只给英文词+音标+例句
    private var isChineseWord: Bool {
        let cjk = result.word.unicodeScalars.filter { $0.properties.isIdeographic }.count
        return Double(cjk) / Double(max(result.word.count, 1)) > 0.3
    }

    /// 要发音的内容：中文词取音标栏里的英文词（/…/ word），英文词直接读词条
    private var pronunciationWord: String {
        if isChineseWord {
            if let last = result.phonetic.split(separator: "/").last {
                let word = last.trimmingCharacters(in: .whitespaces)
                if !word.isEmpty {
                    return word
                }
            }
        }
        return result.word
    }

    /// 按 ①②③ 拆分释义条目
    private func meaningItems(_ meaning: String) -> [String] {
        let items = meaning.components(separatedBy: CharacterSet(charactersIn: "①②③④⑤"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        return items.isEmpty ? [meaning] : items
    }
}

#if os(macOS)
/// macOS：检测「两指下拉」——滚动视图越过顶部回弹超过阈值时触发
struct MacPullDetector: ViewModifier {
    let threshold: CGFloat
    let onPull: () -> Void

    @State private var fired = false

    func body(content: Content) -> some View {
        if #available(macOS 15.0, *) {
            content.onScrollGeometryChange(for: CGFloat.self) { geo in
                geo.contentOffset.y
            } action: { _, offset in
                if offset < -threshold, !fired {
                    fired = true
                    onPull()
                }
                // 回到顶部附近后允许下次触发
                if offset > -8 {
                    fired = false
                }
            }
        } else {
            content
        }
    }
}
#endif
