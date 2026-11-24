import Foundation

// MARK: - Markdown 块

struct MDBlock: Identifiable, Equatable {
    enum Kind: Equatable {
        case heading(level: Int)
        case paragraph
        case listItem
        case taskItem(checked: Bool)
        case quote(level: Int)
        case code(lang: String)
        case mathBlock            // 块级公式，原样显示
        case divider
        case table                // 表格，content 为原始多行文本
    }

    let id: Int
    let kind: Kind
    let indent: Int
    let marker: String
    let content: String

    /// 代码块、分割线、公式不翻译
    var isTranslatable: Bool {
        switch kind {
        case .code, .divider, .mathBlock: return false
        default: return !content.trimmingCharacters(in: .whitespaces).isEmpty
        }
    }
}

// MARK: - 表格数据

struct MDTable {
    var header: [String]
    var aligns: [Alignment]
    var rows: [[String]]

    enum Alignment { case leading, center, trailing }

    /// 从原始多行表格文本解析
    static func parse(_ raw: String) -> MDTable? {
        let lines = raw.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard lines.count >= 2 else { return nil }

        func cells(_ line: String) -> [String] {
            var s = line.trimmingCharacters(in: .whitespaces)
            if s.hasPrefix("|") { s.removeFirst() }
            if s.hasSuffix("|") { s.removeLast() }
            return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        }

        let header = cells(lines[0])
        let separator = cells(lines[1])
        guard separator.allSatisfy({ cell in
            let c = cell.replacingOccurrences(of: " ", with: "")
            return !c.isEmpty && c.allSatisfy { $0 == "-" || $0 == ":" }
        }) else { return nil }

        let aligns: [MDTable.Alignment] = separator.map { cell in
            let hasLeft = cell.hasPrefix(":")
            let hasRight = cell.hasSuffix(":")
            if hasLeft && hasRight { return .center }
            if hasRight { return .trailing }
            return .leading
        }

        let rows = lines.dropFirst(2).map { cells($0) }
        return MDTable(header: header, aligns: aligns, rows: rows)
    }
}

// MARK: - 解析器

enum MarkdownParser {
    static func parse(_ text: String) -> [MDBlock] {
        var blocks: [MDBlock] = []
        var id = 0
        var inCode = false
        var codeLang = ""
        var codeBuffer: [String] = []
        var paragraphBuffer: [String] = []
        var tableBuffer: [String] = []
        var inMath = false

        func flushParagraph() {
            guard !paragraphBuffer.isEmpty else { return }
            blocks.append(MDBlock(id: id, kind: .paragraph, indent: 0, marker: "",
                                  content: paragraphBuffer.joined(separator: " ")))
            id += 1
            paragraphBuffer.removeAll()
        }

        func flushCode() {
            blocks.append(MDBlock(id: id, kind: .code(lang: codeLang), indent: 0, marker: "",
                                  content: codeBuffer.joined(separator: "\n")))
            id += 1
            codeBuffer.removeAll()
            codeLang = ""
        }

        func flushTable() {
            guard !tableBuffer.isEmpty else { return }
            let raw = tableBuffer.joined(separator: "\n")
            // 是合法表格才当表格，否则退回段落
            if MDTable.parse(raw) != nil {
                blocks.append(MDBlock(id: id, kind: .table, indent: 0, marker: "", content: raw))
            } else {
                blocks.append(MDBlock(id: id, kind: .paragraph, indent: 0, marker: "",
                                      content: tableBuffer.joined(separator: " ")))
            }
            id += 1
            tableBuffer.removeAll()
        }

        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            // 代码块围栏
            if !inMath && trimmed.hasPrefix("```") {
                flushParagraph(); flushTable()
                if inCode {
                    flushCode(); inCode = false
                } else {
                    inCode = true
                    codeLang = String(trimmed.dropFirst(3))
                }
                continue
            }
            if inCode {
                codeBuffer.append(line)
                continue
            }

            // 块级公式 $$
            if trimmed.hasPrefix("$$") {
                flushParagraph(); flushTable()
                if inMath {
                    // 收集内容（去掉首尾 $$）
                    let body = trimmed.replacingOccurrences(of: "$$", with: "")
                    if !body.isEmpty { codeBuffer.append(body) }
                    blocks.append(MDBlock(id: id, kind: .mathBlock, indent: 0, marker: "",
                                          content: codeBuffer.joined(separator: "\n")))
                    id += 1
                    codeBuffer.removeAll()
                    inMath = false
                } else {
                    let body = String(trimmed.dropFirst(2))
                    if body.hasSuffix("$$") && body.count > 2 {
                        // 单行 $$...$$
                        blocks.append(MDBlock(id: id, kind: .mathBlock, indent: 0, marker: "",
                                              content: String(body.dropLast(2)).trimmingCharacters(in: .whitespaces)))
                        id += 1
                    } else {
                        inMath = true
                        if !body.isEmpty { codeBuffer.append(body) }
                    }
                }
                continue
            }
            if inMath {
                codeBuffer.append(line)
                continue
            }

            // 空行
            if trimmed.isEmpty {
                flushParagraph(); flushTable()
                continue
            }

            // 表格行：以 | 开头（或含 | 且下一行是分隔行）
            if trimmed.hasPrefix("|") {
                flushParagraph()
                tableBuffer.append(trimmed)
                continue
            } else if !tableBuffer.isEmpty {
                flushTable()
            }

            let indent = line.prefix(while: { $0 == " " || $0 == "\t" }).count / 2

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

            // 任务清单 - [x] / - [ ]
            if let task = parseTaskItem(trimmed) {
                flushParagraph()
                blocks.append(MDBlock(id: id, kind: .taskItem(checked: task.checked), indent: indent,
                                      marker: task.checked ? "- [x] " : "- [ ] ", content: task.text))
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

            paragraphBuffer.append(trimmed)
        }

        if inCode { flushCode() }
        if inMath { flushCode() }
        flushTable()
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

    private static func parseTaskItem(_ line: String) -> (checked: Bool, text: String)? {
        for (prefix, checked) in [("- [x] ", true), ("- [X] ", true), ("- [ ] ", false),
                                  ("* [x] ", true), ("* [ ] ", false)] where line.hasPrefix(prefix) {
            return (checked, String(line.dropFirst(prefix.count)))
        }
        return nil
    }

    private static func parseListItem(_ line: String) -> (marker: String, text: String)? {
        for bullet in ["- ", "* ", "+ "] where line.hasPrefix(bullet) {
            return (bullet, String(line.dropFirst(bullet.count)))
        }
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
