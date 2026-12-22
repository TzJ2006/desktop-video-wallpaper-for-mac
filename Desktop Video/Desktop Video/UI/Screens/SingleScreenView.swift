import SwiftUI
import AppKit

/// 单块屏幕的壁纸「预览 + 控件检查器」块（Apple「墙纸」面板风格）。
/// 左侧为当前壁纸大预览，右侧为名称、缩放模式、清除，以及该屏的播放控制（含「下一个」）、音量与网页浏览开关。
/// 跟随另一块显示器时隐藏会被根显示器覆盖的控件（缩放、清除、「下一个」），只保留按屏独立的音量与播放 / 暂停。
/// 添加壁纸的入口在下方的 WallpaperGallery。
/// 所有显示状态直接观察该屏的 `ScreenWallpaperState`（管理器的单一数据源）；
/// 切换屏幕时以 `.id(screenID)` 重建子视图，本地编辑状态随之清空。
struct SingleScreenView: View {
    let screen: NSScreen
    /// 正在跟随另一块接入的显示器
    var isFollowing = false

    var body: some View {
        let sid = screen.dv_displayUUID
        ScreenInspector(
            screen: screen,
            isFollowing: isFollowing,
            state: SharedWallpaperWindowManager.shared.uiState(forScreenID: sid))
            .id(sid)
    }
}

/// 某块屏幕的预览与控件。只有拖动中的滑块值是本地状态。
private struct ScreenInspector: View {
    /// 缩放模式选择器的三个选项（顺序：填充 / 适应 / 自定义）。
    private enum ScaleChoice: Hashable {
        case fill, fit, custom
    }

    let screen: NSScreen
    let isFollowing: Bool
    @ObservedObject var state: ScreenWallpaperState
    @ObservedObject private var appState = AppState.shared
    @ObservedObject private var slideshow = SlideshowStatus.shared
    @Environment(\.theme) private var theme

    /// 音量滑块编辑中的值（拖动预览 / 松手提交 / 非拖动防抖提交）。
    @StateObject private var volumeDraft = VolumeSliderDraft()
    /// 缩放滑块拖动中的百分比：拖动时只实时预览，松手再持久化。nil 表示未在拖动。
    @State private var zoomDraft: Double?
    /// 当前离线壁纸包的参数编辑弹层。
    @State private var showSceneSettings = false
    @State private var liveDocument = LivelyPropertiesDocument()

    var body: some View {
        HStack(alignment: .top, spacing: 20) {
            WallpaperPreview(state: state)

            // 检查器：与左侧预览等高、右边缘与下方卡片对齐，材质与其它卡片一致。
            // 上：内容管理（名称 / 缩放 / 清除）；中：按需出现的行；下：该屏的播放与音量。
            // 标题行与播放行平分多出来的高度并各自垂直居中，中间不留空洞。
            VStack(spacing: 0) {
                titleRow
                    .frame(maxHeight: state.hasContent ? .infinity : nil)
                if state.needsReauthorization {
                    Divider()
                    reauthorizationRow
                }
                if state.hasContent && scaleChoice == .custom && !isFollowing {
                    Divider()
                    zoomRow
                }
                if state.contentType == .video && !isFollowing {
                    Divider()
                    videoSpeedRow
                }
                if state.contentType == .web {
                    Divider()
                    webModeRow
                }
                if state.hasContent {
                    Divider()
                    playbackRow
                        .frame(maxHeight: .infinity)
                } else {
                    Spacer(minLength: 0)
                    Text(L("Pick a wallpaper below"))
                        .font(.system(size: 12))
                        .foregroundStyle(theme.secondaryText)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, minHeight: WallpaperPreview.previewSize.height, alignment: .top)
            .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 行

    /// 内容管理行：文件名 + 连播徽标 + 缩放模式 + 清除（与播放键分开放，避免误点）。
    private var titleRow: some View {
        HStack(spacing: 8) {
            Text(resolvedTitle)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)

            // 该屏正由自动连播驱动
            if isSlideshowRunning {
                Label(L("SlideshowActiveBadge"), systemImage: "play.rectangle.on.rectangle")
                    .labelStyle(.titleAndIcon)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(theme.accent.opacity(0.15)))
                    .fixedSize()
                    .help(L("SlideshowActiveHelp"))
            }

            Spacer(minLength: 8)

            // 跟随时缩放与内容都来自根显示器，不提供会被覆盖的编辑
            if state.hasContent && !isFollowing {
                Picker(L("Display Mode"), selection: Binding(
                    get: { scaleChoice },
                    set: { selectScaleChoice($0) }
                )) {
                    Text(verbatim: L("ScaleFill")).tag(ScaleChoice.fill)
                    Text(verbatim: L("Fit to Screen")).tag(ScaleChoice.fit)
                    Text(verbatim: L("Custom")).tag(ScaleChoice.custom)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()

                Divider().frame(height: 16)

                ClearWallpaperButton(action: clear)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// 需要重新授权：提示并提供按钮（只在用户点击时弹出文件选择面板）。窄时按钮换到提示下方。
    private var reauthorizationRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                reauthorizationMessage
                Spacer(minLength: 8)
                reauthorizeButton
            }
            VStack(alignment: .trailing, spacing: 8) {
                reauthorizationMessage
                    .frame(maxWidth: .infinity, alignment: .leading)
                reauthorizeButton
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var reauthorizationMessage: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .accessibilityHidden(true)
            Text(L("NeedsReauthorization"))
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var reauthorizeButton: some View {
        Button(L("Reauthorize")) {
            dlog("user requested re-authorization for \(screen.dv_localizedName)")
            SharedWallpaperWindowManager.shared.reauthorizeContent(for: screen)
        }
        .controlSize(.small)
    }

    /// 自定义缩放百分比。
    private var zoomRow: some View {
        VStack(spacing: 8) {
            HStack {
                Text(L("Zoom"))
                    .font(.system(size: 13))
                Spacer()
                Text("\(Int(zoomValue))%")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accent)
                    .frame(width: 48, alignment: .trailing)
            }
            SnappingSlider(
                value: Binding(
                    get: { zoomValue },
                    set: { newValue in
                        let rounded = newValue.rounded()
                        guard rounded != zoomValue else { return }
                        if zoomDraft != nil {
                            // 拖动中只实时预览
                            zoomDraft = rounded
                            SharedWallpaperWindowManager.shared.previewScaleMode(customMode(rounded), for: screen)
                        } else {
                            // 非拖动（如辅助功能调节）直接提交
                            applyScaleMode(customMode(rounded))
                        }
                    }
                ),
                range: WallpaperScaleMode.minPercent...WallpaperScaleMode.maxPercent,
                traps: [10, 100, 200, 300, 400],
                // 半径过大会让 92–108% 等档位附近的值无法选中
                snapRadius: 2,
                showsLabels: false,
                onEditingChanged: { editing in
                    if editing {
                        zoomDraft = zoomValue
                    } else if let draft = zoomDraft {
                        // 松手：一次性持久化（管理器同步更新界面状态后再清除草稿，滑块不回跳）
                        applyScaleMode(customMode(draft))
                        zoomDraft = nil
                    }
                }
            )
            .accessibilityLabel(L("Zoom"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// 该屏的播放与音量，始终排成一行：播放/暂停 + 下一个 + 状态胶囊在左，音量在右。
    /// 宽度不够时先把音量区域换成更紧凑的样式（短文字 → 只剩图标），最后才省略状态胶囊。
    private var playbackRow: some View {
        ViewThatFits(in: .horizontal) {
            playbackLine(volume: .full, showsStatus: true)
            playbackLine(volume: .compact, showsStatus: true)
            playbackLine(volume: .minimal, showsStatus: true)
            playbackLine(volume: .minimal, showsStatus: false)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    /// 音量区域的三档宽度。
    private enum VolumeStyle { case full, compact, minimal }

    private func playbackLine(volume: VolumeStyle, showsStatus: Bool) -> some View {
        HStack(spacing: 12) {
            transportButtons
            if showsStatus && canTogglePlayback { pauseStatusCapsule?.fixedSize() }
            Spacer(minLength: 8)
            if state.hasAudio { volumeControls(volume) }
        }
    }

    @ViewBuilder private var transportButtons: some View {
        // 视频 / 网页始终可暂停；图片仅在该屏连播运行时可暂停（暂停连播推进），与迷你控制器一致
        if canTogglePlayback {
            // 单一播放/暂停切换：播放中 ⏸；已自动暂停 ⏸（次要色，点按 = 保持暂停）；你已暂停 ▶（强调色）。
            Button(action: togglePlayPause) {
                Image(systemName: state.transportSymbolName)
                    .foregroundStyle(state.isUserPaused ? AnyShapeStyle(theme.accent)
                                     : state.isAutoPaused ? AnyShapeStyle(theme.secondaryText)
                                     : AnyShapeStyle(theme.primaryText))
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(state.transportHelp)
            .accessibilityLabel(state.showsPauseSymbol ? L("Pause") : L("Play"))
            .accessibilityValue(state.pauseStatusText ?? "")
        }
        // 「下一个」只作用于这块屏幕，所以放在这里而不是全局的连播栏；连播关闭时为手动切换。
        // 跟随时队列属于根显示器，不在这里提供
        if !isFollowing && slideshow.canGoNext(onScreenID: state.screenID) {
            Button(action: { slideshow.skipNext(on: screen) }) {
                Image(systemName: "forward.end.fill")
                    .foregroundStyle(theme.primaryText)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Next"))
            .accessibilityLabel(L("Next"))
        }
    }

    /// 暂停状态胶囊：「已手动暂停」/「已自动暂停」（后者悬停说明原因）。播放中为 nil。
    private var pauseStatusCapsule: (some View)? {
        state.pauseStatusText.map { text in
            Text(verbatim: text)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(state.isUserPaused ? theme.accent : theme.secondaryText)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Capsule().fill(theme.controlBackground))
                .help(state.isAutoPaused ? L("AutoPausedReason") : L("PausedByUserHint"))
        }
    }

    /// 音量：全局静音时整块换成一个可点的胶囊（就地关闭全局静音），不再显示一排禁用控件；
    /// 否则是扬声器按钮（切换单屏静音，与迷你控制器同一实现）+ 滑块。
    @ViewBuilder private func volumeControls(_ style: VolumeStyle) -> some View {
        if appState.isGlobalMuted {
            Button(action: {
                dlog("turn off global mute from wallpaper inspector")
                desktop_videoApp.applyGlobalMute(false)
            }) {
                HStack(spacing: 5) {
                    Image(systemName: "speaker.slash.fill")
                    if style != .minimal {
                        Text(verbatim: style == .full
                             ? "\(L("GloballyMutedHint")) · \(L("UnmuteGlobalAction"))"
                             : L("GloballyMutedHint"))
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(theme.primaryText)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(theme.controlBackground))
                .overlay(Capsule().strokeBorder(theme.cardBorder, lineWidth: 1))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .fixedSize()
            .help(L("UnmuteGlobalHelp"))
            .accessibilityLabel(L("UnmuteGlobalHelp"))
        } else {
            Button(action: { volumeDraft.toggleMute(for: screen) }) {
                Image(systemName: state.isLocallyMuted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .foregroundStyle(theme.primaryText)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(state.isLocallyMuted ? L("Unmute") : L("Mute"))
            .accessibilityLabel(state.isLocallyMuted ? L("Unmute") : L("Mute"))
            Slider(
                value: Binding(
                    get: { volumeDraft.value(stored: state.storedVolume) },
                    set: { volumeDraft.setValue($0, for: screen) }
                ),
                in: 0...100,
                onEditingChanged: { volumeDraft.editingChanged($0, stored: state.storedVolume, for: screen) }
            )
            .frame(width: style == .full ? 80 : 56)
            .disabled(state.isLocallyMuted)
            // 静音时弱化滑块，避免停在满格的亮圆点看起来像「音量最大」
            .opacity(state.isLocallyMuted ? 0.45 : 1)
            .accessibilityLabel(L("Volume"))
        }
    }

    /// 视频播放倍速选择器（仅视频壁纸且非跟随时显示）。
    private var videoSpeedRow: some View {
        HStack(spacing: 10) {
            Text(L("PlaybackSpeed"))
                .font(.system(size: 13))
            Spacer()
            Picker(L("PlaybackSpeed"), selection: Binding(
                get: { nearestSupportedRate(state.playbackRate) },
                set: { newRate in
                    dlog("user selected playback rate \(newRate) for \(screen.dv_localizedName)")
                    SharedWallpaperWindowManager.shared.setPlaybackRate(newRate, for: screen)
                }
            )) {
                ForEach(VideoRenderer.supportedPlaybackRates, id: \.self) { rate in
                    Text(verbatim: Self.formatPlaybackRate(rate)).tag(rate)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .controlSize(.small)
            .accessibilityLabel(L("PlaybackSpeed"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func nearestSupportedRate(_ rate: Float) -> Float {
        VideoRenderer.supportedPlaybackRates.min(by: { abs($0 - rate) < abs($1 - rate) }) ?? 1.0
    }

    private static func formatPlaybackRate(_ rate: Float) -> String {
        if rate == floor(rate) {
            return "\(Int(rate))×"
        }
        let formatted = String(format: "%.2f", rate)
            .replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
        return "\(formatted)×"
    }

    /// 网页浏览模式开关；若当前是包含 Lively 参数的离线动态壁纸包，同时提供参数编辑入口。
    private var webModeRow: some View {
        let isOfflinePackage = state.contentURL?.scheme?.lowercased() == WebWallpaperPackage.scheme
        let hasProperties = (SharedWallpaperWindowManager.shared.livelyProperties(forScreenID: state.screenID)?.properties.isEmpty == false)
        return HStack(spacing: 10) {
            Text(L(isOfflinePackage ? "OfflineSceneBadge" : "Web Mode"))
                .font(.system(size: 13))
            Spacer()
            if hasProperties {
                Button {
                    if let doc = SharedWallpaperWindowManager.shared.livelyProperties(forScreenID: state.screenID) {
                        liveDocument = doc
                    }
                    showSceneSettings = true
                } label: {
                    Label(L("Customize"), systemImage: "slider.horizontal.3")
                }
                .controlSize(.small)
                .popover(isPresented: $showSceneSettings, arrowEdge: .bottom) {
                    LivelyPropertiesPanel(
                        title: resolvedTitle,
                        document: $liveDocument,
                        onChange: { key, value in
                            SharedWallpaperWindowManager.shared.applyLivelyProperty(
                                name: key, value: value, forScreenID: state.screenID
                            )
                        },
                        onReset: {
                            SharedWallpaperWindowManager.shared.resetLivelyProperties(forScreenID: state.screenID)
                            if let fresh = SharedWallpaperWindowManager.shared.livelyProperties(forScreenID: state.screenID) {
                                liveDocument = fresh
                            }
                        },
                        localizedLabels: state.contentURL.flatMap(OfflineScene.from(url:)) != nil
                    )
                    .frame(width: 340)
                    .padding(10)
                }
            }
            if !isOfflinePackage {
                Button(action: toggleBrowseMode) {
                    Label(state.isBrowsing ? L("ExitBrowse") : L("Browse"),
                          systemImage: state.isBrowsing ? "xmark.circle" : "hand.point.up.left")
                }
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var resolvedTitle: String {
        guard state.hasContent else { return L("No wallpaper") }
        if state.contentType == .web, let url = state.contentURL,
           let installed = WebPackageStore.shared.installedPackage(forURL: url) {
            return installed.title
        }
        return state.displayTitle
    }

    // MARK: - 派生状态

    private var isSlideshowRunning: Bool { slideshow.isRunning(onScreenID: state.screenID) }

    private var canTogglePlayback: Bool { state.canTogglePlayback(slideshowRunning: isSlideshowRunning) }

    private var scaleChoice: ScaleChoice {
        switch state.scaleMode {
        case .fill: return .fill
        case .fitToScreen: return .fit
        case .custom: return .custom
        }
    }

    /// 缩放滑块显示的百分比：拖动中为草稿，否则为当前自定义百分比。
    private var zoomValue: Double {
        if let zoomDraft { return zoomDraft }
        if case .custom(let percent) = state.scaleMode { return WallpaperScaleMode.clamp(percent) }
        return savedCustomPercent
    }

    /// 该屏上次使用的自定义百分比（切到自定义时恢复；从未使用过为 100%）。
    private var savedCustomPercent: Double {
        let saved = SharedWallpaperWindowManager.shared.savedConfig(forScreenID: state.screenID)?.lastCustomPercent
        return WallpaperScaleMode.clamp(saved ?? WallpaperScaleMode.defaultPercent)
    }

    private func customMode(_ percent: Double) -> WallpaperScaleMode {
        .custom(percent: WallpaperScaleMode.clamp(percent))
    }

    // MARK: - 动作

    private func selectScaleChoice(_ choice: ScaleChoice) {
        guard choice != scaleChoice else { return }
        switch choice {
        case .fill: applyScaleMode(.fill)
        case .fit: applyScaleMode(.fitToScreen)
        case .custom: applyScaleMode(customMode(savedCustomPercent))
        }
    }

    /// 应用缩放模式到该屏壁纸（实时更新，无需重载媒体），并持久化、刷新界面状态。
    private func applyScaleMode(_ mode: WallpaperScaleMode) {
        SharedWallpaperWindowManager.shared.updateScaleMode(mode, for: screen)
        dlog("apply scale mode \(mode) for \(screen.dv_localizedName)")
    }

    // 清除当前屏幕的壁纸
    private func clear() {
        dlog("clear wallpaper for \(screen.dv_localizedName)")
        SharedWallpaperWindowManager.shared.clear(for: screen)
    }

    // 切换当前屏幕壁纸的用户暂停（单一按钮）：用户暂停中 → 恢复（交回自动策略），
    // 否则（播放中 / 自动暂停）→ 用户暂停。决策全在管理器，界面随状态对象刷新。
    private func togglePlayPause() {
        dlog("toggle play/pause (state=\(state.playState)) for \(screen.dv_localizedName)")
        SharedWallpaperWindowManager.shared.toggleManualPlayPause(for: screen)
    }

    private func toggleBrowseMode() {
        let manager = SharedWallpaperWindowManager.shared
        if state.isBrowsing {
            manager.exitBrowseMode(for: screen)
        } else {
            manager.enterBrowseMode(for: screen)
        }
    }
}

/// 清除壁纸按钮：平时是次要色，悬停时变红提示这是移除操作。
private struct ClearWallpaperButton: View {
    let action: () -> Void

    @State private var isHovering = false
    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            Image(systemName: "trash")
                .foregroundStyle(isHovering ? AnyShapeStyle(Color.red) : AnyShapeStyle(theme.secondaryText))
                .frame(width: 18, height: 18)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(L("Clear"))
        .accessibilityLabel(L("Clear"))
    }
}
