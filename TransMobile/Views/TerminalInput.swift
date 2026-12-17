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

/// 方块光标：用独立子视图绘制（系统光标设为透明），彻底避免系统在组字等路径画的细线
final class BlockCursorTextView: NSTextView {
    var blockCursorColor: NSColor = NSColor(srgbRed: 0x66 / 255.0, green: 0xFF / 255.0, blue: 0x88 / 255.0, alpha: 1)

    private let cursorView = NSImageView()      // 星形（文本末尾使用）
    private let cursorBar = NSView()            // 红色细线（文本中间使用）
    private var blinkTimer: Timer?
    private var cursorOn = true

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            stopBlinking()
            return
        }
        setupCursor()
        startBlinking()
        updateCursorFrame()
    }

    private func setupCursor() {
        wantsLayer = true
        if cursorView.superview == nil {
            let config = NSImage.SymbolConfiguration(pointSize: 0, weight: .regular)
            _ = config
            cursorView.image = NSImage(named: "cursor_icon")
            cursorView.imageScaling = .scaleAxesIndependently
            cursorView.contentTintColor = blockCursorColor.withAlphaComponent(1)
            cursorView.alphaValue = 1
            addSubview(cursorView)

            cursorBar.wantsLayer = true
            cursorBar.layer?.backgroundColor = NSColor(srgbRed: 1.0,
                                                       green: 0x2B / 255.0,
                                                       blue: 0x2B / 255.0,
                                                       alpha: 1).cgColor
            addSubview(cursorBar)
        }
        // 系统光标透明：任何路径都不再画线
        insertionPointColor = .clear
    }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            resetBlink()
        }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        stopBlinking()
        cursorView.isHidden = true
        cursorBar.isHidden = true
        return super.resignFirstResponder()
    }

    /// 刚输入完：光标立刻亮起并重新计时
    func resetBlink() {
        cursorOn = true
        updateCursorFrame()
        startBlinking()
    }

    /// 选中变化（点击、方向键、输入法组字）时更新方块位置
    func selectionChanged() {
        cursorOn = true
        cursorView.isHidden = false
        updateCursorFrame()
    }

    /// 计算插入点在视图内的位置，摆放方块（按排版结果定位，随字数/换行移动）
    func updateCursorFrame() {
        guard let layout = layoutManager, let container = textContainer else { return }
        layout.ensureLayout(for: container)

        let nsLen = (string as NSString).length
        let caret = min(selectedRange().location, nsLen)
        let width = charWidth()
        let f = font ?? .monospacedSystemFont(ofSize: 18, weight: .regular)
        let inset = textContainerInset

        var rect: NSRect
        if nsLen == 0 || layout.numberOfGlyphs == 0 {
            let lineH = f.ascender - f.descender + f.leading
            rect = NSRect(x: inset.width, y: inset.height, width: width, height: lineH)
        } else if caret < nsLen {
            // 插入点处有字符：贴着它的左边（行首/行中都正确）
            let gi = layout.glyphIndexForCharacter(at: caret)
            let gr = layout.boundingRect(forGlyphRange: NSRange(location: gi, length: 1), in: container)
            let lr = layout.lineFragmentRect(forGlyphAt: gi, effectiveRange: nil)
            rect = NSRect(x: gr.minX + inset.width, y: lr.minY + inset.height,
                          width: width, height: lr.height)
        } else {
            // 文本末尾：贴在最后一个字符右边
            let last = nsLen - 1
            let lastChar = (string as NSString).substring(with: NSRange(location: last, length: 1))
            if lastChar == "\n" {
                // 末尾是换行：放在最后的空行上
                let extra = layout.extraLineFragmentRect
                if !extra.isEmpty {
                    rect = NSRect(x: extra.minX + inset.width, y: extra.minY + inset.height,
                                  width: width, height: extra.height)
                } else {
                    let gi = layout.glyphIndexForCharacter(at: last)
                    let lr = layout.lineFragmentRect(forGlyphAt: gi, effectiveRange: nil)
                    rect = NSRect(x: lr.minX + inset.width, y: lr.maxY + inset.height,
                                  width: width, height: lr.height)
                }
            } else {
                let gi = layout.glyphIndexForCharacter(at: last)
                let gr = layout.boundingRect(forGlyphRange: NSRange(location: gi, length: 1), in: container)
                let lr = layout.lineFragmentRect(forGlyphAt: gi, effectiveRange: nil)
                rect = NSRect(x: gr.maxX + inset.width, y: lr.minY + inset.height,
                              width: width, height: lr.height)
            }
        }
        let atEnd = (caret >= nsLen)
        if atEnd {
            // 文本末尾：星形图标（不与文字重叠）
            let side = max(rect.height * 0.82, 10)
            cursorView.frame = NSRect(x: rect.minX + 5,
                                      y: rect.midY - side / 2,
                                      width: side, height: side)
            cursorView.isHidden = !cursorOn
            cursorBar.isHidden = true
        } else {
            // 文本中间：红色细线，精确落在两个字之间
            cursorBar.frame = NSRect(x: rect.minX - 1,
                                     y: rect.minY,
                                     width: 2,
                                     height: rect.height)
            cursorBar.isHidden = !cursorOn
            cursorView.isHidden = true
        }
    }

    private func charWidth() -> CGFloat {
        let f = font ?? .monospacedSystemFont(ofSize: 18, weight: .regular)
        return ("M" as NSString).size(withAttributes: [.font: f]).width
    }

    private func startBlinking() {
        blinkTimer?.invalidate()
        blinkTimer = Timer.scheduledTimer(withTimeInterval: 0.53, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.cursorOn.toggle()
            self.updateCursorFrame()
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
        textView.textContainerInset = NSSize(width: 0, height: 6)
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
        paragraph.lineSpacing = 6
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
        if !textView.hasMarkedText(), textView.string != text {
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
            textView.resetBlink()
            // 输入法组字/选词中不把半成品送去翻译
            guard !textView.hasMarkedText() else { return }
            binding.wrappedValue = textView.string
            recalculateHeight(textView, binding: heightBinding, minH: 34, maxH: 260)
        }

        /// 点击、方向键、输入法组字时更新方块光标位置
        func textViewDidChangeSelection(_ notification: Notification) {
            guard let textView = notification.object as? BlockCursorTextView else { return }
            textView.selectionChanged()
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

#if os(iOS)

/// 布局变化时回调，用来更新光标位置
final class CursorTextView: UITextView {
    var onLayout: (() -> Void)?
    private var didAutoFocus = false

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !didAutoFocus else { return }
        didAutoFocus = true
        // 进 App 直接聚焦：键盘弹出、星形光标立刻开始闪
        DispatchQueue.main.async { [weak self] in
            self?.becomeFirstResponder()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        textContainer.widthTracksTextView = true
        onLayout?()
    }
}

/// iOS 版终端输入框：UITextView + 隐藏系统光标 + 自绘光标
/// 高度交给 SwiftUI 的 sizeThatFits 计算（自动换行 + 自动长高）
struct TerminalTextInput: UIViewRepresentable {
    @Binding var text: String
    var fontSize: CGFloat = 26

    private let minHeight: CGFloat = 34

    func makeUIView(context: Context) -> CursorTextView {
        let tv = CursorTextView()
        tv.delegate = context.coordinator
        tv.backgroundColor = .clear
        tv.textColor = .white
        tv.tintColor = .clear             // 系统光标隐藏，改由自绘
        tv.font = UIFont(name: PixelFont.postScriptName, size: fontSize)
            ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        tv.textContainerInset = UIEdgeInsets(top: 6, left: 0, bottom: 6, right: 0)
        tv.textContainer.lineFragmentPadding = 0
        tv.textContainer.widthTracksTextView = true
        tv.textContainer.heightTracksTextView = false
        tv.textContainer.size = CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude)
        tv.isScrollEnabled = false
        tv.autocorrectionType = .no
        tv.autocapitalizationType = .none
        tv.spellCheckingType = .no
        // 不要用内容宽度去撑大父视图
        tv.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        tv.setContentHuggingPriority(.defaultLow, for: .horizontal)
        tv.text = text
        tv.onLayout = { [weak tv] in
            guard let tv else { return }
            context.coordinator.updateCursor(tv)
        }
        context.coordinator.attach(to: tv, fontSize: fontSize)
        return tv
    }

    func updateUIView(_ tv: CursorTextView, context: Context) {
        // 输入法组字中（拼音带下划线）不要用旧 binding 覆盖正在拼的内容
        if tv.markedTextRange == nil, tv.text != text {
            tv.text = text
            context.coordinator.resetBlink()
        }
        if tv.font?.pointSize != fontSize {
            tv.font = UIFont(name: PixelFont.postScriptName, size: fontSize)
                ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            context.coordinator.updateCursor(tv)
        }
    }

    /// 关键：由 SwiftUI 按可用宽度测量高度 → 自动换行 + 一直长高（不内部滚动）
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: CursorTextView, context: Context) -> CGSize? {
        guard let width = proposal.width, width > 0 else { return nil }
        let fitting = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(fitting.height, minHeight))
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        private var textBinding: Binding<String>
        private let starView = UIImageView()
        private let lineView = UIView()
        private weak var textView: CursorTextView?
        private var blinkTimer: Timer?
        private var cursorOn = true
        private var fontSize: CGFloat = 26

        private let green = UIColor(red: 0x66 / 255.0, green: 0xFF / 255.0, blue: 0x88 / 255.0, alpha: 1)
        private let red = UIColor(red: 1.0, green: 0x2B / 255.0, blue: 0x2B / 255.0, alpha: 1)

        init(text: Binding<String>) {
            self.textBinding = text
        }

        func attach(to tv: CursorTextView, fontSize: CGFloat) {
            self.textView = tv
            self.fontSize = fontSize

            starView.image = UIImage(named: "cursor_icon")?.withRenderingMode(.alwaysTemplate)
            starView.tintColor = green
            starView.contentMode = .scaleAspectFit
            starView.isUserInteractionEnabled = false
            tv.addSubview(starView)

            lineView.backgroundColor = red
            lineView.isUserInteractionEnabled = false
            tv.addSubview(lineView)

            startBlinking()
            DispatchQueue.main.async { self.updateCursor(tv) }
        }

        func textViewDidChange(_ tv: UITextView) {
            resetBlink()
            // 拼音组字/选词完成前不把半成品送去翻译；提交后系统会再回调一次
            guard tv.markedTextRange == nil else { return }
            textBinding.wrappedValue = tv.text
        }

        func textViewDidChangeSelection(_ tv: UITextView) {
            resetBlink()
        }

        func textViewDidBeginEditing(_ tv: UITextView) {
            resetBlink()
        }

        func textViewDidEndEditing(_ tv: UITextView) {
            updateCursor(tv)
        }


        func resetBlink() {
            cursorOn = true
            if let tv = textView { updateCursor(tv) }
            startBlinking()
        }

        private func startBlinking() {
            blinkTimer?.invalidate()
            blinkTimer = Timer.scheduledTimer(withTimeInterval: 0.53, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.cursorOn.toggle()
                if let tv = self.textView { self.updateCursor(tv) }
            }
        }

        private func stopBlinking() {
            blinkTimer?.invalidate()
            blinkTimer = nil
        }

        deinit {
            blinkTimer?.invalidate()
        }

        /// 末尾用星形图标，文本中间用红色细线；失去焦点时隐藏
        func updateCursor(_ tv: UITextView) {
            guard tv.isFirstResponder else {
                starView.isHidden = true
                lineView.isHidden = true
                return
            }
            guard let range = tv.selectedTextRange else { return }
            let caret = tv.caretRect(for: range.start)
            let nsLen = (tv.text as NSString).length
            let atEnd = (tv.selectedRange.location >= nsLen)

            let font = tv.font ?? .monospacedSystemFont(ofSize: fontSize, weight: .regular)
            let charW = ("M" as NSString).size(withAttributes: [.font: font]).width

            var rect = caret
            if rect.height <= 0 || rect.height.isInfinite || rect.minY.isNaN {
                let lineH = font.ascender - font.descender + font.leading
                rect = CGRect(x: 0, y: 0, width: charW, height: lineH)
            }

            if atEnd {
                let side = max(rect.height * 0.82, 10)
                starView.frame = CGRect(x: rect.minX + 5,
                                        y: rect.midY - side / 2,
                                        width: side, height: side)
                starView.isHidden = !cursorOn
                lineView.isHidden = true
            } else {
                lineView.frame = CGRect(x: rect.minX - 1,
                                        y: rect.minY,
                                        width: 2,
                                        height: rect.height)
                lineView.isHidden = !cursorOn
                starView.isHidden = true
            }
        }
    }
}

#endif
