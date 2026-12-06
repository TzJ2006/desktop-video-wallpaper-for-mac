import SwiftUI
import AppKit

/// 墙纸页的「概览」标签（仅多显示器时）：每块接入的显示器一行（缩略图、名称、当前壁纸、播放状态、连播与队列项数、跟随关系），
/// 点按一行跳到该显示器的标签；下方是跨显示器的设置：「任一屏幕被遮挡时暂停所有屏幕」与「同步相同视频」。
struct DisplayOverview: View {
    let screens: [NSScreen]
    let onSelectScreen: (String) -> Void

    @ObservedObject private var appState = AppState.shared
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CardSection(title: L("Displays"), systemImage: "display.2") {
                VStack(spacing: 0) {
                    ForEach(Array(screens.enumerated()), id: \.element.dv_displayUUID) { index, screen in
                        if index > 0 { Divider() }
                        OverviewScreenRow(
                            screen: screen,
                            screens: screens,
                            state: SharedWallpaperWindowManager.shared.uiState(forScreenID: screen.dv_displayUUID),
                            onSelect: { onSelectScreen(screen.dv_displayUUID) })
                    }
                }
            }

            CardSection(title: L("AllDisplays"), systemImage: "rectangle.3.group") {
                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(isOn: $appState.pauseAllWhenAnyScreenCovered) {
                            Text(verbatim: L("PauseAllWhenAnyCovered"))
                                .font(.system(size: 13))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        hint(L("PauseAllWhenAnyCoveredHint"))
                    }

                    Divider()

                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) {
                            hint(L("SyncSameVideosHint"))
                            Spacer(minLength: 8)
                            syncButton
                        }
                        VStack(alignment: .leading, spacing: 8) {
                            hint(L("SyncSameVideosHint"))
                            syncButton
                        }
                    }
                }
                .padding(.top, 4)
                .padding(.bottom, 4)
            }
        }
    }

    private var syncButton: some View {
        Button {
            dlog("sync same-name videos across screens (overview)")
            SharedWallpaperWindowManager.shared.syncSameNamedVideos()
        } label: {
            Label(L("Sync same videos"), systemImage: "arrow.triangle.2.circlepath")
        }
        .controlSize(.small)
        .fixedSize()
    }

    private func hint(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 12))
            .foregroundStyle(theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// 概览中的一行：只观察这块屏幕的界面状态，其它屏幕的变化不重绘本行。
private struct OverviewScreenRow: View {
    let screen: NSScreen
    let screens: [NSScreen]
    @ObservedObject var state: ScreenWallpaperState
    let onSelect: () -> Void

    @ObservedObject private var slideshow = SlideshowStatus.shared
    @ObservedObject private var screenSettings = ScreenSettingsStore.shared
    @State private var isHovering = false
    @Environment(\.theme) private var theme

    private var sid: String { screen.dv_displayUUID }

    var body: some View {
        HStack(spacing: 12) {
            MediaThumbnail(
                url: state.hasContent ? state.contentURL : nil,
                isVideo: state.contentType == .video,
                isWeb: state.contentType == .web,
                size: CGSize(width: 72, height: 45))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Image(systemName: screen.dv_isBuiltin ? "laptopcomputer" : "display")
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                    Text(verbatim: screen.dv_localizedName)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(theme.primaryText)
                        .lineLimit(1)
                }
                Text(verbatim: state.hasContent ? state.displayTitle : L("No wallpaper"))
                    .font(.system(size: 12))
                    .foregroundStyle(theme.primaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: details)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(theme.secondaryText)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovering ? theme.selectionFill.opacity(0.6) : Color.clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .onTapGesture(perform: onSelect)
        // 无障碍：点按手势对 VoiceOver 不可达，补充按钮语义与默认动作
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onSelect() }
        .help(String(format: L("GoToDisplay"), screen.dv_localizedName))
    }

    /// 状态摘要：播放状态 · 跟随（或连播开关与队列项数）。
    private var details: String {
        var parts: [String] = []
        // 只有可播放 / 可暂停的内容才有播放状态（静态图片没有）
        if state.canTogglePlayback(slideshowRunning: slideshow.isRunning(onScreenID: sid)) {
            parts.append(state.pauseStatusText ?? L("PlayingStatus"))
        }
        if let leader = screenSettings.activeLeaderID(forScreenID: sid) {
            let name = screens.first { $0.dv_displayUUID == leader }?.dv_localizedName ?? leader
            parts.append(String(format: L("FollowingScreen"), name))
        } else {
            let enabled = screenSettings.effectiveSettings(forScreenID: sid).slideshowEnabled
            let count = String(format: L("ItemCountShort"), slideshow.queueCount(forScreenID: sid))
            parts.append("\(L("Slideshow")): \(enabled ? L("SlideshowOnSummary") : L("SlideshowOffSummary")) (\(count))")
        }
        return parts.joined(separator: " · ")
    }
}
