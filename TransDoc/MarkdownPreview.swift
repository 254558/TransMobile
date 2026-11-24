import SwiftUI

// MARK: - 渲染风格（屏幕黑底 / 导出的白底文档）

enum PreviewStyle {
    case screen
    case paper
    /// PDF 导出：黑底 + 更强的 CRT（辉光/色差/扫描线放大，缩小查看也看得出）
    case screenPDF

    var isDark: Bool { self != .paper }

    var crtGlowRadius: CGFloat { self == .screenPDF ? 2.6 : 1.2 }
    var crtGlowOpacity: Double { self == .screenPDF ? 0.55 : 0.25 }
    var crtShift: CGFloat { self == .screenPDF ? 1.2 : 0.5 }

    var text: Color { isDark ? .white : Color(hex: 0x1A1A1A) }
    var bold: Color { isDark ? .sgGreen : Color(hex: 0x1B8A3A) }
    var italic: Color { isDark ? Color(hex: 0x9BB0D8) : Color(hex: 0x4A5B8C) }
    var code: Color { isDark ? .pxCyan : Color(hex: 0x1E7FE0) }
    var codeBackground: Color { isDark ? Color.white.opacity(0.08) : Color.black.opacity(0.07) }
    var codeBlockBackground: Color { isDark ? Color.white.opacity(0.05) : Color.black.opacity(0.05) }
    var codeBlockText: Color { isDark ? .sgGreen : Color(hex: 0x1B8A3A) }
    var quoteBar: Color { isDark ? Color.sgGreen.opacity(0.5) : Color(hex: 0x1B8A3A).opacity(0.55) }
    var quoteText: Color { isDark ? Color(hex: 0x9BB0D8) : Color(hex: 0x3A4A6B) }
    var divider: Color { isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.16) }
    var marker: Color { isDark ? .sgGreen : Color(hex: 0x1B8A3A) }
    var label: Color { isDark ? .pxInk2 : Color(hex: 0x6B7280) }
    var dim: Color { isDark ? Color(hex: 0x7A7F8C) : Color(hex: 0x9CA3AF) }
    var tableBorder: Color { isDark ? Color.white.opacity(0.16) : Color.black.opacity(0.14) }
    var tableHeaderBg: Color { isDark ? Color.white.opacity(0.06) : Color.black.opacity(0.05) }
}

// MARK: - 行内 Markdown 渲染
// 支持 ***粗斜体***、**粗体**、*斜体*、~~删除线~~、`代码`、[链接](url)、![图片](url)、$公式$

enum InlineMarkdown {
    struct Segment {
        var text: String
        var style: Style
    }

    enum Style {
        case normal, bold, italic, boldItalic, strikethrough, code, link, image, math
    }

    static func parse(_ source: String) -> [Segment] {
        var segments: [Segment] = []
        var buffer = ""
        var i = source.startIndex

        func flush(_ style: Style = .normal) {
            guard !buffer.isEmpty else { return }
            segments.append(Segment(text: buffer, style: style))
            buffer = ""
        }

        while i < source.endIndex {
            let rest = source[i...]

            // 图片 ![alt](url)
            if rest.hasPrefix("!["), let close = rest.firstIndex(of: "]"),
               rest.index(after: close) < rest.endIndex,
               rest[rest.index(after: close)] == "(",
               let paren = rest[rest.index(after: close)...].firstIndex(of: ")") {
                flush()
                let alt = String(rest[rest.index(rest.startIndex, offsetBy: 2)..<close])
                segments.append(Segment(text: "🖼 " + (alt.isEmpty ? "图片" : alt), style: .image))
                i = source.index(after: paren)
                continue
            }

            // 粗斜体 ***x***
            if rest.hasPrefix("***"), let end = rest.dropFirst(3).range(of: "***") {
                flush()
                let text = String(rest[rest.index(rest.startIndex, offsetBy: 3)..<end.lowerBound])
                segments.append(Segment(text: text, style: .boldItalic))
                i = end.upperBound
                continue
            }

            // 删除线 ~~x~~
            if rest.hasPrefix("~~"), let end = rest.dropFirst(2).range(of: "~~") {
                flush()
                let text = String(rest[rest.index(rest.startIndex, offsetBy: 2)..<end.lowerBound])
                segments.append(Segment(text: text, style: .strikethrough))
                i = end.upperBound
                continue
            }

            // 行内代码
            if rest.hasPrefix("`"), let end = rest.dropFirst().firstIndex(of: "`") {
                flush()
                let code = String(rest[rest.index(after: rest.startIndex)..<end])
                segments.append(Segment(text: code, style: .code))
                i = source.index(after: end)
                continue
            }

            // 粗体 **x**
            if rest.hasPrefix("**"), let end = rest.dropFirst(2).range(of: "**") {
                flush()
                let text = String(rest[rest.index(rest.startIndex, offsetBy: 2)..<end.lowerBound])
                segments.append(Segment(text: text, style: .bold))
                i = end.upperBound
                continue
            }

            // 斜体 *x*
            if rest.hasPrefix("*"), let end = rest.dropFirst().firstIndex(of: "*"), !rest.hasPrefix("**") {
                flush()
                let text = String(rest[rest.index(after: rest.startIndex)..<end])
                segments.append(Segment(text: text, style: .italic))
                i = source.index(after: end)
                continue
            }

            // 行内公式 $x$
            if rest.hasPrefix("$"), let end = rest.dropFirst().firstIndex(of: "$") {
                flush()
                let math = String(rest[rest.index(after: rest.startIndex)..<end])
                segments.append(Segment(text: math, style: .math))
                i = source.index(after: end)
                continue
            }

            // 链接 [text](url)
            if rest.hasPrefix("["), let close = rest.firstIndex(of: "]"),
               rest.index(after: close) < rest.endIndex,
               rest[rest.index(after: close)] == "(",
               let paren = rest[rest.index(after: close)...].firstIndex(of: ")") {
                flush()
                let text = String(rest[rest.index(after: rest.startIndex)..<close])
                segments.append(Segment(text: text, style: .link))
                i = source.index(after: paren)
                continue
            }

            buffer.append(source[i])
            i = source.index(after: i)
        }
        flush()
        return segments
    }

    static func attributed(_ source: String, size: CGFloat,
                           style: PreviewStyle, color: Color? = nil) -> AttributedString {
        var out = AttributedString()
        for segment in parse(source) {
            var piece = AttributedString(segment.text)
            piece.font = PixelFont.font(size)
            switch segment.style {
            case .normal:
                piece.foregroundColor = color ?? style.text
            case .bold:
                piece.foregroundColor = style.bold
            case .boldItalic:
                piece.foregroundColor = style.bold
                piece.underlineStyle = .single
            case .italic:
                piece.foregroundColor = style.italic
            case .strikethrough:
                piece.foregroundColor = style.dim
                piece.strikethroughStyle = .single
            case .code:
                piece.foregroundColor = style.code
                piece.backgroundColor = style.codeBackground
            case .link:
                piece.foregroundColor = style.code
                piece.underlineStyle = .single
            case .image:
                piece.foregroundColor = style.label
            case .math:
                piece.foregroundColor = style.codeBlockText
                piece.backgroundColor = style.codeBackground
            }
            out += piece
        }
        return out
    }
}

// MARK: - 译文渲染（Markdown → SwiftUI）

struct MarkdownPreview: View {
    let blocks: [MDBlock]
    @ObservedObject var translator: DocTranslator
    var style: PreviewStyle = .screen
    /// false 时显示原文（不取译文），用于上半区的「正常版」渲染
    var useTranslation: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(blocks) { block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func blockView(_ block: MDBlock) -> some View {
        let text = useTranslation ? translator.translation(for: block) : block.content

        switch block.kind {
        case .heading(let level):
            Text(InlineMarkdown.attributed(text, size: headingSize(level), style: style))
                .lineSpacing(8)
                .crtText(enabled: style.isDark, glowRadius: style.crtGlowRadius, glowOpacity: style.crtGlowOpacity, shift: style.crtShift)
                .padding(.top, level == 1 ? 22 : 18)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)

        case .paragraph:
            Text(InlineMarkdown.attributed(text, size: 20, style: style))
                .lineSpacing(10)
                .crtText(enabled: style.isDark, glowRadius: style.crtGlowRadius, glowOpacity: style.crtGlowOpacity, shift: style.crtShift)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)

        case .listItem:
            HStack(alignment: .top, spacing: 8) {
                Text(displayMarker(block.marker))
                    .font(PixelFont.font(20))
                    .foregroundColor(style.marker)
                Text(InlineMarkdown.attributed(text, size: 20, style: style))
                    .lineSpacing(8)
                    .crtText(enabled: style.isDark, glowRadius: style.crtGlowRadius, glowOpacity: style.crtGlowOpacity, shift: style.crtShift)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .padding(.leading, CGFloat(block.indent) * 20)
            .padding(.vertical, 4)

        case .taskItem(let checked):
            HStack(alignment: .top, spacing: 8) {
                Text(checked ? "☑" : "☐")
                    .font(PixelFont.font(20))
                    .foregroundColor(checked ? style.marker : style.dim)
                Text(InlineMarkdown.attributed(text, size: 20, style: style,
                                               color: checked ? style.dim : nil))
                    .lineSpacing(8)
                    .crtText(enabled: style.isDark, glowRadius: style.crtGlowRadius, glowOpacity: style.crtGlowOpacity, shift: style.crtShift)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .padding(.leading, CGFloat(block.indent) * 20)
            .padding(.vertical, 4)

        case .quote(let level):
            // 竖线用 overlay 包住文本，避免 Rectangle 撑满父容器高度
            Text(InlineMarkdown.attributed(text, size: 20, style: style, color: style.quoteText))
                .lineSpacing(8)
                .crtText(enabled: style.isDark, glowRadius: style.crtGlowRadius, glowOpacity: style.crtGlowOpacity, shift: style.crtShift)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14)
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(style.quoteBar)
                        .frame(width: 2)
                }
                .padding(.leading, CGFloat(level - 1) * 16)
                .padding(.vertical, 6)
                .textSelection(.enabled)

        case .code(let lang):
            VStack(alignment: .leading, spacing: 0) {
                if !lang.isEmpty {
                    Text(lang.uppercased())
                        .font(PixelFont.font(14))
                        .foregroundColor(style.label)
                        .padding(.bottom, 6)
                }
                Text(block.content)
                    .font(PixelFont.font(18))
                    .foregroundColor(style.codeBlockText)
                    .lineSpacing(6)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(14)
            .background(style.codeBlockBackground)
            .padding(.vertical, 8)

        case .mathBlock:
            Text(block.content)
                .font(PixelFont.font(18))
                .foregroundColor(style.codeBlockText)
                .lineSpacing(6)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(style.codeBlockBackground)
                .padding(.vertical, 8)

        case .table:
            tableOrFallback(block, text: text)

        case .divider:
            Rectangle()
                .fill(style.divider)
                .frame(height: 1)
                .padding(.vertical, 14)
        }
    }

    // MARK: - 表格渲染

    @ViewBuilder
    private func tableOrFallback(_ block: MDBlock, text: String) -> some View {
        if let table = MDTable.parse(text) {
            tableView(table)
                .padding(.vertical, 10)
        } else {
            // 译文结构被破坏时退回纯文本
            Text(InlineMarkdown.attributed(text, size: 18, style: style))
                .lineSpacing(6)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func tableView(_ table: MDTable) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                ForEach(Array(table.header.enumerated()), id: \.offset) { index, cell in
                    tableCell(cell, index: index, aligns: table.aligns, isHeader: true)
                }
            }
            .background(style.tableHeaderBg)

            ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { index, cell in
                        tableCell(cell, index: index, aligns: table.aligns, isHeader: false)
                    }
                }
            }
        }
        .overlay(
            Rectangle()
                .strokeBorder(style.tableBorder, lineWidth: 1)
        )
    }

    private func tableCell(_ text: String, index: Int, aligns: [MDTable.Alignment], isHeader: Bool) -> some View {
        let alignment: TextAlignment = {
            guard index < aligns.count else { return .leading }
            switch aligns[index] {
            case .leading: return .leading
            case .center: return .center
            case .trailing: return .trailing
            }
        }()

        return Text(InlineMarkdown.attributed(text, size: 18, style: style,
                                              color: isHeader ? style.bold : nil))
            .lineSpacing(6)
            .multilineTextAlignment(alignment)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: frameAlignment(alignment))
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .overlay(alignment: .bottom) {
                Rectangle().fill(style.tableBorder).frame(height: 1)
            }
            .overlay(alignment: .trailing) {
                Rectangle().fill(style.tableBorder).frame(width: 1)
            }
            .textSelection(.enabled)
    }

    private func frameAlignment(_ alignment: TextAlignment) -> Alignment {
        switch alignment {
        case .leading: return .leading
        case .center: return .center
        case .trailing: return .trailing
        }
    }

    /// 无序列表标记统一显示为圆点，有序列表保留数字
    private func displayMarker(_ marker: String) -> String {
        let t = marker.trimmingCharacters(in: .whitespaces)
        if t == "*" || t == "+" || t == "-" { return "•" }
        return t
    }

    private func headingSize(_ level: Int) -> CGFloat {
        switch level {
        case 1: return 30
        case 2: return 26
        case 3: return 23
        default: return 20
        }
    }
}
