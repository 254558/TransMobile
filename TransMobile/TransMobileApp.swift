import SwiftUI

@main
struct TransMobileApp: App {
    init() {
        PixelFont.register()
    }

    var body: some Scene {
        #if os(macOS)
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 560, height: 760)
        .windowResizability(.contentMinSize)
        #else
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
        #endif
    }
}

/// 单页：Typora 式打字画布，停止输入自动搜索（词→查词，句→翻译）
/// 退出（进入后台）自动清空输入，下次打开是干净页面
struct RootView: View {
    @State private var inputText = ""
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.pxBg.ignoresSafeArea()

            EditorView(text: $inputText)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            #if os(macOS)
                .padding(.top, 12)   // 隐藏标题栏后给红绿灯留一点呼吸
            #endif

            // 老电视：扫描线 + 像素块暗角（自己的实现，更适合读文字）
            TVScanlines()
            CRTVignette()
        }
        .frame(minWidth: 420, idealWidth: 560, minHeight: 480, idealHeight: 760)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                inputText = ""
            }
        }
    }
}
