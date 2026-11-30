import Foundation

/// 这个 App 只做一件事：中文 → 英文。不按输入猜语言，方向固定。
enum LanguageDetect {
    static let sourceLanguage = "zh"
    static let targetLanguage = "en"

    static func source(of _: String) -> String { sourceLanguage }
    static func target(of _: String) -> String { targetLanguage }
}

// MARK: - 查询类型（历史遗留，当前只有句子翻译）

enum QueryKind {
    case word
    case sentence
}
