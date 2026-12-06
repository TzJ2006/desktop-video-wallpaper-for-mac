//
//  VolumeSliderDraft.swift
//  Desktop Video
//
//  单屏音量滑块的本地编辑状态（墙纸页控件与迷你浮窗共用的唯一实现）。
//  只保存「正在编辑」的值：拖动中实时预览、不持久化，松手时一次性提交；
//  非拖动的调节（键盘 / 辅助功能）实时预览并防抖约 250ms 后提交。
//  未在编辑时滑块显示 ScreenWallpaperState.storedVolume，外部更新不会打断拖动。
//  静音切换统一经 PreMuteVolumeStore.toggleMute(for:)。
//

import AppKit
import Combine

@MainActor
final class VolumeSliderDraft: ObservableObject {
    /// 编辑中的音量（0...100）。nil 表示未在编辑，滑块显示保存的音量。
    @Published private(set) var draft: Double?

    private var isDragging = false
    /// 拖动开始时的值：从高于下限的值拖到 0 时据此记录静音前音量。
    private var dragStart: Double?
    /// 非拖动调节的防抖提交任务。
    private var commitTask: Task<Void, Never>?

    private static let commitDelay: UInt64 = 250_000_000

    /// 滑块应显示的值（0...100）。
    func value(stored: Float) -> Double {
        draft ?? Double(stored) * 100
    }

    /// 滑块值变化：实时预览；拖动中等松手再提交，否则防抖提交。
    func setValue(_ newValue: Double, for screen: NSScreen) {
        let clamped = min(max(newValue, 0), 100)
        guard clamped != draft else { return }
        draft = clamped
        SharedWallpaperWindowManager.shared.previewVolume(Float(clamped / 100), for: screen)
        guard !isDragging else { return }
        commitTask?.cancel()
        // 强引用：视图切换屏幕销毁本对象时，已预览的音量仍会提交到原屏幕
        commitTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: Self.commitDelay)
            guard !Task.isCancelled else { return }
            self.commit(to: screen)
        }
    }

    /// 滑块开始 / 结束拖动。
    func editingChanged(_ editing: Bool, stored: Float, for screen: NSScreen) {
        if editing {
            isDragging = true
            commitTask?.cancel()
            commitTask = nil
            dragStart = value(stored: stored)
            return
        }
        isDragging = false
        // 从高于下限的值拖到 0：把起点记为静音前音量，取消静音时恢复
        if draft == 0, let start = dragStart {
            PreMuteVolumeStore.shared.record(start, forScreenID: screen.dv_displayUUID)
        }
        dragStart = nil
        commit(to: screen)
    }

    /// 单屏静音切换：先丢弃未提交的编辑值，避免旧值稍后覆盖静音结果。
    func toggleMute(for screen: NSScreen) {
        discard()
        PreMuteVolumeStore.shared.toggleMute(for: screen)
    }

    /// 丢弃编辑状态（不提交）。
    func discard() {
        commitTask?.cancel()
        commitTask = nil
        isDragging = false
        dragStart = nil
        draft = nil
    }

    /// 提交编辑值：持久化并刷新界面状态（setVolume 同步更新 storedVolume，清除草稿后滑块不回跳）。
    private func commit(to screen: NSScreen) {
        commitTask?.cancel()
        commitTask = nil
        guard let value = draft else { return }
        let target = Float(value / 100)
        if abs(SharedWallpaperWindowManager.shared.storedVolume(forScreenID: screen.dv_displayUUID) - target) >= 0.001 {
            SharedWallpaperWindowManager.shared.setVolume(target, for: screen)
            dlog("commit volume \(target) for \(screen.dv_localizedName)")
        }
        draft = nil
    }
}
