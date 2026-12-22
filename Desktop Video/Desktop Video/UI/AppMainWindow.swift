
import SwiftUI

/// Main window using a sidebar + card content layout.
struct AppMainWindow: View {
    static let sidebarWidth: CGFloat = 220
    static let dividerWidth: CGFloat = 1
    static let contentMinWidth: CGFloat = 620
    static let minWidth: CGFloat = sidebarWidth + dividerWidth + contentMinWidth
    static let minHeight: CGFloat = 600

    @ObservedObject private var vm = AppViewModel.shared
    @Environment(\.theme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            SidebarView(selection: $vm.selection)
                .frame(width: Self.sidebarWidth)
                .frame(maxHeight: .infinity)
                .background {
                    theme.sidebarTint
                        .background(theme.sidebarBackground)
                        .ignoresSafeArea(.container, edges: .top)
                }

            Divider()

            ScrollView {
                VStack(alignment: .center, spacing: 16) {
                    switch vm.selection {
                    case .wallpaper: WallpaperView()
                    case .discover: DiscoverView()
                    case .history:  HistoryView()
                    case .general:  GeneralSettingsView()
                    }
                }
                .padding(.horizontal, 28)
                .padding(.vertical, 24)
                .frame(maxWidth: .infinity)
            }
            // 隐藏右侧滚动条（仍可用触控板 / 滚轮滚动），避免常显滑块破坏玻璃界面
            .scrollIndicators(.never)
            .frame(maxHeight: .infinity)
        }
        .frame(minWidth: Self.minWidth, minHeight: Self.minHeight)
    }
}
