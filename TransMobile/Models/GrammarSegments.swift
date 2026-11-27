import Foundation
import CoreGraphics
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// 标注落在某一行上的一段：横向用 rect，纵向用基线和字体度量
struct GrammarSegment: Identifiable {
    let id = UUID()
    let kind: String
    /// 该行文字的水平范围（x 用这里，纵向用基线和字体度量）
    let rect: CGRect
    /// 这一行的基线 y（文本坐标）
    let baseline: CGFloat
    /// 字体上伸部（正数）
    let ascent: CGFloat
    /// 字体下伸部（正数）
    let descent: CGFloat
    let order: Int
    /// 这条标在被换行切成几段里的第几段（从 0 开始）
    var fragmentIndex: Int = 0
    /// 一共被切成几段；1 表示没换行
    var fragmentCount: Int = 1
}

enum GrammarSegments {
    static func build(text: String, marks: [GrammarMark], width: CGFloat,
                      fontSize: CGFloat, lineSpacing: CGFloat,
                      fontName: String) -> [GrammarSegment] {
        guard width > 0, !text.isEmpty, !marks.isEmpty else { return [] }
        #if os(iOS)
        let font = UIFont(name: fontName, size: fontSize)
            ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        #else
        let font = NSFont(name: fontName, size: fontSize)
            ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        #endif
        // 手绘笔触会上下抖动，标注要按真实 ascent/descent 再留出余量
        let ascent = abs(font.ascender)
        let descent = abs(font.descender)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        let storage = NSTextStorage(string: text, attributes: [.font: font, .paragraphStyle: paragraph])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)

        let resolved = resolve(text: text, marks: marks)
        guard !resolved.isEmpty else { return [] }

        var out: [GrammarSegment] = []
        for item in resolved {
            var parts: [GrammarSegment] = []
            let glyphRange = layout.glyphRange(forCharacterRange: item.range, actualCharacterRange: nil)
            // 逐行取文字横向范围，并从 TextKit 拿到这一行的真实基线
            layout.enumerateLineFragments(forGlyphRange: glyphRange) { lineRect, _, container, lineGlyphRange, _ in
                let clamped = NSIntersectionRange(lineGlyphRange, glyphRange)
                guard clamped.length > 0 else { return }
                let textRect = layout.boundingRect(forGlyphRange: clamped, in: container)
                let baseline = lineRect.minY + layout.location(forGlyphAt: clamped.location).y
                parts.append(GrammarSegment(kind: item.kind,
                                            rect: CGRect(x: textRect.minX, y: lineRect.minY,
                                                         width: textRect.width, height: lineRect.height),
                                            baseline: baseline,
                                            ascent: ascent, descent: descent,
                                            order: item.order))
            }
            // 记下这段标的一共被换行切成几段：画框时首尾开口用
            for i in parts.indices {
                parts[i].fragmentIndex = i
                parts[i].fragmentCount = parts.count
            }
            out.append(contentsOf: parts)
        }
        return out.sorted {
            $0.rect.minY == $1.rect.minY ? $0.rect.minX < $1.rect.minX : $0.rect.minY < $1.rect.minY
        }
    }

    /// 把模型返回的 text 标注解析成译文里的字符范围（不依赖排版，便于单测）
    static func resolve(text: String, marks: [GrammarMark]) -> [(kind: String, range: NSRange, order: Int)] {
        guard !text.isEmpty, !marks.isEmpty else { return [] }
        let ns = text as NSString
        // 弯引号统一成直引号后再找，长度不变，range 仍可用于原文
        let normalizedNS = text.replacingOccurrences(of: "’", with: "'") as NSString
        var resolved: [(kind: String, range: NSRange, order: Int)] = []
        // 模型按出现顺序返回标注：用游标往后找，同一个词出现两次时才能各标各的
        var cursor = 0
        for (idx, mark) in marks.enumerated() {
            guard !mark.text.isEmpty else { continue }
            let raw = mark.text
            var range = Self.locate(raw, in: ns, from: cursor)
            if range.location == NSNotFound {
                let normalizedMark = raw.replacingOccurrences(of: "’", with: "'")
                range = Self.locate(normalizedMark, in: normalizedNS, from: cursor)
            }
            if range.location == NSNotFound {
                range = Self.locate(raw, in: ns, from: cursor, options: .caseInsensitive)
            }
            if range.location == NSNotFound, mark.kind == "verb" {
                // 模型偶尔把缩写展开（will grab vs 'll grab）：退到最后一个词
                let words = raw.split(whereSeparator: { $0 == " " || $0 == "," || $0 == "." })
                if words.count > 1, let last = words.last {
                    range = Self.locate(String(last), in: ns, from: cursor)
                }
            }
            guard range.location != NSNotFound else { continue }

            var adjusted = range
            switch mark.kind {
            case "connector":
                // 只允许真正的引导词；整段从句裁成开头那个词
                guard let len = Self.connectorPrefixLength(raw) else { continue }
                adjusted.length = min(adjusted.length, len)
            case "preposition":
                // 必须以介词开头（排除 me、last year 这类误标）
                guard Self.isPrepositionalPhrase(raw) else { continue }
                // want to work 里的 to work 是不定式，不是介词短语
                guard !Self.isToInfinitive(raw, in: ns, at: range) else { continue }
            case "verb":
                // 去掉模型偶尔带上的主语代词（I am sitting → am sitting）
                if let prefix = Self.subjectPrefixLength(raw), prefix < adjusted.length {
                    adjusted.location += prefix
                    adjusted.length -= prefix
                }
                // 模型只给了缩写后缀（'s / 'm / 're）时，把前面的词一起圈上，
                // 画出来是 it's 而不是一个孤零零的 's
                if Self.isContractionSuffix(ns.substring(with: adjusted)) {
                    adjusted = Self.expandToPreviousWord(adjusted, in: ns)
                }
            default:
                break
            }
            guard adjusted.length > 0 else { continue }
            resolved.append((mark.kind, adjusted, idx))
            // 只有落在游标之后的命中才推进游标，乱序返回的标注不会把游标带到结尾
            if range.location >= cursor { cursor = NSMaxRange(range) }
        }

        // 同一片文字不重复标：
        // 1) 嵌套的介词短语只留最外层（on my way to work 里的 to work 不再单独标）
        // 2) 介词短语里被误判成不定式的 "to ..." 不画方框
        // 3) 嵌套的非谓语只留最外层（to stay 在 to stay and watch 里不单独画框）
        // 4) 介词短语里的 "after" 不是引导词（after dinner）
        // 5) 非谓语里的介词短语不单独画线（to go to work 里的 to work），否则框底会压着下划线
        func contains(_ outer: NSRange, _ inner: NSRange) -> Bool {
            outer.location <= inner.location && NSMaxRange(inner) <= NSMaxRange(outer)
        }
        let prepRanges = resolved.filter { $0.kind == "preposition" }.map { $0.range }
        let nonfiniteRanges = resolved.filter { $0.kind == "nonfinite" }.map { $0.range }
        let kept = resolved.filter { item in
            if item.kind == "preposition" {
                let nestedInPrep = prepRanges.contains { $0 != item.range && contains($0, item.range) }
                let nestedInNonfinite = nonfiniteRanges.contains {
                    $0.length > item.range.length && contains($0, item.range)
                }
                return !nestedInPrep && !nestedInNonfinite
            }
            if item.kind == "connector" {
                return !prepRanges.contains { $0.length > item.range.length && contains($0, item.range) }
            }
            if item.kind == "nonfinite" {
                let nested = nonfiniteRanges.contains {
                    $0.length > item.range.length && contains($0, item.range)
                }
                guard !nested else { return false }
                if ns.substring(with: item.range).hasPrefix("to ") {
                    return !prepRanges.contains { contains($0, item.range) }
                }
            }
            return true
        }
        // 同 kind 同位置的重复标注只画一次，免得手绘线条叠成双份
        var seen = Set<String>()
        return kept.filter {
            seen.insert("\($0.kind)|\($0.range.location)|\($0.range.length)").inserted
        }
    }

    /// 找标注文本：先按游标往后找（标注按出现顺序返回），找不到再从头找
    private static func locate(_ needle: String, in haystack: NSString, from start: Int,
                               options: NSString.CompareOptions = []) -> NSRange {
        if start > 0, start < haystack.length {
            let hit = haystack.range(of: needle, options: options,
                                     range: NSRange(location: start, length: haystack.length - start))
            if hit.location != NSNotFound { return hit }
        }
        return haystack.range(of: needle, options: options,
                              range: NSRange(location: 0, length: haystack.length))
    }

    // MARK: 标注校验

    /// 已知引导词/关系词（长的放前面，便于 "as soon as" 优先于 "as"）
    private static let connectorWords: [String] = [
        "even though", "as soon as", "as long as", "as far as", "as much as",
        "in order that", "provided that", "supposing that", "assuming that",
        "given that", "no matter", "rather than", "in case", "now that",
        "even if", "so that", "such that",
        "that", "which", "who", "whom", "whose", "why", "when", "where",
        "whether", "because", "if", "although", "though", "while", "whilst",
        "since", "as", "unless", "until", "till", "before", "after", "so",
        "once", "whenever", "wherever", "whereas", "whereby", "however", "than", "lest"
    ].sorted { $0.count > $1.count }

    /// 返回开头的引导词长度（UTF-16），不是引导词就返回 nil
    static func connectorPrefixLength(_ text: String) -> Int? {
        let lower = text.lowercased()
        for word in connectorWords {
            guard lower.hasPrefix(word) else { continue }
            let end = text.index(text.startIndex, offsetBy: word.count)
            if end == text.endIndex { return word.utf16.count }
            let next = text[end]
            let boundary = next == " " || next == "\n" || next == "," || next == "." ||
                           next == ";" || next == ":" || next == "!" || next == "?"
            if boundary { return word.utf16.count }
        }
        return nil
    }

    private static let singleWordPrepositions: Set<String> = [
        "in", "on", "at", "with", "by", "for", "of", "to", "from", "about",
        "after", "before", "during", "through", "throughout", "into", "over",
        "under", "between", "among", "across", "along", "around", "behind",
        "below", "beneath", "beside", "besides", "beyond", "despite", "down",
        "except", "inside", "near", "off", "onto", "outside", "past", "per",
        "since", "toward", "towards", "until", "up", "upon", "within", "without",
        "via", "opposite", "like", "plus", "than", "unlike", "including",
        "excluding", "amid", "amidst", "atop", "barring", "concerning",
        "considering", "given", "pending", "regarding", "versus", "worth",
        "notwithstanding", "unto", "minus", "following", "save"
    ]

    private static let multiWordPrepositions: [String] = [
        "because of", "due to", "thanks to", "according to", "instead of",
        "next to", "out of", "ahead of", "apart from", "as for", "as to",
        "in front of", "on top of", "in spite of", "regardless of",
        "prior to", "close to", "along with", "together with", "up to",
        "away from"
    ]

    /// 介词短语必须以介词开头；me、last year 这类不算
    static func isPrepositionalPhrase(_ text: String) -> Bool {
        let lower = text.lowercased()
        for p in multiWordPrepositions {
            if lower == p || lower.hasPrefix(p + " ") { return true }
        }
        let first = lower.split(separator: " ", maxSplits: 1).first.map(String.init) ?? ""
        return singleWordPrepositions.contains(first)
    }

    /// 接 to 不定式的动词：这些词后面的 to + 动词是宾语，不是介词短语
    private static let toInfinitiveVerbs: Set<String> = [
        "want", "wants", "wanted", "need", "needs", "needed",
        "hope", "hopes", "hoped", "try", "tries", "tried",
        "plan", "plans", "planned", "decide", "decides", "decided",
        "like", "likes", "liked", "love", "loves", "loved", "hate", "hates", "hated",
        "start", "starts", "started", "begin", "begins", "began", "begun",
        "forget", "forgets", "forgot", "remember", "remembers", "remembered",
        "agree", "agrees", "agreed", "refuse", "refuses", "refused",
        "learn", "learns", "learned", "learnt", "promise", "promises", "promised",
        "ask", "asks", "asked", "tell", "tells", "told", "would", "will",
        "seem", "seems", "seemed", "appear", "appears", "appeared",
        "pretend", "pretends", "pretended", "manage", "manages", "managed",
        "offer", "offers", "offered", "choose", "chooses", "chose", "chosen",
        "expect", "expects", "expected", "have", "has", "had", "ought", "used",
        "should", "must", "can", "could", "may", "might"
    ]

    /// want to work / have to go：to 后面跟动词原形时不是介词短语。
    /// 只看 to 前面的那个词，避免去判断词性。
    static func isToInfinitive(_ phrase: String, in text: NSString, at range: NSRange) -> Bool {
        let lower = phrase.lowercased()
        guard lower == "to" || lower.hasPrefix("to ") else { return false }
        let head = text.substring(to: range.location)
        let prev = head.split(whereSeparator: {
            $0 == " " || $0 == "\n" || $0 == "\t" || $0 == "," || $0 == "." ||
            $0 == ";" || $0 == ":" || $0 == "!" || $0 == "?"
        }).last.map(String.init) ?? ""
        return toInfinitiveVerbs.contains(prev.lowercased())
    }

    /// 谓语动词前误带主语代词时，返回要去掉的长度；I'm / he's 这类缩写不剥：
    /// 缩写里代词和 be 动词粘在一起，剥掉会在折行处只剩一个孤零零的 "'s"
    static func subjectPrefixLength(_ text: String) -> Int? {
        let lower = text.lowercased()
        for pronoun in ["you", "they", "she", "he", "we", "it", "i"] {
            guard lower.hasPrefix(pronoun) else { continue }
            let idx = text.index(text.startIndex, offsetBy: pronoun.count)
            guard idx < text.endIndex, text[idx] == " " else { continue }
            let rest = text[text.index(after: idx)...]
            guard !rest.isEmpty else { return nil }
            return text.utf16.count - rest.utf16.count
        }
        return nil
    }

    private static let contractionSuffixes: Set<String> = [
        "'s", "'m", "'re", "'ll", "'ve", "'d",
        "’s", "’m", "’re", "’ll", "’ve", "’d"
    ]

    /// 整个标注就是 's / 'm / 're 这类缩写后缀
    static func isContractionSuffix(_ text: String) -> Bool {
        contractionSuffixes.contains(text.lowercased())
    }

    /// 把 "'s" 扩到前一个词：it's / he's
    static func expandToPreviousWord(_ range: NSRange, in text: NSString) -> NSRange {
        var i = range.location
        while i > 0 {
            guard let scalar = UnicodeScalar(text.character(at: i - 1)),
                  CharacterSet.whitespacesAndNewlines.contains(scalar) else { break }
            i -= 1
        }
        var start = i
        while start > 0 {
            guard let scalar = UnicodeScalar(text.character(at: start - 1)) else { break }
            if CharacterSet.whitespacesAndNewlines.contains(scalar) ||
                CharacterSet.punctuationCharacters.contains(scalar) {
                break
            }
            start -= 1
        }
        guard start < range.location else { return range }
        return NSRange(location: start, length: NSMaxRange(range) - start)
    }
}
