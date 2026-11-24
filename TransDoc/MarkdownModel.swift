import Foundation

// MARK: - Markdown 块

struct MDBlock: Identifiable, Equatable {
    enum Kind: Equatable {
        case heading(level: Int)
        case paragraph
        case listItem
        case quote(level: Int)
        case code(lang: String)
        case divider
    }

    let id: Int              // 块序号（解析后稳定，用于视图 diff）
    let kind: Kind
    let indent: Int          // 列表/引用缩进层级
    let marker: String       // 原始标记，如 "## "、"- "、"1. "（翻译时原样保留）
    let content: String      // 待翻译的正文（代码块原样）

    /// 代码块和分割线不翻译
    var isTranslatable: Bool {
        switch kind {
        case .code, .divider: return false
        default: return !content.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }
}

// MARK: - 解析器

enum MarkdownParser {
    /// 按行扫描，切成块（空行只做分隔，不产生块）
    static func parse(_ text: String) -> [MDBlock] {
        var blocks: [MDBlock] = []
        var id = 0
        var inCode = false
        var codeLang = ""
        var codeBuffer: [String] = []
        var paragraphBuffer: [String] = []

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            let joined = paragraphBuffer.joined(separator: " ")
            blocks.append(MDBlock(id: id, kind: .paragraph, indent: 0, marker: "", content: joined))
            id += 1
            paragraphBuffer.removeAll()
        }

        func flushCode() {
            let code = codeBuffer.joined(separator: "\n")
            blocks.append(MDBlock(id: id, kind: .code(lang: codeLang), indent: 0, marker: "", content: code))
            id += 1
            codeBuffer.removeAll()
            codeLang = ""
        }

        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine

            // 代码块围栏
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if inCode {
                    flushCode()
                    inCode = false
                } else {
                    flushParagraph()
                    inCode = true
                    codeLang = String(line.trimmingCharacters(in: .whitespaces).dropFirst(3))
                }
                continue
            }
            if inCode {
                codeBuffer.append(line)
                continue
            }

            // 空行 → 结束段落
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                flushParagraph()
                continue
            }

            let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count / 2
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // 分割线
            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushParagraph()
                blocks.append(MDBlock(id: id, kind: .divider, indent: 0, marker: "", content: ""))
                id += 1
                continue
            }

            // 标题
            if let heading = parseHeading(trimmed) {
                flushParagraph()
                blocks.append(MDBlock(id: id, kind: .heading(level: heading.level), indent: 0,
                                      marker: heading.marker, content: heading.text))
                id += 1
                continue
            }

            // 引用
            if trimmed.hasPrefix(">") {
                flushParagraph()
                var level = 0
                var rest = trimmed
                while rest.hasPrefix(">") {
                    level += 1
                    rest = String(rest.dropFirst()).trimmingCharacters(in: .whitespaces)
                }
                blocks.append(MDBlock(id: id, kind: .quote(level: level), indent: level - 1,
                                      marker: String(repeating: "> ", count: level), content: rest))
                id += 1
                continue
            }

            // 列表
            if let item = parseListItem(trimmed) {
                flushParagraph()
                blocks.append(MDBlock(id: id, kind: .listItem, indent: indent,
                                      marker: item.marker, content: item.text))
                id += 1
                continue
            }

            // 普通段落行
            paragraphBuffer.append(trimmed)
        }

        if inCode { flushCode() }   // 未闭合的代码块
        flushParagraph()
        return blocks
    }

    private static func parseHeading(_ line: String) -> (level: Int, marker: String, text: String)? {
        var level = 0
        var idx = line.startIndex
        while idx < line.endIndex, line[idx] == "#" {
            level += 1
            idx = line.index(after: idx)
        }
        guard level >= 1, level <= 6, idx < line.endIndex, line[idx] == " " else { return nil }
        let text = String(line[line.index(after: idx)...])
        return (level, String(repeating: "#", count: level) + " ", text)
    }

    private static func parseListItem(_ line: String) -> (marker: String, text: String)? {
        // 无序：- * +
        for bullet in ["- ", "* ", "+ "] where line.hasPrefix(bullet) {
            return (bullet, String(line.dropFirst(bullet.count)))
        }
        // 有序：1. / 1)
        var digits = ""
        var idx = line.startIndex
        while idx < line.endIndex, line[idx].isNumber {
            digits.append(line[idx])
            idx = line.index(after: idx)
        }
        guard !digits.isEmpty, idx < line.endIndex, line[idx] == "." || line[idx] == ")" else { return nil }
        guard line.index(after: idx) < line.endIndex, line[line.index(after: idx)] == " " else { return nil }
        let marker = digits + String(line[idx]) + " "
        return (marker, String(line[line.index(idx, offsetBy: 2)...]))
    }
}
