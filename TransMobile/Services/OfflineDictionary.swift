import Foundation
#if os(macOS)
import CoreServices
#endif

/// 查词的唯一入口（完全离线）：
/// 1. 内置 ECDICT 精简词库（iPhone / Mac 都可用）
/// 2. Mac 再补一层系统自带词典（DCSCopyTextDefinition）
/// 都没有则由调用方显示「本地词库未收录」。
enum OfflineDictionary {
    static func lookup(_ word: String) -> DictionaryResult? {
        if let hit = ECDICTStore.shared.lookup(word) {
            return hit
        }
        #if os(macOS)
        if let dcs = systemDictionary(word) {
            return dcs
        }
        #endif
        return nil
    }

    #if os(macOS)
    /// 系统自带词典：内容取决于设备上下载过哪些系统词典
    private static func systemDictionary(_ word: String) -> DictionaryResult? {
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
    #endif
}
