import SwiftUI
import UniformTypeIdentifiers
import AppKit

// MARK: - 文档状态（文本 + 文件路径 + 翻译 + 导入导出）

@MainActor
final class DocStore: ObservableObject {
    @Published var text: String = ""
    @Published var fileURL: URL?
    /// false = 正常版（渲染后的中文），true = 代码模式（Markdown 源码）
    @Published var showSource: Bool = false
    let translator = DocTranslator()

    private var debounceTask: Task<Void, Never>?
    private let draftKey = "doc_draft"

    static let sample = """
    # 用最少的词说清楚一件事

    很多人学英语最大的问题不是不努力，而是**不敢开口**。其实日常交流用不到多少单词——两三千个基础词，就能覆盖大多数场景。

    ## 三条实用建议

    1. 先说最简单的版本
    2. 说错了也别回头改
    3. 每天用英文描述一件小事

    > 说不好比不说好，说错比不敢说好。

    ```swift
    let words = 2500
    print("够用了")
    ```
    """

    init() {
        if let draft = UserDefaults.standard.string(forKey: draftKey), !draft.isEmpty {
            text = draft
        } else {
            text = Self.sample
        }
        translator.update(text)

    }

    /// 文本变化：存草稿 + 防抖翻译
    func textChanged(_ newText: String) {
        UserDefaults.standard.set(newText, forKey: draftKey)
        debounceTask?.cancel()
        debounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            translator.update(newText)
        }
    }

    // MARK: - 打开 / 保存

    func open() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = Self.markdownTypes
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let content = try String(contentsOf: url, encoding: .utf8)
            text = content
            fileURL = url
            UserDefaults.standard.set(content, forKey: draftKey)
            translator.update(content)
        } catch {
            Self.alert("打开失败", error.localizedDescription)
        }
    }

    /// 保存（有路径直接写，没有走另存为）
    func save() {
        guard let url = fileURL else {
            saveAs()
            return
        }
        write(to: url)
    }

    func saveAs() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = Self.markdownTypes
        panel.nameFieldStringValue = fileURL?.lastPathComponent ?? "未命名.md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        fileURL = url
        write(to: url)
    }

    private func write(to url: URL) {
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            Self.alert("保存失败", error.localizedDescription)
        }
    }

    private static var markdownTypes: [UTType] {
        var types: [UTType] = []
        if let md = UTType(filenameExtension: "md") { types.append(md) }
        if let markdown = UTType(filenameExtension: "markdown") { types.append(markdown) }
        types.append(.plainText)
        return types
    }

    // MARK: - 提示

    private static func alert(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.runModal()
    }
}
