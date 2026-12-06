//
//  MiniControllerViewModel.swift
//  Desktop Video
//
//  迷你浮窗控制器自身的状态（展开 / 收起）与动作转发。
//  壁纸状态不在这里镜像：界面直接观察选中屏幕的 `ScreenWallpaperState`（与墙纸页同一数据源），
//  选中的显示器来自 `ScreenObserver.shared`，连播状态来自 `SlideshowStatus.shared`，
//  音量滑块与静音沿用墙纸页的 `VolumeSliderDraft` / `PreMuteVolumeStore`。
//

import AppKit
import Combine

@MainActor
final class MiniControllerViewModel: ObservableObject {

    /// 浮窗是否展开（持久化，下次显示时恢复）。
    @Published private(set) var isExpanded: Bool

    private let expandedKey = "miniControllerExpanded"

    init() {
        self.isExpanded = UserDefaults.standard.object(forKey: expandedKey) as? Bool ?? true
        dlog("MiniControllerViewModel init expanded=\(isExpanded)")
    }

    // MARK: - 浮窗

    func setExpanded(_ expanded: Bool) {
        guard isExpanded != expanded else { return }
        dlog("mini controller expanded -> \(expanded)")
        isExpanded = expanded
        UserDefaults.standard.set(expanded, forKey: expandedKey)
    }

    func toggleExpanded() { setExpanded(!isExpanded) }

    // MARK: - 动作

    /// 切换选中的显示器（写入共享选择并持久化，墙纸页 / 历史页随之切换）。
    func selectScreen(_ id: String) {
        guard id != ScreenObserver.shared.selectedScreenID else { return }
        dlog("mini controller select screen \(id)")
        ScreenObserver.shared.selectedScreenID = id
    }

    /// 用户暂停 ↔ 恢复：管理器语义为「用户暂停中 → 恢复，否则（播放中 / 自动暂停）→ 用户暂停」。
    func togglePlayPause(on screen: NSScreen) {
        SharedWallpaperWindowManager.shared.toggleManualPlayPause(for: screen)
    }

    func next(on screen: NSScreen) {
        SlideshowStatus.shared.skipNext(on: screen)
    }

    /// 打开（或前置）完整主控制器窗口。
    func openMainController() {
        AppDelegate.shared?.toggleMainWindow()
    }
}
