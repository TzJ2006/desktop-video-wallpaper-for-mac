//
//  PreMuteVolumeStore.swift
//  Desktop Video
//
//  静音前音量的共享内存存储（按屏幕 UUID）。墙纸页的单屏控件与迷你浮窗共用，
//  使「取消静音」在切换页面 / 切换屏幕后仍恢复到该屏静音前的音量。不持久化。
//

import AppKit

@MainActor
final class PreMuteVolumeStore {
    static let shared = PreMuteVolumeStore()

    /// 低于该值（0...100）的音量不作为恢复值记录：拖到接近 0 时滑块途经的极小值不算「静音前音量」。
    static let floor: Double = 2
    /// 无记录且该屏保存的音量为 0 时的恢复值。
    static let fallback: Double = 50

    private var volumes: [String: Double] = [:]

    private init() {}

    /// 记录静音前音量（0...100）。仅在用户点静音、或一次从高于下限的值拖到 0 的拖动结束时调用；
    /// 不高于下限的值忽略，保留原记录。
    func record(_ volume: Double, forScreenID sid: String) {
        let clamped = min(max(volume, 0), 100)
        guard clamped > Self.floor else {
            dlog("PreMuteVolumeStore ignore \(clamped) for \(sid) (below floor)")
            return
        }
        volumes[sid] = clamped
        dlog("PreMuteVolumeStore record \(clamped) for \(sid)")
    }

    /// 取消静音时应恢复的音量（0...100）：优先已记录的静音前音量，其次该屏保存的音量（> 0 时），否则 50。
    func restoreVolume(forScreenID sid: String) -> Double {
        if let recorded = volumes[sid], recorded > Self.floor { return recorded }
        let stored = Double(SharedWallpaperWindowManager.shared.storedVolume(forScreenID: sid)) * 100
        return stored > 0 ? min(stored, 100) : Self.fallback
    }

    /// 单屏静音切换（墙纸页与迷你浮窗共用的唯一实现）：保存的音量为 0 时恢复静音前音量，
    /// 否则记下当前音量并设为 0。全局静音开启时不做任何事（全局静音只由全局开关改变）。
    func toggleMute(for screen: NSScreen) {
        guard !AppState.shared.isGlobalMuted else {
            dlog("ignore per-screen mute toggle while global mute is on for \(screen.dv_localizedName)")
            return
        }
        let manager = SharedWallpaperWindowManager.shared
        let sid = screen.dv_displayUUID
        let current = Double(manager.storedVolume(forScreenID: sid)) * 100
        if current == 0 {
            let restore = restoreVolume(forScreenID: sid)
            manager.setVolume(Float(restore / 100), for: screen)
            dlog("unmute \(screen.dv_localizedName); restore \(restore)")
        } else {
            record(current, forScreenID: sid)
            manager.setVolume(0, for: screen)
            dlog("mute \(screen.dv_localizedName); remembered \(current)")
        }
    }
}
