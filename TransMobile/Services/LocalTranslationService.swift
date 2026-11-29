import Foundation
import Hub
import MLXLMCommon
import MLXLLM

/// 本地模型的下载/加载状态，给界面显示「下载模型 45%」用。
/// nil = 空闲（模型已就绪或还没开始）。
@MainActor
final class LocalModelStatus: ObservableObject {
    static let shared = LocalModelStatus()
    @Published var message: String?
}

/// 设备端本地翻译：MLX 跑小型开源模型（默认 iPhone 用 Qwen2.5-1.5B、Mac 用 Qwen3-4B，4bit）。
/// 句子翻译常规路径走这里，省 DeepSeek 调用；查词仍走 DeepSeek API。
/// 模型第一次使用时按需下载（国内优先走 hf-mirror，失败回退官方 HF），下载后常驻缓存目录。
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

    /// 平台默认模型：可用 defaults localModelRepo 覆盖
    private var modelRepo: String {
        if let saved = UserDefaults.standard.string(forKey: "localModelRepo"), !saved.isEmpty {
            return saved
        }
        #if os(macOS)
        return "mlx-community/Qwen3-4B-4bit"
        #else
        return "mlx-community/Qwen2.5-1.5B-Instruct-4bit"
        #endif
    }

    // MARK: 对外接口

    func translate(_ text: String) async throws -> TranslationResult {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hit = cache[key] {
            touch(key)
            return hit
        }

        let container = try await getContainer()
        let source = LanguageDetect.source(of: text)
        let target = LanguageDetect.target(of: text)
        let targetName = target == "en" ? "English" : "Simplified Chinese"

        // 只管翻译的短提示词：没有语法规则，prefill 很轻
        var system = """
        You are a translation engine. Translate the user's text into \(targetName).
        Requirements: natural and idiomatic, like a native speaker; use simple everyday \
        words and short sentences that a beginner can understand and repeat.
        Output ONLY the translation: no explanations, no quotes, no extra words.
        """
        // Qwen3 默认开思考模式；/no_think 是它的软开关
        if modelRepo.lowercased().contains("qwen3") {
            system += "\n/no_think"
        }

        let chat: [Chat.Message] = [.system(system), .user(text)]

        let output: String = try await container.perform { (context: ModelContext) in
            let userInput = UserInput(chat: chat, processing: .init())
            let lmInput = try await context.processor.prepare(input: userInput)
            let parameters = GenerateParameters(
                maxTokens: 320, temperature: 0.2, repetitionPenalty: 1.05)
            var tokens: [Int] = []
            let info = try MLXLMCommon.generate(
                input: lmInput, parameters: parameters, context: context
            ) { token -> GenerateDisposition in
                if Task.isCancelled { return .stop }
                tokens.append(token)
                return .more
            }
            _ = info
            guard !Task.isCancelled else { throw CancellationError() }
            return context.tokenizer.decode(tokens: tokens)
        }

        let cleaned = Self.cleanup(output)
        let result = TranslationResult(
            original: text, translation: cleaned,
            sourceLanguage: source, targetLanguage: target)
        remember(result, for: key)
        return result
    }

    // MARK: 模型加载（镜像优先，官方 HF 兜底）

    private func getContainer() async throws -> ModelContainer {
        switch state {
        case .loaded(let container):
            return container
        case .loading(let task):
            return try await task.value
        case .idle:
            let repo = modelRepo
            let task = Task<ModelContainer, Error> {
                try await Self.loadContainer(repo: repo)
            }
            state = .loading(task)
            do {
                let container = try await task.value
                state = .loaded(container)
                await MainActor.run { LocalModelStatus.shared.message = nil }
                NSLog("LocalModel: \(repo) 就绪")
                return container
            } catch {
                state = .idle   // 允许下次重试
                await MainActor.run { LocalModelStatus.shared.message = nil }
                throw error
            }
        }
    }

    private static func loadContainer(repo: String) async throws -> ModelContainer {
        /// 进度上报：UI 显示「下载模型 xx%」；传空字符串表示结束
        func report(_ text: String) {
            Task { @MainActor in
                LocalModelStatus.shared.message = text.isEmpty ? nil : text
            }
        }

    let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
        // 国内直连 HF 不稳：先试 hf-mirror，同一个缓存目录，失败再回官方源。
        // 注意：hf-mirror 对部分仓库（如 mlx-community）直接 308 重定向回官方，
        // swift-transformers 会因重定向链丢 X-Repo-Commit 头而报 invalidMetadataError，
        // 所以下面的回退不是异常兜底，而是常规路径的一部分（失败只多花约 1 秒）。
        let mirror = HubApi(downloadBase: base, endpoint: "https://hf-mirror.com")
        do {
            report("下载翻译模型（镜像）…")
            let container = try await LLMModelFactory.shared.loadContainer(
                hub: mirror, configuration: ModelConfiguration(id: repo)
            ) { progress in
                report("下载翻译模型 \(Int(progress.fractionCompleted * 100))%")
            }
            report("")
            return container
        } catch {
            NSLog("LocalModel: 镜像加载失败，回退官方 HF —— \(error)")
            report("下载翻译模型 0%")
            let hub = HubApi(downloadBase: base)
            let container = try await LLMModelFactory.shared.loadContainer(
                hub: hub, configuration: ModelConfiguration(id: repo)
            ) { progress in
                report("下载翻译模型 \(Int(progress.fractionCompleted * 100))%（首次约 1GB，请耐心等待）")
            }
            report("")
            return container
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

    private func remember(_ result: TranslationResult, for key: String) {
        cache[key] = result
        touch(key)
        if cacheOrder.count > cacheLimit {
            cache[cacheOrder.removeFirst()] = nil
        }
    }
}
