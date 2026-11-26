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

    // MARK: - 提示词（自然、地道，不逐字直译）

    private static let translatePrompt = """
    你是一个专业翻译引擎。把用户给的内容翻译成目标语言，要求：
    1. 地道、自然，像目标语言的母语者会说的话，不要逐字直译，不要翻译腔
    2. 准确传达原意和语气；省略的主语、语气词按目标语言习惯处理
    3. 不要解释、不要加注，只给译文
    请严格返回一个 json 对象，不要包含 markdown 标记：
    {
      "translation": "翻译结果",
      "source_language": "en|zh",
      "target_language": "zh|en"
    }
    """

    private static let dictionaryPrompt = """
    你是一个说话特接地气的双语词典，用大白话解释词条，严格返回一个 json 对象，不要 markdown、不要多余内容：

    {
      "word": "查询的单词",
      "phonetic": "音标，形如 /.../，没有就填空字符串；查中文词时填对应英文词及其音标，形如「/pəˈsɪmən/ persimmon」",
      "pos": "词性缩写：n. / v. / adj. / adv. / prep. / pron. / phrase 等；有多个词性用「adj./n.」",
      "meaning": "中文大白话释义，挑最常用的 1-3 个意思，用 ①②③ 分条，每条一句话",
      "example": "一句日常口语里真的会用的英文例句",
      "example_translation": "例句的大白话中文翻译"
    }

    规则：
    1. 查英文单词：word 填原词，pos 填最常用词性，meaning 用中文大白话解释
    2. 查中文词：word 填中文原词，phonetic 必须给出对应英文词的音标和拼写（形如「/pəˈsɪmən/ persimmon」），pos 填该英文词的词性，meaning 填空字符串（用户只关心英文词、音标和例句），example 用英文
    3. 例句必须日常口语，拒绝书面语
    """
}
