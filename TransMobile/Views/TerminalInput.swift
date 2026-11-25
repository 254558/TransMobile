import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

// MARK: - 终端风格输入框
// macOS：NSTextView 子类，自绘块状光标 + 随内容自动长高
// iOS：保留原生 TextField（系统不允许改光标形状）

#if os(macOS)

/// 方块光标：覆盖在插入点位置，终端那种实心块（自管闪烁）
final class BlockCursorTextView: NSTextView {
    var blockCursorColor: NSColor = NSColor(srgbRed: 0x66 / 255.0, green: 0xFF / 255.0, blue: 0x88 / 255.0, alpha: 1)

    private var blinkTimer: Timer?
    private var cursorOn = true
    private var lastCursorRect: NSRect = .zero

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        // 忽略系统 flag，用自管相位
        guard cursorOn else { return }
        lastCursorRect = rect
        // 宽度 = 一个字符宽（不压住后面的字），半透明让字符透出来
        let width = max(rect.width, 9)
        let blockRect = NSRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
        blockCursorColor.withAlphaComponent(0.5).setFill()
        blockRect.fill()
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok { startBlinking() }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        stopBlinking()
        return super.resignFirstResponder()
    }

    /// 刚输入完：光标立刻亮起并重新计时
    func resetBlink() {
        cursorOn = true
        startBlinking()
        setNeedsDisplay(bounds)
    }

    private func startBlinking() {
        blinkTimer?.invalidate()
        blinkTimer = Timer.scheduledTimer(withTimeInterval: 0.53, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.cursorOn.toggle()
            self.needsDisplay = true   // 整视图重绘，确保插入点跟着切换
        }
    }

    private func stopBlinking() {
        blinkTimer?.invalidate()
        blinkTimer = nil
        cursorOn = true
    }

    deinit {
        blinkTimer?.invalidate()
    }
}

struct TerminalInput: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    var fontSize: CGFloat = 26
    var textColor: NSColor = .white
    var cursorColor: NSColor = NSColor(srgbRed: 0x66 / 255.0, green: 0xFF / 255.0, blue: 0x88 / 255.0, alpha: 1)
    var minHeight: CGFloat = 34
    var maxHeight: CGFloat = 260

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = false
        scroll.hasHorizontalScroller = false
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        // 不要用内容尺寸去撑大父视图
        scroll.setContentHuggingPriority(.defaultLow, for: .horizontal)
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        scroll.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let textView = BlockCursorTextView()
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.textContainerInset = NSSize(width: 0, height: 2)
        textView.font = font(size: fontSize)
        textView.textColor = textColor
        textView.blockCursorColor = cursorColor
        textView.insertionPointColor = .clear   // 不画系统竖线，只画方块
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.lineFragmentPadding = 0
        textView.textContainer?.containerSize = NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude)

        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 4
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [
            .font: font(size: fontSize),
            .foregroundColor: textColor,
            .paragraphStyle: paragraph
        ]

        textView.string = text
        textView.delegate = context.coordinator
        scroll.documentView = textView

        DispatchQueue.main.async {
            textView.window?.makeFirstResponder(textView)
            context.coordinator.recalculateHeight(textView, binding: $height,
                                                  minH: minHeight, maxH: maxHeight)
        }
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let textView = scroll.documentView as? BlockCursorTextView else { return }
        context.coordinator.binding = $text
        if textView.string != text {
            let selected = textView.selectedRange()
            textView.string = text
            let safe = min(selected.location, (text as NSString).length)
            textView.setSelectedRange(NSRange(location: safe, length: 0))
            context.coordinator.recalculateHeight(textView, binding: $height,
                                                  minH: minHeight, maxH: maxHeight)
        }
        if textView.font?.pointSize != fontSize {
            textView.font = font(size: fontSize)
            textView.typingAttributes[.font] = font(size: fontSize)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, height: $height)
    }

    private func font(size: CGFloat) -> NSFont {
        NSFont(name: PixelFont.postScriptName, size: size) ?? .monospacedSystemFont(ofSize: size, weight: .regular)
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var binding: Binding<String>
        var heightBinding: Binding<CGFloat>

        init(text: Binding<String>, height: Binding<CGFloat>) {
            self.binding = text
            self.heightBinding = height
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? BlockCursorTextView else { return }
            binding.wrappedValue = textView.string
            textView.resetBlink()
            recalculateHeight(textView, binding: heightBinding, minH: 34, maxH: 260)
        }

        /// 按内容计算高度（自动长高）
        func recalculateHeight(_ textView: NSTextView, binding heightBinding: Binding<CGFloat>,
                               minH: CGFloat, maxH: CGFloat) {
            guard let layout = textView.layoutManager,
                  let container = textView.textContainer else { return }
            layout.ensureLayout(for: container)
            let used = layout.usedRect(for: container).height + textView.textContainerInset.height * 2
            let h = min(max(used, minH), maxH)
            DispatchQueue.main.async {
                if abs(heightBinding.wrappedValue - h) > 0.5 {
                    heightBinding.wrappedValue = h
                }
            }
        }
    }
}

#endif
