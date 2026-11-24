import SwiftUI

@main
struct TransDocApp: App {
    init() {
        PixelFont.register()
    }

    var body: some Scene {
        WindowGroup {
            DocView()
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 860, height: 940)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

// MARK: - 主界面：上写原文，下看英文版

struct DocView: View {
    @StateObject private var translator = DocTranslator()
    @State private var source = DocView.loadDraft()
    @State private var debounceTask: Task<Void, Never>?
    @FocusState private var editorFocused: Bool

    private static let draftKey = "doc_draft"

    private static let sample = """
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

    /// 恢复上次草稿（没有则用示例）
    private static func loadDraft() -> String {
        UserDefaults.standard.string(forKey: draftKey) ?? sample
    }

    private static func saveDraft(_ text: String) {
        UserDefaults.standard.set(text, forKey: draftKey)
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VStack(spacing: 0) {
                // 上：Markdown 原文编辑
                editorPane

                // 分隔条
                Rectangle()
                    .fill(Color.white.opacity(0.12))
                    .frame(height: 1)
                    .padding(.horizontal, 16)

                // 下：自动生成的英文版
                previewPane
            }

            // 老电视 CRT 玻璃（扫描线 + 暗角，覆盖全界面）
            TVScanlines()
            CRTVignette()
        }
        .frame(minWidth: 520, minHeight: 600)
        .background(Color.black)
        .onAppear {
            translator.update(source)
            editorFocused = true
        }
        .onChange(of: source) { _, newValue in
            scheduleTranslate(newValue)
        }
    }

    // MARK: - 编辑区

    private var editorPane: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $source)
                .font(PixelFont.font(18))
                .foregroundColor(.white)
                .tint(.sgGreen)
                .focused($editorFocused)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.hidden)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

            if source.isEmpty {
                Text("开始写 Markdown…")
                    .font(PixelFont.font(18))
                    .foregroundColor(.white.opacity(0.2))
                    .padding(.horizontal, 17)
                    .padding(.vertical, 14)
                    .allowsHitTesting(false)
            }
        }
        .frame(minHeight: 200, maxHeight: .infinity)
    }

    // MARK: - 译文区

    private var previewPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("英文版")
                    .font(PixelFont.font(14))
                    .foregroundColor(.pxInk2)
                if translator.isTranslating {
                    let p = translator.progress
                    Text("翻译中 \(p.done)/\(p.total)")
                        .font(PixelFont.font(14))
                        .foregroundColor(.sgGreen)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 4)

            ScrollView {
                MarkdownPreview(blocks: translator.blocks, translator: translator)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .frame(minHeight: 200, maxHeight: .infinity)
    }

    // MARK: - 防抖触发翻译

    private func scheduleTranslate(_ text: String) {
        DocView.saveDraft(text)
        debounceTask?.cancel()
        debounceTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            translator.update(text)
        }
    }
}
