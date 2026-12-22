//
//  ScreenWallpaperState.swift
//  Desktop Video
//
//  每屏可观察的界面状态（界面的单一数据源）。由 SharedWallpaperWindowManager 在会话变化时更新，
//  界面只读。对象按屏幕 UUID 稳定存在（按需创建，内容切换 / 清除 / 屏幕断开后仍是同一对象）。
//

import Combine
import Foundation

extension Notification.Name {
  /// 壁纸内容 / 播放状态 / 音量 / 缩放等变化（所有控制器界面据此刷新）。
  /// 名称保持旧的原始字符串，旧代码以 `Notification.Name("WallpaperContentDidChange")` 观察仍然有效。
  static let wallpaperContentDidChange = Notification.Name("WallpaperContentDidChange")
}

@MainActor
final class ScreenWallpaperState: ObservableObject {
  /// 当前内容类型
  enum ContentKind: Equatable {
    case none
    case video
    case image
    case web
  }

  let screenID: String

  @Published private(set) var contentType: ContentKind = .none
  @Published private(set) var contentURL: URL?
  @Published private(set) var playState: SharedWallpaperWindowManager.ScreenPlayState = .pausedAutomatically
  /// 该屏保存的音量（不含全局静音覆盖）
  @Published private(set) var storedVolume: Float = 1.0
  /// 该屏视频播放倍速（默认 1.0x）
  @Published private(set) var playbackRate: Float = 1.0
  @Published private(set) var scaleMode: WallpaperScaleMode = .fill
  @Published private(set) var isBrowsing = false
  @Published private(set) var needsReauthorization = false
  @Published private(set) var isShowingWebErrorPage = false

  init(screenID: String) {
    self.screenID = screenID
  }

  /// 一次性快照（由管理器计算）。
  struct Snapshot: Equatable {
    var contentType: ContentKind
    var contentURL: URL?
    var playState: SharedWallpaperWindowManager.ScreenPlayState
    var storedVolume: Float
    var playbackRate: Float = 1.0
    var scaleMode: WallpaperScaleMode
    var isBrowsing: Bool
    var needsReauthorization: Bool
    var isShowingWebErrorPage: Bool
  }

  /// 应用快照：只写入真正变化的属性，避免无谓的 objectWillChange。
  func apply(_ snapshot: Snapshot) {
    if contentType != snapshot.contentType { contentType = snapshot.contentType }
    if contentURL != snapshot.contentURL { contentURL = snapshot.contentURL }
    if playState != snapshot.playState { playState = snapshot.playState }
    if storedVolume != snapshot.storedVolume { storedVolume = snapshot.storedVolume }
    if playbackRate != snapshot.playbackRate { playbackRate = snapshot.playbackRate }
    if scaleMode != snapshot.scaleMode { scaleMode = snapshot.scaleMode }
    if isBrowsing != snapshot.isBrowsing { isBrowsing = snapshot.isBrowsing }
    if needsReauthorization != snapshot.needsReauthorization { needsReauthorization = snapshot.needsReauthorization }
    if isShowingWebErrorPage != snapshot.isShowingWebErrorPage { isShowingWebErrorPage = snapshot.isShowingWebErrorPage }
  }
}
