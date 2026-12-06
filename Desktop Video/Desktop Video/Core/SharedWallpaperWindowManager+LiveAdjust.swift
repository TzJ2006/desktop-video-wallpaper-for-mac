//
//  SharedWallpaperWindowManager+LiveAdjust.swift
//  Desktop Video
//
//  滑块拖动期间的「仅实时生效」调节：只改播放器音量 / 网页音量 / 缩放视图，
//  不写配置、不发 WallpaperContentDidChange。拖动结束时再调用
//  `setVolume` / `updateScaleMode` 一次性持久化并通知各界面，避免每个拖动采样都触发完整管线。
//

import AppKit

extension SharedWallpaperWindowManager {
  /// 拖动音量滑块时实时应用音量（不持久化、不发通知）。全局静音时保持 0。
  func previewVolume(_ volume: Float, for screen: NSScreen) {
    let effective = AppState.shared.isGlobalMuted ? 0 : volume
    switch sessions[screen.dv_displayUUID]?.content {
    case .video(let renderer)?: renderer.previewOutput(volume: effective)
    case .web(let renderer)?: renderer.previewOutput(volume: effective)
    default: break
    }
  }

  /// 拖动缩放滑块时实时应用缩放（不持久化、不发通知、不重新解码）。
  func previewScaleMode(_ scale: WallpaperScaleMode, for screen: NSScreen) {
    switch sessions[screen.dv_displayUUID]?.content {
    case .video(let renderer)?: renderer.container.scaleMode = scale
    case .image(let renderer)?: renderer.container.scaleMode = scale
    case .web(let renderer)?: renderer.webView.pageZoom = scale.webPageZoom
    case nil: break
    }
  }
}
