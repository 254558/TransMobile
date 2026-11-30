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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color.pxBg.ignoresSafeArea()

            EditorView(text: $inputText)
                .padding(.horizontal, 4)
                .padding(.vertical, 12)
            #if os(iOS)
                .padding(.horizontal, 12)  // 手机上左右总计 28pt
                .padding(.vertical, 8)     // 上下总计 20pt
            #else
                .padding(.top, 12)
            #endif

            // 玻璃层：竖栅格 + 扫描线 + 闪烁 + 像素暗角
            TVScanlines(animated: !reduceMotion)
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
