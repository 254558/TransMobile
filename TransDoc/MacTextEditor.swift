import SwiftUI
import AppKit

/// macOS Markdown 编辑区：NSTextView 包装
/// （SwiftUI 的 TextEditor 在 macOS 上无法隐藏滚动条，这里直接关掉 NSScrollView 的 scroller）
struct MacTextEditor: NSViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat = 18

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        let textView = NSTextView()
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.font = Self.font(size: fontSize)
        textView.textColor = .white
        textView.insertionPointColor = NSColor(srgbRed: 0x66 / 255.0, green: 0xFF / 255.0, blue: 0x88 / 255.0, alpha: 1)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [
            .font: Self.font(size: fontSize),
            .foregroundColor: NSColor.white,
            .paragraphStyle: paragraph
        ]

        textView.string = text
        textView.delegate = context.coordinator
        scrollView.documentView = textView

        // 启动即聚焦
        DispatchQueue.main.async {
            textView.window?.makeFirstResponder(textView)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? NSTextView else { return }
        if textView.string != text {
            let selected = textView.selectedRange()
            textView.string = text
            // 尽量保持光标位置
            let safeLocation = min(selected.location, (text as NSString).length)
            textView.setSelectedRange(NSRange(location: safeLocation, length: 0))
        }
        if textView.font?.pointSize != fontSize {
            textView.font = Self.font(size: fontSize)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    private static func font(size: CGFloat) -> NSFont {
        NSFont(name: PixelFont.postScriptName, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
        }
    }
}
