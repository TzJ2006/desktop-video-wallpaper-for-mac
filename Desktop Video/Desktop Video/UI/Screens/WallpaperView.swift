import SwiftUI
import AppKit

/// 「墙纸」分区：仿 macOS「系统设置 > 墙纸」面板。
/// 多显示器时顶部是显示器标签栏（「概览」+ 每块显示器一个标签）；单显示器时没有标签栏与概览。
/// 显示器页：当前壁纸预览 + 控件检查器，多屏时的「跟随」栏，可折叠的播放模式栏与自动连播栏（含播放队列，均按显示器），
/// 底部为按内容类型分类的壁纸画廊（数据来自壁纸库，与历史记录分离）。
/// 跟随另一块接入的显示器时，会被根显示器覆盖的部分（播放模式、连播与队列、画廊）收起为一条说明。
struct WallpaperView: View {
    /// 全局共享的屏幕列表与选中显示器（与历史页、迷你浮窗同步）。
    @ObservedObject private var screenObserver = ScreenObserver.shared
    /// 「概览」标签是否选中（页面级状态，切换侧边栏页面后保留）
    @ObservedObject private var viewModel = AppViewModel.shared

    var body: some View {
        let isMultiScreen = screenObserver.screens.count > 1
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(L("Wallpaper"), subtitle: L("WallpaperSubtitle"))

            if isMultiScreen {
                DisplayTabBar(
                    screens: screenObserver.screens,
                    // 选中的显示器断开时显示回退的屏幕，但不改写持久化的选择
                    selectedScreenID: screenObserver.resolvedSelectedScreenID,
                    showsOverview: viewModel.showsDisplayOverview,
                    onSelectOverview: { viewModel.showsDisplayOverview = true },
                    onSelectScreen: selectScreen)
            }

            if isMultiScreen && viewModel.showsDisplayOverview {
                DisplayOverview(screens: screenObserver.screens, onSelectScreen: selectScreen)
            } else if let screen = screenObserver.selectedScreen {
                ScreenWallpaperPage(screen: screen, screens: screenObserver.screens, onSelectScreen: selectScreen)
            } else {
                Text(L("No display detected"))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 切到某块显示器的标签（写入共享选择，历史页与迷你浮窗随之切换）。
    private func selectScreen(_ id: String) {
        dlog("wallpaper page shows screen \(id)")
        screenObserver.selectedScreenID = id
        viewModel.showsDisplayOverview = false
    }
}

/// 某块显示器的页面。观察每屏设置以便跟随关系变化时切换布局。
private struct ScreenWallpaperPage: View {
    let screen: NSScreen
    let screens: [NSScreen]
    let onSelectScreen: (String) -> Void

    @ObservedObject private var screenSettings = ScreenSettingsStore.shared

    var body: some View {
        let isMultiScreen = screens.count > 1
        // 只有接入的根显示器才会覆盖本屏；单显示器时不可能跟随
        let isFollowing = screenSettings.activeLeaderID(forScreenID: screen.dv_displayUUID) != nil
        VStack(alignment: .leading, spacing: 14) {
            // 预览 + 控件
            SingleScreenView(screen: screen, isFollowing: isFollowing)

            // 跟随另一块显示器（含跟随中的说明与「停止跟随」）
            if isMultiScreen {
                FollowScreenBar(screen: screen, screens: screens, onSelectScreen: onSelectScreen)
            }

            if !isFollowing {
                // 播放模式（按显示器）：头部可直接切换；与连播栏默认收起，首屏留给壁纸库
                PlaybackSettingsCard(screen: screen)

                // 自动连播（按显示器，播放该屏的队列）：开关在头部，队列与其余设置展开后可见
                SlideshowSettingsView(screen: screen)

                Divider().padding(.vertical, 2)

                // 壁纸画廊（高亮该屏当前壁纸，标记已在该屏队列中的条目）
                CurrentWallpaperGallery(
                    screen: screen,
                    state: SharedWallpaperWindowManager.shared.uiState(forScreenID: screen.dv_displayUUID))
            }
        }
    }
}

/// 观察目标屏幕的界面状态与播放队列，只把「当前壁纸 URL」和「该屏队列成员」交给画廊：
/// 播放状态 / 音量 / 其它屏幕的队列等变化时画廊的输入不变，SwiftUI 不会重算整个画廊。
private struct CurrentWallpaperGallery: View {
    let screen: NSScreen
    @ObservedObject var state: ScreenWallpaperState
    @ObservedObject private var queues = QueueStore.shared

    var body: some View {
        WallpaperGallery(
            screen: screen,
            currentURLString: state.hasContent ? state.contentURL?.absoluteString : nil,
            queuedURLStrings: Set(queues.queue(forScreenID: screen.dv_displayUUID)))
    }
}
