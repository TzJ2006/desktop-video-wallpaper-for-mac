//
//  ScreenWallpaperState+Display.swift
//  Desktop Video
//
//  由 ScreenWallpaperState 派生的界面属性（墙纸页控件、预览与迷你浮窗共用，避免各自重复推导）。
//

import Foundation

extension ScreenWallpaperState {
    var hasContent: Bool { contentType != .none }

    /// 显示名：离线场景 / 社区网页包显示标题，在线网页取主机名（无则完整网址），文件取文件名；无内容为空串。
    var displayTitle: String {
        guard let url = contentURL, hasContent else { return "" }
        if contentType == .web {
            if let scene = OfflineScene.from(url: url) { return scene.title }
            return url.host ?? url.absoluteString
        }
        return url.lastPathComponent
    }

    /// 是否有音轨（可调音量 / 静音）：仅视频与网页。
    var hasAudio: Bool { contentType == .video || contentType == .web }

    /// 该屏自身是否静音（保存的音量为 0，不含全局静音）。
    var isLocallyMuted: Bool { storedVolume == 0 }

    /// 主按钮是否显示「暂停」：有内容且播放中或被自动暂停（点按后转为用户暂停）。
    var showsPauseSymbol: Bool { hasContent && playState != .pausedByUser }

    /// 主按钮图标：播放中与已自动暂停都是「暂停」（点按 = 保持暂停），你已暂停为「播放」。
    /// 三种状态靠图标 + `pauseStatusText` 一起区分，墙纸页与迷你控制器共用。
    var transportSymbolName: String { showsPauseSymbol ? "pause.fill" : "play.fill" }

    /// 主按钮的悬停说明，说清点下去会发生什么。
    var transportHelp: String {
        guard hasContent else { return L("Play") }
        switch playState {
        case .playing: return L("Pause")
        case .pausedByUser: return L("Play")
        case .pausedAutomatically: return L("KeepPausedHelp")
        }
    }

    /// 暂停状态文字：「已手动暂停」/「已自动暂停」；播放中或无内容为 nil。
    var pauseStatusText: String? {
        guard hasContent else { return nil }
        switch playState {
        case .playing: return nil
        case .pausedByUser: return L("PausedByUserHint")
        case .pausedAutomatically: return L("AutoPausedHint")
        }
    }

    /// 是否被播放策略自动暂停。
    var isAutoPaused: Bool { hasContent && playState == .pausedAutomatically }

    /// 是否被用户手动暂停。
    var isUserPaused: Bool { hasContent && playState == .pausedByUser }

    /// 是否可切换播放 / 暂停：视频与网页始终可以；图片仅在该屏由连播驱动时可以（暂停连播推进），
    /// 或仍带着人工暂停时（连播停止后也要能取消暂停，否则之后切到的视频会一直停着）。
    func canTogglePlayback(slideshowRunning: Bool) -> Bool {
        switch contentType {
        case .video, .web: return true
        case .image: return slideshowRunning || isUserPaused
        case .none: return false
        }
    }

    /// 内容标识（类型 + URL），无内容为空串。
    var contentID: String {
        guard hasContent, let url = contentURL else { return "" }
        return "\(contentType)#\(url.absoluteString)"
    }
}
