import Foundation
import MLX
import MLXLMCommon
import MLXLLM

/// 设备端本地翻译：MLX 跑小型开源模型（iPhone / Mac 同款：Qwen3-4B-Instruct-2507，4bit）。
/// 模型直接打包在 App 里，加载自 Bundle，**运行期不需要任何网络**。
/// 开发机上也兼容历史缓存目录（Bundle 里没有时回退）。
actor LocalTranslationService {
    static let shared = LocalTranslationService()

    private enum LoadState {
        case idle
        case loading(Task<ModelContainer, Error>)
        case loaded(ModelContainer)
    }

    private var state: LoadState = .idle
    private var cache: [String: TranslationResult] = [:]
    private var cacheOrder: [String] = []
    private let cacheLimit = 16
    private var lookupCache: [String: DictionaryResult] = [:]
    private var lookupOrder: [String] = []
    private let lookupLimit = 64

    /// 生成串行门：同一时间只跑一个生成，且**绝不在 token 中途取消**。
    /// iOS 上中途取消会触发 Metal 断言（addCompletedHandler after commit）直接闪退；
    /// 单句生成不到 1 秒，排队等它跑完再开始下一句即可。
    private let gate = AsyncSemaphore(value: 1)
    private var isGenerating = false
    private var pendingUnload = false

    /// 打包进 App 的模型文件夹名（Resources/Qwen3-4B-Instruct-2507-4bit）
    private static let bundledFolder = "Qwen3-4B-Instruct-2507-4bit"
    private static let repoName = "mlx-community/Qwen3-4B-Instruct-2507-4bit"

    // MARK: 模型目录

    /// Bundle 里的模型目录（正常路径）
    private static var bundledModelDir: URL? {
        Bundle.main.url(forResource: bundledFolder, withExtension: nil)
    }

    /// 开发机兜底：历史缓存目录（Bundle 里没有模型时用）
    private static var cachedModelDir: URL? {
        var bases: [URL] = []
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            bases.append(caches)
        }
        if let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            bases.append(support)
        }
        for base in bases {
            let dir = base.appendingPathComponent("models/\(repoName)", isDirectory: true)
            guard FileManager.default.fileExists(atPath: dir.appendingPathComponent("config.json").path) else {
                continue
            }
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            if files.contains(where: { $0.lastPathComponent.hasSuffix(".safetensors") }) {
                return dir
            }
        }
        return nil
    }

    private static var modelDirectory: URL? {
        bundledModelDir ?? cachedModelDir
    }

    // MARK: 对外接口

    /// 启动/回前台预热：让第一句翻译不用等权重读盘
    func preheatIfCached() async {
        guard Self.modelDirectory != nil else { return }
        _ = try? await getContainer()
    }

    /// 退后台释放权重：~1GB 常驻内存容易被系统杀进程。
    /// 回前台首次翻译会自动重新加载（配合预热无感）。
    /// 正在生成时先记下，等生成完整结束后再卸——后台动 Metal 会闪退。
    func unload() {
        if isGenerating {
            pendingUnload = true
            NSLog("LocalModel: 生成中，结束后再卸载")
            return
        }
        performUnload()
    }

    private func performUnload() {
        guard case .loaded = state else { return }
        state = .idle
        MLX.GPU.clearCache()
        NSLog("LocalModel: 已卸载（释放权重内存）")
    }

    /// 设备端查词：本地模型生成音标/词性/大白话释义/口语例句（离线）。
    /// 点译文里的词才调用；失败时调用方可用内置 ECDICT 词库兜底。
    func lookup(_ word: String) async throws -> DictionaryResult {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let hit = lookupCache[key] {
            touchLookup(key)
            return hit
        }

        await gate.wait()
        defer { gate.signal() }
        if Task.isCancelled { throw CancellationError() }

        let container = try await getContainer()
        var system = """
        你是一个说话特接地气的双语词典，用大白话解释词条。
        严格返回一个 json 对象，不要 markdown、不要多余内容：
        {
          "word": "查询的词",
          "phonetic": "音标，形如 /.../，没有就填空字符串；查中文词时给对应英文词的音标和拼写",
          "pos": "词性缩写：n. / v. / adj. / adv. / prep. / phrase 等",
          "meaning": "中文大白话释义，最常用的 1-3 个意思，用 ①②③ 分条，每条一句话",
          "example": "一句日常口语里真的会用的英文例句",
          "example_translation": "例句的大白话中文翻译"
        }
        规则：
        1. 查英文词：word 填原词，meaning 用中文大白话
        2. 查中文词：word 填中文原词，phonetic 给对应英文词的音标和拼写，example 用英文
        3. 例句必须日常口语，拒绝书面语
        """
        if Self.repoName.lowercased().contains("qwen3") {
            system += "\n/no_think"
        }

        let chat: [Chat.Message] = [.system(system), .user(word)]
        isGenerating = true
        defer {
            isGenerating = false
            if pendingUnload {
                pendingUnload = false
                performUnload()
            }
        }

        let output: String = try await container.perform { (context: ModelContext) in
            let input = try await context.processor.prepare(input: UserInput(chat: chat, processing: .init()))
            let parameters = GenerateParameters(
                maxTokens: 260, temperature: 0.3, repetitionPenalty: 1.05)
            var tokens: [Int] = []
            _ = try MLXLMCommon.generate(
                input: input, parameters: parameters, context: context
            ) { token -> GenerateDisposition in
                tokens.append(token)
                return .more
            }
            return context.tokenizer.decode(tokens: tokens)
        }

        let cleaned = Self.cleanup(output)
        guard let data = JSONPayload.data(from: cleaned),
              let parsed = try? JSONDecoder().decode(DictionaryResult.self, from: data),
              !parsed.word.isEmpty else {
            throw LocalLookupError.unparseable
        }
        rememberLookup(parsed, for: key)
        return parsed
    }

    func translate(_ text: String) async throws -> TranslationResult {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        NSLog("LocalModel: translate 输入「\(key.prefix(30))」")
        if let hit = cache[key] {
            touch(key)
            return hit
        }

        // 串行门：上一句完整生成结束后才开始这一句（不做 token 中途取消）
        await gate.wait()
        defer { gate.signal() }
        // 排队期间已被新输入取代：不占用 GPU，直接让位
        if Task.isCancelled {
            throw CancellationError()
        }

        let container = try await getContainer()
        // 唯一支持的翻译方向：中文 → 英文
        let source = LanguageDetect.sourceLanguage
        let target = LanguageDetect.targetLanguage

        // 只管翻译的短提示词：没有语法规则，prefill 很轻
        var system = """
        You are a translation engine. Translate the user's Chinese text into English.
        Requirements: natural and idiomatic, like a native speaker; use simple everyday \
        words and short sentences that a beginner can understand and repeat.
        Output ONLY the translation: no explanations, no quotes, no extra words.
        """
        // Qwen3 默认开思考模式；/no_think 是它的软开关
        if Self.repoName.lowercased().contains("qwen3") {
            system += "\n/no_think"
        }

        let chat: [Chat.Message] = [.system(system), .user(text)]

        isGenerating = true
        defer {
            isGenerating = false
            if pendingUnload {
                pendingUnload = false
                performUnload()
            }
        }

        let output: String = try await container.perform { (context: ModelContext) in
            let userInput = UserInput(chat: chat, processing: .init())
            let lmInput = try await context.processor.prepare(input: userInput)
            let parameters = GenerateParameters(
                maxTokens: 320, temperature: 0.2, repetitionPenalty: 1.05)
            var tokens: [Int] = []
            // 注意：这里绝不响应 Task 取消——iOS 上中途取消会触发 Metal 断言闪退。
            // 被新输入取代的旧生成会自然跑完，调用方看到 isCancelled 自己丢弃结果。
            let info = try MLXLMCommon.generate(
                input: lmInput, parameters: parameters, context: context
            ) { token -> GenerateDisposition in
                tokens.append(token)
                return .more
            }
            NSLog("LocalModel: 翻译完成 输入 %d tok（%.2fs）｜ 输出 %d tok（%.2fs，%.1f tok/s）",
                  info.promptTokenCount, info.promptTime,
                  info.generationTokenCount, info.generateTime, info.tokensPerSecond)
            return context.tokenizer.decode(tokens: tokens)
        }

        let cleaned = Self.cleanup(output)
        let result = TranslationResult(
            original: text, translation: cleaned,
            sourceLanguage: source, targetLanguage: target)
        remember(result, for: key)
        return result
    }

    // MARK: 模型加载

    private func getContainer() async throws -> ModelContainer {
        switch state {
        case .loaded(let container):
            return container
        case .loading(let task):
            return try await task.value
        case .idle:
            guard let dir = Self.modelDirectory else {
                throw LocalModelError.missing
            }
            let task = Task<ModelContainer, Error> {
                NSLog("LocalModel: 从 App 内置目录加载 \(dir.path)")
                return try await LLMModelFactory.shared.loadContainer(
                    configuration: ModelConfiguration(directory: dir))
            }
            state = .loading(task)
            do {
                let container = try await task.value
                state = .loaded(container)
                NSLog("LocalModel: 就绪")
                return container
            } catch {
                state = .idle   // 允许下次重试
                throw error
            }
        }
    }

    // MARK: 输出清理与缓存

    /// 去掉思考块、包裹引号和首尾空白；小模型偶尔会带这些装饰
    static func cleanup(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let think = try? NSRegularExpression(pattern: "<think>[\\s\\S]*?(?:</think>|$)") {
            let range = NSRange(s.startIndex..., in: s)
            s = think.stringByReplacingMatches(in: s, range: range, withTemplate: "")
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.count >= 2, s.hasPrefix("\""), s.hasSuffix("\"") {
            s = String(s.dropFirst().dropLast())
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func touch(_ key: String) {
        if let idx = cacheOrder.firstIndex(of: key) { cacheOrder.remove(at: idx) }
        cacheOrder.append(key)
    }

    private func touchLookup(_ key: String) {
        if let idx = lookupOrder.firstIndex(of: key) { lookupOrder.remove(at: idx) }
        lookupOrder.append(key)
    }

    private func rememberLookup(_ result: DictionaryResult, for key: String) {
        lookupCache[key] = result
        touchLookup(key)
        if lookupOrder.count > lookupLimit {
            lookupCache[lookupOrder.removeFirst()] = nil
        }
    }

    private func remember(_ result: TranslationResult, for key: String) {
        cache[key] = result
        touch(key)
        if cacheOrder.count > cacheLimit {
            cache[cacheOrder.removeFirst()] = nil
        }
    }
}

/// 异步信号量：限制同时进入临界区的任务数（生成串行化用）。
/// 用 class + NSLock 而不是 struct——actor 里无法 await 调用 mutating 隔离方法。
final class AsyncSemaphore {
    private let lock = NSLock()
    private var count: Int
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(value: Int) {
        count = value
    }

    func wait() async {
        lock.lock()
        if count > 0 {
            count -= 1
            lock.unlock()
            return
        }
        lock.unlock()
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            lock.lock()
            if count > 0 {
                // 等待期间令牌被 signal 补上了，直接消费
                count -= 1
                lock.unlock()
                c.resume()
                return
            }
            waiters.append(c)
            lock.unlock()
        }
    }

    func signal() {
        lock.lock()
        defer { lock.unlock() }
        if !waiters.isEmpty {
            // 把令牌直接交给下一个等待者
            waiters.removeFirst().resume()
        } else {
            count += 1
        }
    }
}

enum LocalModelError: LocalizedError {
    case missing
    var errorDescription: String? { "App 内置模型缺失，请重新安装" }
}

enum LocalLookupError: LocalizedError {
    case unparseable
    var errorDescription: String? { "本地模型没给出可用的词典结果" }
}
