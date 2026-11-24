import SwiftUI

@main
struct TransDocApp: App {
    @StateObject private var store = DocStore()

    init() {
        PixelFont.register()
    }

    var body: some Scene {
        WindowGroup {
            DocView(store: store)
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 860, height: 940)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("打开…") { store.open() }
                    .keyboardShortcut("o", modifiers: .command)
            }
            CommandGroup(replacing: .saveItem) {
                Button("保存") { store.save() }
                    .keyboardShortcut("s", modifiers: .command)
                Button("另存为…") { store.saveAs() }
                    .keyboardShortcut("s", modifiers: [.command, .shift])
                Divider()
                Button("导出 PDF（英文版）") { store.exportPDF() }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
            }
            CommandGroup(after: .toolbar) {
                Button(store.showSource ? "正常版（渲染）" : "代码模式（源码）") {
                    store.showSource.toggle()
                }
                .keyboardShortcut("/", modifiers: .command)
            }
        }
    }
}

// MARK: - 主界面：上写原文，下看英文版

struct DocView: View {
    @ObservedObject var store: DocStore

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
        .onChange(of: store.text) { _, newValue in
            store.textChanged(newValue)
        }
    }

    // MARK: - 编辑区

    private var editorPane: some View {
        ZStack(alignment: .topLeading) {
            if store.showSource {
                // 代码模式：Markdown 源码编辑
                MacTextEditor(text: $store.text, fontSize: 18)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 4)

                if store.text.isEmpty {
                    Text("开始写 Markdown…")
                        .font(PixelFont.font(18))
                        .foregroundColor(.white.opacity(0.2))
                        .padding(.horizontal, 17)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
            } else {
                // 正常版：渲染后的中文（点一下进代码模式编辑）
                ScrollView {
                    MarkdownPreview(blocks: store.translator.blocks,
                                    translator: store.translator,
                                    useTranslation: false)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
                .scrollIndicators(.never)
                .contentShape(Rectangle())
                .onTapGesture {
                    store.showSource = true
                }

                if store.translator.blocks.isEmpty {
                    Text("开始写 Markdown…")
                        .font(PixelFont.font(18))
                        .foregroundColor(.white.opacity(0.2))
                        .padding(.horizontal, 17)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(minHeight: 200, maxHeight: .infinity)
    }

    // MARK: - 译文区

    private var previewPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(store.fileURL?.lastPathComponent ?? "英文版")
                    .font(PixelFont.font(14))
                    .foregroundColor(.pxInk2)
                if store.translator.isTranslating {
                    let p = store.translator.progress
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
                MarkdownPreview(blocks: store.translator.blocks, translator: store.translator)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 24)
            }
            .scrollIndicators(.never)
        }
        .frame(minHeight: 200, maxHeight: .infinity)
    }
}
