import SwiftUI
import AppKit

/// Root view for the app. Hosts the new sidebar-based preferences window.
/// 主窗口由 AppDelegate.openMainWindow() 以 AppKit 创建并在显示前应用整窗 liquid glass 外观，
/// 外观切换经 ThemeManager → AppDelegate.syncThemedWindowsAppearance()（主窗口 + 迷你控制器面板）同步，这里无需再桥接窗口。
struct ContentView: View {
    @ObservedObject private var themeManager = ThemeManager.shared

    var body: some View {
        // macOS 26 用 GlassEffectContainer 合并玻璃渲染；旧系统（macOS 14+）由兼容包装直接透传内容
        DVGlassContainer {
            AppMainWindow()
                .frame(minWidth: AppMainWindow.minWidth, minHeight: AppMainWindow.minHeight)
        }
        .glassWindowBackground()
        .applyTheme(themeManager)
    }
}

#Preview { ContentView() }
