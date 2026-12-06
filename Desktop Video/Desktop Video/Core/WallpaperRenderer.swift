//
//  WallpaperRenderer.swift
//  Desktop Video
//
//  一屏壁纸内容的渲染器协议。每个渲染器自己持有并在 `invalidate()` 中释放全部资源
//  （播放器 / KVO / 安全作用域 / 快照视图 / 重试任务 / 代次计数等），会话替换内容时只需
//  「先建好新渲染器 → 再 invalidate 旧渲染器」，不再有手写的按屏清理清单。
//

import AppKit

@MainActor
protocol WallpaperRenderer: AnyObject {
  /// 内容类型
  var contentType: SharedWallpaperWindowManager.ContentType { get }
  /// 用户请求的内容 URL（即 screenContent / 历史 / 配置中记录的 URL）
  var url: URL { get }
  /// 当前缩放模式
  var scale: WallpaperScaleMode { get }
  /// 该屏保存的音量（图片没有音量，但保留以便切回视频 / 网页时沿用）
  var volume: Float { get set }
  /// 挂到壁纸窗口 contentView 下的根视图
  var view: NSView { get }
  /// 是否为可播放内容（视频 / 网页参与播放策略与遮挡判定）
  var isPlayable: Bool { get }

  /// 应用缩放模式（只调整已有视图，不重载媒体）
  func applyScale(_ scale: WallpaperScaleMode)
  /// 按「全局静音覆盖 + 保存音量」应用输出音量
  func applyOutputVolume()
  /// 释放全部资源；之后渲染器不再响应任何回调。可重复调用。
  func invalidate()
}

extension WallpaperRenderer {
  /// 把根视图铺满挂到窗口内容视图。
  func attach(to contentView: NSView) {
    view.frame = contentView.bounds
    contentView.addSubview(view)
  }
}
