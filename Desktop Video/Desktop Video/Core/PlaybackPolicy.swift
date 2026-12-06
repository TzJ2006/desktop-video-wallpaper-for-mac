//
//  PlaybackPolicy.swift
//  Desktop Video
//
//  播放策略的唯一决策函数：纯值类型输入 → 播放 / 暂停。无副作用、不读取任何单例，
//  可直接单元测试。`SharedWallpaperWindowManager.shouldPauseByPolicy(_:)` 等只是收集输入后调用它。
//

import Foundation

/// 某屏视频 / 网页（以及图片连播推进）是否应暂停的纯决策。
struct PlaybackPolicy {
  /// 播放模式（与 `AppState.PlaybackMode` 一一对应，这里独立定义以保持本类型自包含）。
  enum Mode: Equatable, Sendable {
    case alwaysPlay
    case automatic
    case stationary
  }

  /// 决策结果。
  enum Decision: Equatable, Sendable {
    case play
    case pause
  }

  /// 决策输入（全部为普通值）。
  struct Inputs: Equatable, Sendable {
    /// 系统挂起（息屏 / 睡眠 / 锁屏 / 会话切出）
    var systemSuspended = false
    /// 本 App 屏保运行中
    var screensaverActive = false
    /// 该屏被用户人工暂停
    var pausedByUser = false
    /// 当前播放模式
    var mode: Mode = .automatic
    /// 设置项「任一屏被遮挡即全部暂停」
    var pauseAllWhenAnyScreenCovered = false
    /// 功耗受限（低电量模式 / 热状态 serious）
    var powerConstrained = false
    /// 热状态 critical
    var thermalCritical = false
    /// 该屏自身的遮挡检测 overlay 被完全遮挡（浏览模式下视为可见）
    var screenOccluded = false
    /// 任一有可播放内容（视频 / 网页）的屏幕被完全遮挡
    var anyPlayableScreenCovered = false
  }

  /// 决策规则（优先级自上而下）：
  /// - 系统挂起：所有模式都暂停，包括「总是播放」；
  /// - 人工暂停：暂停；
  /// - 本 App 屏保运行中：播放；
  /// - 总是播放：播放；静止：暂停；
  /// - 自动：热状态 critical 全部暂停；开启「任一屏被遮挡即全部暂停」或功耗受限时，
  ///   该屏自身或任一有可播放内容的屏幕被完全遮挡即暂停；否则只看该屏自身遮挡。
  static func decide(_ inputs: Inputs) -> Decision {
    if inputs.systemSuspended { return .pause }
    if inputs.pausedByUser { return .pause }
    if inputs.screensaverActive { return .play }
    switch inputs.mode {
    case .alwaysPlay:
      return .play
    case .stationary:
      return .pause
    case .automatic:
      if inputs.thermalCritical { return .pause }
      if inputs.pauseAllWhenAnyScreenCovered || inputs.powerConstrained {
        return inputs.screenOccluded || inputs.anyPlayableScreenCovered ? .pause : .play
      }
      return inputs.screenOccluded ? .pause : .play
    }
  }
}
