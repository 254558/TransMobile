import Foundation
#if os(macOS)
import CoreServices
#endif

/// 系统自带词典（完全离线、零成本）：DeepSeek 查词失败时的兜底。
/// 仅 macOS——iOS SDK 不提供 DictionaryServices 的程序化接口。
/// 释义内容取决于设备上下载过哪些系统词典；没装词典则返回 nil 走错误卡。
#if os(macOS)
enum OfflineDictionary {
    static func lookup(_ word: String) -> DictionaryResult? {
        let term = word as CFString
        let range = CFRange(location: 0, length: CFStringGetLength(term))
        let raw = DCSCopyTextDefinition(nil, term, range)?.takeRetainedValue() as String?
        guard let raw, !raw.isEmpty else { return nil }
        let text = stripTags(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return DictionaryResult(
            word: word, phonetic: "", pos: "离线词典",
            meaning: text, example: "", exampleTranslation: "")
    }

    /// 词典接口返回带标记的文本，粗略剥掉标签并还原常见实体
    private static func stripTags(_ s: String) -> String {
        guard let re = try? NSRegularExpression(pattern: "<[^>]+>") else { return s }
        let range = NSRange(s.startIndex..., in: s)
        return re.stringByReplacingMatches(in: s, range: range, withTemplate: "")
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
    }
}
#endif
