import Foundation

// MARK: - 文档翻译服务（块级，非 JSON 模式）

actor DocTranslationService {
    static let shared = DocTranslationService()

    private let endpoint = URL(string: "https://api.deepseek.com/chat/completions")!
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config)
    }()

    private static let systemPrompt = """
    你是 Markdown 文档的中译英翻译器。把用户给的一段内容翻译成英文，严格遵守：
    1. 只翻译文字本身，不添加任何解释、标题、前言或总结
    2. 保留原文的 Markdown 行内标记：**粗体**、*斜体*、`行内代码`、[链接](url) 都要原样保留（链接文字翻译、URL 不动）
    3. 如果内容是 Markdown 表格：必须输出同样列数、同样行数的表格，保留每行的 | 分隔符和 |---| 分隔行（对齐冒号也保留），只翻译单元格里的文字
    4. 代码、URL、专有名词、人名不翻译
    5. 用简单自然的英文，句子短，能被非母语者看懂
    6. 直接输出译文，不要用代码块包裹，不要加引号
    """

    /// 翻译一个块
    func translate(_ text: String) async throws -> String {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return text }

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(AppConfig.apiKey)", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "model": "deepseek-chat",
            "messages": [
                ["role": "system", "content": Self.systemPrompt],
                ["role": "user", "content": text]
            ],
            "temperature": 0.2
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw DocError.badResponse
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw DocError.badResponse
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    enum DocError: LocalizedError {
        case badResponse
        var errorDescription: String? { "接口返回异常" }
    }
}

// MARK: - 块翻译引擎（缓存 + 限并发 + 取消旧任务）

@MainActor
final class DocTranslator: ObservableObject {
    @Published var blocks: [MDBlock] = []
    @Published var translations: [Int: String] = [:]   // 块 id → 译文
    @Published var progress: (done: Int, total: Int) = (0, 0)

    private var cache: [String: String] = [:]          // 原文 → 译文（跨次复用）
    private var currentTask: Task<Void, Never>?
    private let maxConcurrent = 3

    /// 文本变化：重新解析 + 增量翻译
    func update(_ text: String) {
        let newBlocks = MarkdownParser.parse(text)
        blocks = newBlocks

        // 先用缓存填充
        var result: [Int: String] = [:]
        var pending: [(id: Int, content: String)] = []
        for block in newBlocks where block.isTranslatable {
            if let cached = cache[block.content] {
                result[block.id] = cached
            } else {
                pending.append((block.id, block.content))
            }
        }
        translations = result

        currentTask?.cancel()
        guard !pending.isEmpty else {
            progress = (0, 0)
            return
        }
        progress = (0, pending.count)

        currentTask = Task { [weak self] in
            await self?.runQueue(pending)
        }
    }

    /// 分批并发翻译（每批 maxConcurrent 个，批内并行）
    private func runQueue(_ pending: [(id: Int, content: String)]) async {
        var index = 0
        var done = 0
        let total = pending.count

        while index < pending.count {
            if Task.isCancelled { return }
            let batch = Array(pending[index..<min(index + maxConcurrent, pending.count)])
            index += batch.count

            await withTaskGroup(of: (Int, String, String)?.self) { group in
                for item in batch {
                    group.addTask { [weak self] in
                        guard let self else { return nil }
                        do {
                            let translated = try await DocTranslationService.shared.translate(item.content)
                            await MainActor.run {
                                self.cache[item.content] = translated
                            }
                            return (item.id, item.content, translated)
                        } catch {
                            Self.log("block \(item.id) failed: \(error)")
                            return nil
                        }
                    }
                }
                for await result in group {
                    if Task.isCancelled { return }
                    if let (id, content, translated) = result {
                        // 块结构可能已变，按内容匹配当前块
                        if blocks.contains(where: { $0.id == id && $0.content == content }) {
                            translations[id] = translated
                        }
                        done += 1
                        progress = (done, total)
                    }
                }
            }
        }
        if !Task.isCancelled {
            progress = (done, total)
        }
    }

    /// 译文（无译文时回退显示原文）
    func translation(for block: MDBlock) -> String {
        translations[block.id] ?? block.content
    }

    var isTranslating: Bool {
        progress.total > 0 && progress.done < progress.total
    }

    /// 诊断日志（临时）
    nonisolated static func log(_ message: String) {
        let line = "[\(Date())] \(message)\n"
        let url = URL(fileURLWithPath: "/tmp/transdoc.log")
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile()
            handle.write(Data(line.utf8))
            try? handle.close()
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
