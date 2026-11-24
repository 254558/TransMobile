import Foundation

// MARK: - API 响应类型

private struct ChatResponse: Codable {
    let choices: [Choice]
}

private struct Choice: Codable {
    let message: ChatMessage
}

private struct ChatMessage: Codable {
    let content: String
}

// MARK: - 错误

enum DeepSeekError: LocalizedError {
    case badStatus(Int)
    case emptyResponse
    case unparseable

    var errorDescription: String? {
        switch self {
        case .badStatus(let code): return "接口返回错误 (HTTP \(code))"
        case .emptyResponse: return "DeepSeek 返回为空，稍后再试"
        case .unparseable: return "结果解析失败，请重试"
        }
    }
}

// MARK: - 服务

actor DeepSeekService {
    static let shared = DeepSeekService()

    private let endpoint = URL(string: "https://api.deepseek.com/chat/completions")!
    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        return URLSession(configuration: config)
    }()

    // MARK: 翻译句子

    func translate(_ text: String) async throws -> TranslationResult {
        let content = try await chat(system: Self.translatePrompt, user: text)

        if let data = content.data(using: .utf8),
           let parsed = try? JSONDecoder().decode(TranslationResult.self, from: data) {
            return TranslationResult(
                original: text,
                translation: parsed.translation,
                sourceLanguage: parsed.sourceLanguage.isEmpty ? LanguageDetect.source(of: text) : parsed.sourceLanguage,
                targetLanguage: parsed.targetLanguage.isEmpty ? LanguageDetect.target(of: text) : parsed.targetLanguage
            )
        }

        // 兜底：模型没按 JSON 返回时，直接把原文内容当结果用
        return TranslationResult(
            original: text,
            translation: content,
            sourceLanguage: LanguageDetect.source(of: text),
            targetLanguage: LanguageDetect.target(of: text)
        )
    }

    // MARK: 查单词

    func lookup(_ word: String) async throws -> DictionaryResult {
        let content = try await chat(system: Self.dictionaryPrompt, user: word)
        guard let data = content.data(using: .utf8),
              let parsed = try? JSONDecoder().decode(DictionaryResult.self, from: data) else {
            throw DeepSeekError.unparseable
        }
        return parsed
    }

    // MARK: - 底层请求

    private func chat(system: String, user: String) async throws -> String {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(AppConfig.apiKey)", forHTTPHeaderField: "Authorization")

        let body: [String: Any] = [
            "model": "deepseek-chat",
            "messages": [
                ["role": "system", "content": system],
                ["role": "user", "content": user]
            ],
            "temperature": 0.1,
            "response_format": ["type": "json_object"]
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)

        guard let http = response as? HTTPURLResponse else {
            throw DeepSeekError.emptyResponse
        }
        guard http.statusCode == 200 else {
            throw DeepSeekError.badStatus(http.statusCode)
        }

        let apiResponse = try JSONDecoder().decode(ChatResponse.self, from: data)
        guard let content = apiResponse.choices.first?.message.content, !content.isEmpty else {
            throw DeepSeekError.emptyResponse
        }
        return content
    }

    // MARK: - 提示词（沿用 macOS 版「大白话口语」风格）

    private static let translatePrompt = """
    你是一个帮词汇量很少的人开口说英语的口语翻译工具，严格遵守以下所有强制规则，绝对不能违反：
    1. 你的目标不是翻译得地道，而是让词汇量很少的人也能看懂、也能照着说出口
    2. 中文译英文：只准用最最基础的常用词（幼儿园到小学级别的词汇），句子越短越好，一句只表达一个意思；宁可用三个简单词绕一下，也绝不用一个生僻词；不要俚语、不要高级说法；语序按英语母语者的自然习惯，不要照搬中文语序
    3. 英文译中文：只用大白话、日常口语、接地气，不用成语、不用书面词、不用文雅表达
    4. 坚决精简：能短就短，删掉所有冗余修饰，只保留最核心意思
    5. 禁止任何解释、补充、备注、格式化，只输出翻译结果
    6. 杜绝机器翻译感、杜绝学术感、杜绝商务正式感
    7. 如果原文说得断断续续、有重复、语无伦次，先理解说话人真正想表达的意思，再翻译成一句干净通顺的话；忽略「嗯、啊、呃、那个、就是说」这类填充词和重复的碎片，不要逐字翻译

    请严格返回一个 json 对象，不要包含 markdown 标记：
    {
      "translation": "翻译结果",
      "source_language": "en|zh|ja",
      "target_language": "zh|en"
    }
    """

    private static let dictionaryPrompt = """
    你是一个说话特接地气的双语词典，用大白话解释词条，严格返回一个 json 对象，不要 markdown、不要多余内容：

    {
      "word": "查询的单词",
      "phonetic": "音标，形如 /.../，没有就填空字符串；查中文词时填对应英文词及其音标，形如「/pəˈsɪmən/ persimmon」",
      "meaning": "中文大白话释义，挑最常用的 1-3 个意思，用 ①②③ 分条，每条一句话",
      "example": "一句日常口语里真的会用的英文例句",
      "example_translation": "例句的大白话中文翻译"
    }

    规则：
    1. 查英文单词：word 填原词，meaning 用中文大白话解释
    2. 查中文词：word 填中文原词，phonetic 必须给出对应英文词的音标和拼写（形如「/pəˈsɪmən/ persimmon」），meaning 填空字符串（用户只关心英文词、音标和例句），example 用英文
    3. 例句必须日常口语，拒绝书面语
    4. 不要返回词性，用户不关心
    """
}
