//
//  MiniControllerView.swift
//  Desktop Video
//
//  迷你浮窗控制器界面：可收起为悬浮小球，展开后提供「显示器选择 + 播放/暂停 + 下一项 +
//  音量/静音 + 打开完整控制器」。显示状态直接观察选中屏幕的 ScreenWallpaperState（与墙纸页同一数据源），
//  动作经 MiniControllerViewModel 转发；音量 / 静音与墙纸页共用 VolumeSliderDraft / PreMuteVolumeStore。
//  外观沿用全 App 统一的 Liquid Glass 设计 token（根部经 applyTheme 注入环境）。
//

import SwiftUI

/// 迷你控制器根视图：托管在独立面板中，没有父级注入主题，
/// 因此在根部用与主窗口相同的 `applyTheme` 注入 `\.theme`，
/// 使内部 `dvGlass`（DVGlassModifier）等读取环境的组件拿到与实际明暗一致的 token。
struct MiniControllerView: View {
    @ObservedObject var viewModel: MiniControllerViewModel
    @ObservedObject private var themeManager = ThemeManager.shared
    /// 与墙纸页、历史页共用的屏幕列表与选中显示器
    @ObservedObject private var screenObserver = ScreenObserver.shared

    var body: some View {
        let sid = screenObserver.resolvedSelectedScreenID
        MiniControllerContent(
            viewModel: viewModel,
            screen: screenObserver.selectedScreen,
            screens: screenObserver.screens,
            state: SharedWallpaperWindowManager.shared.uiState(forScreenID: sid))
            // 切换显示器时重建：音量滑块的编辑状态不跨屏沿用
            .id(sid)
            .applyTheme(themeManager)
    }
}

/// 迷你控制器的实际内容：从环境读取 token（由外层 `MiniControllerView` 注入）。
private struct MiniControllerContent: View {
    @ObservedObject var viewModel: MiniControllerViewModel
    /// 选中的显示器（无显示器时为 nil，控件全部不可用）
    let screen: NSScreen?
    let screens: [NSScreen]
    @ObservedObject var state: ScreenWallpaperState
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var slideshow = SlideshowStatus.shared
    /// 跟随关系：跟随另一块显示器时注明，「下一个」作用于根显示器的队列
    @ObservedObject private var screenSettings = ScreenSettingsStore.shared
    @StateObject private var volumeDraft = VolumeSliderDraft()
    @Environment(\.theme) private var theme

    var body: some View {
        if viewModel.isExpanded {
            expanded
        } else {
            collapsed
        }
    }

    // MARK: - 派生状态

    private var hasContent: Bool { screen != nil && state.hasContent }

    private var canTogglePlayback: Bool {
        screen != nil && state.canTogglePlayback(slideshowRunning: slideshow.isRunning(onScreenID: state.screenID))
    }

    private var canGoNext: Bool { screen != nil && slideshow.canGoNext(onScreenID: state.screenID) }

    private var canControlVolume: Bool { screen != nil && state.hasAudio }

    /// 正在跟随的（接入的）根显示器名称；不跟随为 nil。
    private var leaderName: String? {
        guard screen != nil, let leader = screenSettings.activeLeaderID(forScreenID: state.screenID) else { return nil }
        return screens.first { $0.dv_displayUUID == leader }?.dv_localizedName ?? leader
    }

    /// 图标显示的静音状态：全局静音或该屏保存的音量为 0。
    private var isMuted: Bool { appState.isGlobalMuted || state.isLocallyMuted }

    // MARK: - 收起：悬浮小球

    // 用 onTapGesture 而非 Button：点按展开，拖拽则由窗口的 isMovableByWindowBackground 接管移动。
    private var collapsed: some View {
        ZStack {
            DVGlassShape(shape: Circle(), surface: .floating)
            Image(systemName: ballSymbol)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(hasContent ? theme.accent : theme.secondaryText)
        }
        .frame(width: 56, height: 56)
        .contentShape(Circle())
        .onTapGesture { viewModel.toggleExpanded() }
        .help(L("MiniController"))
        // VoiceOver：小球以按钮身份朗读，并可直接激活展开
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L("MiniController"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { viewModel.toggleExpanded() }
        .padding(8)
    }

    // MARK: - 展开：控制面板

    private var expanded: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if screens.count > 1 { screenPicker }
            // 跟随中：内容与队列来自根显示器（「下一个」切换的是根显示器的队列）
            if let leaderName {
                Label(String(format: L("FollowingScreen"), leaderName), systemImage: "link")
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            transport
            volumeRow
            footer
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
        .dvGlass(in: RoundedRectangle(cornerRadius: 20, style: .continuous), surface: .floating)
        .padding(8)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: contentSymbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(hasContent ? theme.accent : theme.secondaryText)
                .frame(width: 16)
            Text(hasContent ? state.displayTitle : L("No wallpaper"))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 4)
            Button(action: { viewModel.toggleExpanded() }) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(theme.controlBackground))
            }
            .buttonStyle(.plain)
            .help(L("Collapse"))
            .accessibilityLabel(L("Collapse"))
        }
    }

    private var screenPicker: some View {
        Picker(L("Screen"), selection: Binding(
            get: { state.screenID },
            set: { viewModel.selectScreen($0) }
        )) {
            ForEach(screens, id: \.dv_displayUUID) { screen in
                Text(screen.dv_localizedName).tag(screen.dv_displayUUID)
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
        .controlSize(.small)
    }

    private var transport: some View {
        VStack(spacing: 4) {
            transportButtons
            // 暂停状态文字（与墙纸页一致）：已手动暂停 / 已自动暂停（遮挡、始终暂停、系统挂起等）。
            // 自动暂停时按钮仍是「暂停」（次要色），点按转为用户暂停
            if canTogglePlayback, let status = state.pauseStatusText {
                Text(verbatim: status)
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var transportButtons: some View {
        HStack(spacing: 24) {
            Spacer(minLength: 0)
            Button(action: { if let screen { viewModel.togglePlayPause(on: screen) } }) {
                Image(systemName: state.transportSymbolName)
                    .font(.system(size: 21, weight: .semibold))
                    .foregroundStyle(canTogglePlayback && !state.isAutoPaused ? theme.accent : theme.secondaryText)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(theme.controlBackground))
            }
            .buttonStyle(.plain)
            .disabled(!canTogglePlayback)
            .help(state.transportHelp)
            .accessibilityLabel(state.showsPauseSymbol ? L("Pause") : L("Play"))
            .accessibilityValue(state.pauseStatusText ?? "")

            Button(action: { if let screen { viewModel.next(on: screen) } }) {
                Image(systemName: "forward.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(canGoNext ? theme.primaryText : theme.secondaryText)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(theme.controlBackground))
            }
            .buttonStyle(.plain)
            .disabled(!canGoNext)
            .help(leaderName.map { "\(L("Next")) · \(String(format: L("FollowingScreen"), $0))" } ?? L("Next"))
            .accessibilityLabel(L("Next"))
            Spacer(minLength: 0)
        }
    }

    private var volumeRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                // 与墙纸页同一静音实现；全局静音开启时禁用（全局静音只由全局开关改变）
                Button(action: { if let screen { volumeDraft.toggleMute(for: screen) } }) {
                    Image(systemName: isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryText)
                        .frame(width: 18)
                }
                .buttonStyle(.plain)
                .disabled(!canControlVolume || appState.isGlobalMuted)
                .help(appState.isGlobalMuted ? L("GloballyMutedHint")
                      : (isMuted ? L("Unmute") : L("Mute")))
                .accessibilityLabel(isMuted ? L("Unmute") : L("Mute"))
                .accessibilityValue(appState.isGlobalMuted ? L("GloballyMutedHint") : "")

                Slider(
                    value: Binding(
                        get: { volumeDraft.value(stored: state.storedVolume) },
                        set: { newValue in
                            if let screen { volumeDraft.setValue(newValue, for: screen) }
                        }
                    ),
                    in: 0...100,
                    onEditingChanged: { editing in
                        if let screen { volumeDraft.editingChanged(editing, stored: state.storedVolume, for: screen) }
                    }
                )
                .controlSize(.small)
                .disabled(!canControlVolume || isMuted)
                .accessibilityLabel(L("Volume"))
            }
            if appState.isGlobalMuted && canControlVolume {
                Text(verbatim: L("GloballyMutedHint"))
                    .font(.system(size: 11))
                    .foregroundStyle(theme.secondaryText)
            }
        }
    }

    private var footer: some View {
        HStack {
            Spacer(minLength: 0)
            Button(action: { viewModel.openMainController() }) {
                HStack(spacing: 5) {
                    Image(systemName: "macwindow")
                    Text(L("OpenFullController"))
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(theme.accent)
            }
            .buttonStyle(.plain)
            .help(L("OpenFullController"))
        }
    }

    // MARK: - 图标

    /// 收起小球上的图标：有内容时显示内容类型，否则显示「无壁纸」占位。
    private var ballSymbol: String {
        hasContent ? contentSymbol : "moon.zzz.fill"
    }

    /// 当前内容类型对应的图标。
    private var contentSymbol: String {
        switch hasContent ? state.contentType : .none {
        case .video: return "film.fill"
        case .web:   return "globe"
        case .image: return "photo.fill"
        case .none:  return "rectangle.dashed"
        }
    }
}

/// 迷你控制器使用的悬浮面板：无边框但允许成为 key（使滑块 / 选择器等控件可交互），
/// 不激活 App、可跨 Space、悬浮于普通窗口之上。
final class MiniControllerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
