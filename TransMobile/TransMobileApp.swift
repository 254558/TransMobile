import SwiftUI

@main
struct TransMobileApp: App {
    init() {
        PixelFont.register()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .preferredColorScheme(.dark)
        }
    }
}

/// 单页：Typora 式打字画布，停止输入自动搜索（词→查词，句→翻译）
/// 退出（进入后台）自动清空输入，下次打开是干净页面
struct RootView: View {
    @State private var inputText = ""
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            EditorView(text: $inputText)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

            // 老电视：扫描线 + 暗角（覆盖全界面，不挡交互）
            TVScanlines()
            CRTVignette()
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                inputText = ""
            }
        }
    }
}
