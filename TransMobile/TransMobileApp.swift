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
            // 机身：屏幕外围的暗色外壳
            Color.black.ignoresSafeArea()

            // 显像管屏幕（内缩 + 圆角 + 玻璃边缘反光 = 弧面管观感）
            ZStack {
                Color.pxBg

                EditorView(text: $inputText)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                #if os(macOS)
                    .padding(.top, 12)   // 隐藏标题栏后给红绿灯留一点呼吸
                #endif

                // 玻璃层：竖栅格 + 扫描线 + 滚动亮带 + 闪烁 + 像素暗角
                TVScanlines()
                CRTVignette()

                // 玻璃弧面反光：左上偏亮、右下偏暗，制造鼓起感
                LinearGradient(
                    stops: [
                        .init(color: .white.opacity(0.05), location: 0),
                        .init(color: .clear, location: 0.35),
                        .init(color: .clear, location: 0.65),
                        .init(color: .black.opacity(0.22), location: 1)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .allowsHitTesting(false)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.14), .white.opacity(0.03)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.5
                    )
                    .allowsHitTesting(false)
            )
            .padding(10)   // 屏幕与外壳之间的边框
        }
        .frame(minWidth: 420, idealWidth: 560, minHeight: 480, idealHeight: 760)
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                inputText = ""
            }
        }
    }
}
