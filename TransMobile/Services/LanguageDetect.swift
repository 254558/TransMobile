import Foundation

/// 跟 macOS 版同一套启发式判断：按汉字占比猜语言，再区分日文假名
enum LanguageDetect {
    /// 汉字（表意文字）占比
    private static func cjkRatio(_ text: String) -> Double {
        let cjk = text.unicodeScalars.filter { $0.properties.isIdeographic }.count
        return Double(cjk) / Double(max(text.count, 1))
    }

    static func isJapanese(_ text: String) -> Bool {
        let kana = text.unicodeScalars.filter {
            (0x3040...0x30FF).contains($0.value) || (0xFF66...0xFF9F).contains($0.value)
        }.count
        return Double(kana) / Double(max(text.count, 1)) > 0.1
    }

    static func isChinese(_ text: String) -> Bool {
        cjkRatio(text) > 0.3 && !isJapanese(text)
    }

    /// 源语言：zh / en / ja
    static func source(of text: String) -> String {
        if isJapanese(text) { return "ja" }
        return isChinese(text) ? "zh" : "en"
    }

    /// 目标语言：中文 → 英文，其余（含日文）→ 中文
    static func target(of text: String) -> String {
        source(of: text) == "zh" ? "en" : "zh"
    }
}

// MARK: - 查询类型分类

enum QueryKind {
    case word
    case sentence
}

extension LanguageDetect {
    /// 一个词 → 查词；一句话 → 翻译
    static func classify(_ text: String) -> QueryKind {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return .sentence }
        let cjk = t.unicodeScalars.filter {
            $0.properties.isIdeographic || (0x3040...0x30FF).contains($0.value)
        }.count
        let ratio = Double(cjk) / Double(t.count)
        if ratio > 0.5 {
            // 中文/日文：≤4 字且无标点 → 词
            let hasPunct = t.unicodeScalars.contains { CharacterSet.punctuationCharacters.contains($0) }
            return (t.count <= 4 && !hasPunct) ? .word : .sentence
        }
        // 英文等：按空格/连字符分词，单个词 → 查词
        let tokens = t.split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "'" || $0 == "’" })
        return tokens.count <= 1 ? .word : .sentence
    }
}
