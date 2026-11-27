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

    // MARK: - 缓存（输入改一个字再改回来，不用重新请求）

    private var translationCache: [String: TranslationResult] = [:]
    private var translationOrder: [String] = []
    private var lookupCache: [String: DictionaryResult] = [:]
    private var lookupOrder: [String] = []
    private let cacheLimit = 64

    private func touch(_ key: String, order: inout [String]) {
        if let idx = order.firstIndex(of: key) { order.remove(at: idx) }
        order.append(key)
    }

    private func remember<T>(_ value: T, for key: String,
                             cache: inout [String: T], order: inout [String]) {
        cache[key] = value
        touch(key, order: &order)
        if order.count > cacheLimit {
            cache[order.removeFirst()] = nil
        }
    }

    // MARK: 翻译句子

    func translate(_ text: String) async throws -> TranslationResult {
        let key = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hit = translationCache[key] {
            touch(key, order: &translationOrder)
            return TranslationResult(original: text,
                                     translation: hit.translation,
                                     sourceLanguage: hit.sourceLanguage,
                                     targetLanguage: hit.targetLanguage,
                                     grammar: hit.grammar)
        }

        var lastContent = ""
        // 解析失败（夹了 markdown 围栏、或干脆没给 JSON）时重试一次，别把原文当译文
        for _ in 0..<2 {
            let content = try await chat(system: Self.translatePrompt, user: text)
            lastContent = content
            if let data = JSONPayload.data(from: content),
               let parsed = try? JSONDecoder().decode(TranslationResult.self, from: data),
               !parsed.translation.isEmpty {
                let result = TranslationResult(
                    original: text,
                    translation: parsed.translation,
                    sourceLanguage: parsed.sourceLanguage.isEmpty ? LanguageDetect.source(of: text) : parsed.sourceLanguage,
                    targetLanguage: parsed.targetLanguage.isEmpty ? LanguageDetect.target(of: text) : parsed.targetLanguage,
                    grammar: parsed.grammar
                )
                remember(result, for: key, cache: &translationCache, order: &translationOrder)
                return result
            }
        }

        // 两次都没拿到可用 JSON：兜底把模型原文当译文，至少不丢内容
        let result = TranslationResult(
            original: text,
            translation: lastContent,
            sourceLanguage: LanguageDetect.source(of: text),
            targetLanguage: LanguageDetect.target(of: text),
            grammar: []
        )
        remember(result, for: key, cache: &translationCache, order: &translationOrder)
        return result
    }

    // MARK: 查单词

    func lookup(_ word: String) async throws -> DictionaryResult {
        let key = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let hit = lookupCache[key] {
            touch(key, order: &lookupOrder)
            return hit
        }
        for _ in 0..<2 {
            let content = try await chat(system: Self.dictionaryPrompt, user: word)
            if let data = JSONPayload.data(from: content),
               let parsed = try? JSONDecoder().decode(DictionaryResult.self, from: data),
               !parsed.word.isEmpty {
                remember(parsed, for: key, cache: &lookupCache, order: &lookupOrder)
                return parsed
            }
        }
        throw DeepSeekError.unparseable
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
      "target_language": "zh|en",
      "grammar": [
        { "text": "译文中的谓语动词短语", "kind": "verb" },
        { "text": "译文中的介词短语", "kind": "preposition" },
        { "text": "从句开头的那个引导词/关系词（只填这一个词，如 why）", "kind": "connector" },
        { "text": "译文中的非谓语动词短语", "kind": "nonfinite" }
      ]
    }
    grammar 只在译文是英文（target_language 为 en）时标注，尽量标全：一句话可以有多条、按出现顺序返回：
    - verb：每个谓语动词短语都标，包括 be 动词 is/are/was/were、助动词和情态动词、并列谓语和从句谓语；只填动词部分，不要带主语代词（I/you/he/she/we/they），不要标名词、代词、形容词；缩写 I'm/he's/they're 整体标，不要拆成 'm/'s。
    - preposition：每个最外层介词短语都标，必须以介词开头（in/on/at/with/by/for/of/to/from/about/after/before/during/through/into/over/under/between/among 等）；单个代词/名词、时间副词短语（yesterday、last year、every day）不是介词短语；内层嵌套的介词短语不单独标；to＋名词/地点（go to work、on my way to work）属于介词短语，但 want/have/try 等动词后的 to＋动词原形是不定式，不是介词短语。
    - connector：每个从句开头的那一个引导词/关系词都标，只填这一个词或固定搭配（that、which、who、why、when、where、whether、because、if、although、though、while、since、as、unless、until、before、after、so、even though、as soon as、so that 等），不要把后面的从句内容填进来，不要填主语代词；从句省略主语时引导词仍要标，例如 'He watches the news while eating breakfast.' 要标 while 为 connector、eating breakfast 为 nonfinite；没有显式引导词就不标。
    - nonfinite：每个最外层非谓语动词短语都标（to do / doing / done 加宾语或状语），只有 to＋动词原形才是不定式（want to work、to work better）；用 and/or 并列的第二个动词如果还在这个非谓语结构里（to stay and watch），也标 nonfinite，不要标成 verb；内层更小的不定式不单独标；单个作形容词的分词（如 exhausted）不标。
    text 必须是 translation 的原文子串、区分大小写；译文是中文或找不到时返回空数组。同一个 text 只能有一种 kind，只允许“外层短语＋里面独立的动名词”这种嵌套（如介词短语 after finishing work 整体标 preposition，里面的 finishing work 标 nonfinite），不要把同一段文字同时标成两种。
    标注示例（只示意切分，不要照抄例句）：
    - "I don't know why he didn't come yesterday." → don't know=verb，why=connector，didn't come=verb（yesterday 是时间副词，不标）
    - "He watches the news while eating breakfast at the kitchen table." → watches=verb，while=connector，eating breakfast=nonfinite，at the kitchen table=preposition
    - "I'm sitting in the cafe near the office, waiting for a friend." → I'm sitting=verb，in the cafe near the office=preposition，waiting for a friend=nonfinite
    """

    private static let dictionaryPrompt = """
    你是一个说话特接地气的双语词典，用大白话解释词条，严格返回一个 json 对象，不要 markdown、不要多余内容：

    {
      "word": "查询的单词",
      "phonetic": "音标，形如 /.../，没有就填空字符串；查中文词时填对应英文词及其音标，形如「/pəˈsɪmən/ persimmon」",
      "pos": "词性缩写：n. / v. / adj. / adv. / prep. / pron. / phrase 等；有多个词性用「adj./n.」",
      "meaning": "中文大白话释义，挑最常用的 1-3 个意思，用 ①②③ 分条，每条一句话",
      "example": "一句日常口语里真的会用的英文例句",
      "example_translation": "例句的大白话中文翻译",
      "example_grammar": [
        { "text": "例句中的谓语动词短语", "kind": "verb" },
        { "text": "例句中的介词短语", "kind": "preposition" },
        { "text": "从句开头的那个引导词/关系词（只填这一个词，如 why）", "kind": "connector" },
        { "text": "例句中的非谓语动词短语", "kind": "nonfinite" }
      ]
    }

    规则：
    1. 查英文单词：word 填原词，pos 填最常用词性，meaning 用中文大白话解释
    2. 查中文词：word 填中文原词，phonetic 必须给出对应英文词的音标和拼写（形如「/pəˈsɪmən/ persimmon」），pos 填该英文词的词性，meaning 填空字符串（用户只关心英文词、音标和例句），example 用英文
    3. 例句必须日常口语，拒绝书面语
    4. example_grammar 只标英文例句，尽量标全（一句话可以有多条、按出现顺序）：
       - verb：每个谓语动词短语都标，含 be 动词、助动词/情态动词、并列谓语；只填动词部分，不要带主语代词
       - preposition：每个最外层介词短语都标（介词＋宾语，如 in the morning、with my sister、at the station、after dinner）；必须以介词开头，单个代词/名词、时间副词短语（last year、yesterday、every day）不是介词短语；内层嵌套的介词短语（on my way to work 里的 to work）不单独标；to＋名词/地点（go to work）属于介词短语
       - connector：每个从句开头的那一个引导词/关系词都标（that、which、who、whom、whose、when、where、why、whether、because、if、although、though、while、since、as、unless、until、before、after、so、even though、as soon as、so that 等）；只填这个词/固定搭配，不要把整个从句填进来，不要填主语代词；从句省略主语时引导词仍要标，例如 'He watches the news while eating breakfast.' 要标 while 为 connector、eating breakfast 为 nonfinite；没有显式引导词就不标
       - nonfinite：每个最外层非谓语动词短语都标（to do、doing、done）；只有 to＋动词原形才是不定式（want to work、to work better）；用 and/or 并列的第二个动词如果还在这个非谓语结构里（to stay and watch），也标 nonfinite，不要标成 verb；里面更小的不定式不单独标；单个作形容词的分词不标
       - text 必须是 example 的原文子串，区分大小写；没有就返回空数组
       - 同一个 text 只能有一种 kind，只允许“外层短语＋里面独立的动名词”这种嵌套（如 after finishing work 整体标 preposition，里面的 finishing work 标 nonfinite），不要把同一段文字同时标成两种
    示例：example "Can you grab me a coffee while you're out?" → grab=verb，while=connector（没有介词短语就不标）
    """
}
