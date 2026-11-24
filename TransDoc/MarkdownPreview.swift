import SwiftUI

// MARK: - 渲染风格（屏幕黑底 / 导出的白底文档）

enum PreviewStyle {
    case screen
    case paper

    var text: Color { self == .screen ? .white : Color(hex: 0x1A1A1A) }
    var bold: Color { self == .screen ? .sgGreen : Color(hex: 0x1B8A3A) }
    var italic: Color { self == .screen ? Color(hex: 0x9BB0D8) : Color(hex: 0x4A5B8C) }
    var code: Color { self == .screen ? .pxCyan : Color(hex: 0x1E7FE0) }
    var codeBackground: Color { self == .screen ? Color.white.opacity(0.08) : Color.black.opacity(0.07) }
    var codeBlockBackground: Color { self == .screen ? Color.white.opacity(0.05) : Color.black.opacity(0.05) }
    var codeBlockText: Color { self == .screen ? .sgGreen : Color(hex: 0x1B8A3A) }
    var quoteBar: Color { self == .screen ? Color.sgGreen.opacity(0.5) : Color(hex: 0x1B8A3A).opacity(0.55) }
    var quoteText: Color { self == .screen ? Color(hex: 0x9BB0D8) : Color(hex: 0x3A4A6B) }
    var divider: Color { self == .screen ? Color.white.opacity(0.18) : Color.black.opacity(0.16) }
    var marker: Color { self == .screen ? .sgGreen : Color(hex: 0x1B8A3A) }
    var label: Color { self == .screen ? .pxInk2 : Color(hex: 0x6B7280) }
}

// MARK: - 行内 Markdown 渲染
// 支持 **粗体**、*斜体*、`代码`、[链接](url)
// 点阵字体只有一个字重，所以用颜色区分语义

enum InlineMarkdown {
    struct Segment {
        var text: String
        var style: Style
    }

    enum Style {
        case normal
        case bold
        case italic
        case code
        case link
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

            // 行内代码
            if rest.hasPrefix("`"), let end = rest.dropFirst().firstIndex(of: "`") {
                flush()
                let code = String(rest[rest.index(after: rest.startIndex)..<end])
                segments.append(Segment(text: code, style: .code))
                i = source.index(after: end)
                continue
            }

            // 粗体
            if rest.hasPrefix("**"), let end = rest.dropFirst(2).range(of: "**") {
                flush()
                let text = String(rest[rest.index(rest.startIndex, offsetBy: 2)..<end.lowerBound])
                segments.append(Segment(text: text, style: .bold))
                i = end.upperBound
                continue
            }

            // 斜体
            if rest.hasPrefix("*"), let end = rest.dropFirst().firstIndex(of: "*"), !rest.hasPrefix("**") {
                flush()
                let text = String(rest[rest.index(after: rest.startIndex)..<end])
                segments.append(Segment(text: text, style: .italic))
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
            case .italic:
                piece.foregroundColor = style.italic
            case .code:
                piece.foregroundColor = style.code
                piece.backgroundColor = style.codeBackground
            case .link:
                piece.foregroundColor = style.code
                piece.underlineStyle = .single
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
        let text = translator.translation(for: block)

        switch block.kind {
        case .heading(let level):
            Text(InlineMarkdown.attributed(text, size: headingSize(level), style: style))
                .lineSpacing(8)
                .crtText(enabled: style == .screen)
                .padding(.top, level == 1 ? 22 : 18)
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, alignment: .leading)

        case .paragraph:
            Text(InlineMarkdown.attributed(text, size: 20, style: style))
                .lineSpacing(10)
                .crtText(enabled: style == .screen)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)

        case .listItem:
            HStack(alignment: .top, spacing: 8) {
                Text(block.marker.trimmingCharacters(in: .whitespaces))
                    .font(PixelFont.font(20))
                    .foregroundColor(style.marker)
                Text(InlineMarkdown.attributed(text, size: 20, style: style))
                    .lineSpacing(8)
                    .crtText(enabled: style == .screen)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .padding(.leading, CGFloat(block.indent) * 20)
            .padding(.vertical, 4)

        case .quote(let level):
            HStack(alignment: .top, spacing: 12) {
                Rectangle()
                    .fill(style.quoteBar)
                    .frame(width: 2)
                Text(InlineMarkdown.attributed(text, size: 20, style: style, color: style.quoteText))
                    .lineSpacing(8)
                    .crtText(enabled: style == .screen)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .padding(.leading, CGFloat(level - 1) * 16)
            .padding(.vertical, 6)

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

        case .divider:
            Rectangle()
                .fill(style.divider)
                .frame(height: 1)
                .padding(.vertical, 14)
        }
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
