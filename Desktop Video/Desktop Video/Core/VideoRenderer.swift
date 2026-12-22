//
//  VideoRenderer.swift
//  Desktop Video
//
//  视频壁纸：直接以 AVURLAsset 从（安全作用域内的）文件流式播放，不读入内存、不复制临时文件。
//  循环播放使用空队列 AVQueuePlayer + AVPlayerLooper；单次播放（连播）只有一个条目，播完停在末帧。
//  两种方式可经 `setLooping(_:)` 互相转换（复用同一 asset、播放器与视图，不重建资源）。
//  条目级事件（播完 / 失败 / 就绪）由渲染器自己观察 currentItem 后挂接，与条目何时出现无关，
//  外部（管理器 / 连播）只通过回调使用，不直接接触播放器队列。
//  渲染器持有安全作用域直到 invalidate（AVFoundation 按需读取文件，访问必须在播放器存活期间保持）。
//

import AVFoundation
import AVKit

@MainActor
final class VideoRenderer: WallpaperRenderer {
  /// 视频播放项的前向缓冲时长（秒）：本地文件无需大缓冲，限制解码预读以降低内存与功耗。
  static let forwardBufferDuration: TimeInterval = 4
  /// 支持的视频播放倍速列表。
  static let supportedPlaybackRates: [Float] = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 2.0]

  /// 将播放倍速限制在安全范围内（非有限值回退为 1.0）。
  static func clampPlaybackRate(_ rate: Float) -> Float {
    guard rate.isFinite else { return 1.0 }
    return min(max(rate, 0.25), 2.0)
  }

  let url: URL
  let screenID: String
  private(set) var scale: WallpaperScaleMode
  var volume: Float
  private(set) var playbackRate: Float
  var contentType: SharedWallpaperWindowManager.ContentType { .video }
  var isPlayable: Bool { true }
  var view: NSView { container }

  let player: AVQueuePlayer
  /// 所有条目共用的资源（循环副本 / 单次条目都由它创建，转换播放方式时不重建）
  private let asset: AVURLAsset
  private var looper: AVPlayerLooper?
  let playerView: AVPlayerView
  let container: ScalingContainerView
  private var scope: SecurityScopedAccess?

  /// 是否循环播放（false = 单次播放，播完停在末帧并回调 `onItemDidPlayToEnd`）
  private(set) var isLooping: Bool

  /// currentItem 观察：循环时 AVPlayerLooper 切换副本，需随之重挂条目级观察
  private var currentItemObservation: NSKeyValueObservation?
  /// 当前播放项的条目级观察（状态 / presentationSize / 音轨）
  private var itemObservations: [NSKeyValueObservation] = []
  /// 当前播放项的播完 / 播放失败通知观察
  private var itemNotificationTokens: [NSObjectProtocol] = []
  private var invalidated = false
  /// 失败已上报（每个渲染器只上报一次，status 与 FailedToPlayToEndTime 可能同时到达）
  private var didReportFailure = false

  /// 自动路径传入的失败回调（`onItemFailed` 触发时由管理器取出调用一次）。
  var failureHandler: (() -> Void)?
  /// 播放项失败（状态 .failed 或 FailedToPlayToEndTime；每个渲染器最多一次）。
  var onItemFailed: ((_ message: String?) -> Void)?
  /// 单次播放的条目播放到结尾（循环播放时不回调）。
  var onItemDidPlayToEnd: (() -> Void)?
  /// 播放项就绪（管理器据此重新应用播放策略）。
  var onReadyToPlay: (() -> Void)?

  /// - Parameters:
  ///   - playableURL: 实际读取的 URL（书签可能解析到移动后的位置）
  ///   - scope: 已启动的安全作用域，渲染器负责在 invalidate 时释放
  init(
    url: URL, playableURL: URL, scope: SecurityScopedAccess?, scale: WallpaperScaleMode, volume: Float,
    loop: Bool, playbackRate: Float = 1.0, frame: CGRect, screenID: String
  ) {
    self.url = url
    self.scope = scope
    self.scale = scale
    self.volume = volume
    self.playbackRate = Self.clampPlaybackRate(playbackRate)
    self.screenID = screenID
    self.isLooping = loop

    // 直接以文件 URL 创建资源：AVFoundation 自行按需读取缓冲
    asset = AVURLAsset(url: playableURL, options: [AVURLAssetPreferPreciseDurationAndTimingKey: false])
    player = AVQueuePlayer()
    player.defaultRate = self.playbackRate
    player.automaticallyWaitsToMinimizeStalling = false
    // 壁纸不应阻止显示器休眠，也不应投放到外部播放设备
    player.preventsDisplaySleepDuringVideoPlayback = false
    player.allowsExternalPlayback = false

    playerView = AVPlayerView(frame: frame)
    playerView.player = player
    playerView.controlsStyle = .none
    // 不发布到「正在播放」/ 不抢占媒体键
    playerView.updatesNowPlayingInfoCenter = false
    // 等比适应；「填充」时由 ScalingContainerView 切换为 .resizeAspectFill。
    playerView.videoGravity = .resizeAspect
    playerView.allowsVideoFrameAnalysis = false
    container = ScalingContainerView(content: playerView)
    container.frame = frame
    container.scaleMode = scale

    if loop {
      startLooper(continuingCurrentItem: false)
    } else {
      enqueueSingleItem(at: nil)
    }
  }

  private func makeItem() -> AVPlayerItem {
    let item = AVPlayerItem(asset: asset)
    item.preferredForwardBufferDuration = Self.forwardBufferDuration
    return item
  }

  /// 单次播放：队列中只有一个条目，播完停在末帧（避免切换间隙黑屏）。
  private func enqueueSingleItem(at time: CMTime?) {
    player.actionAtItemEnd = .pause
    let item = makeItem()
    player.insert(item, after: nil)
    if let time, time.isNumeric, time.seconds > 0 {
      item.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero, completionHandler: nil)
    }
  }

  /// 循环播放：AVPlayerLooper 要求模板项不预先入队，由 looper 插入副本。
  /// `continuingCurrentItem` 为 true 时保留当前单次条目继续播放，循环副本排在它之后（无缝衔接）。
  private func startLooper(continuingCurrentItem: Bool) {
    let template = makeItem()
    if continuingCurrentItem {
      looper = AVPlayerLooper(
        player: player, templateItem: template, timeRange: .invalid,
        existingItemsOrdering: .loopingItemsFollowExistingItems)
    } else {
      looper = AVPlayerLooper(player: player, templateItem: template)
    }
  }

  // MARK: - 播放方式

  /// 在循环与单次播放之间转换，复用同一 asset、播放器与视图（不重建资源、不更换视图）。
  /// - 循环 → 单次：停止循环，以同一 asset 的单个条目接着当前进度播放，播完停在末帧并回调 `onItemDidPlayToEnd`；
  /// - 单次 → 循环：当前条目尚未播完时继续播放并在其后无缝接上循环；已播完（停在末帧）则从头开始循环。
  /// 播放 / 暂停不在这里决定：调用方之后应经统一播放策略重新应用（`applyPlaybackPolicy(for:)`）。
  func setLooping(_ loop: Bool) {
    guard !invalidated, loop != isLooping else { return }
    isLooping = loop
    if loop {
      let atEnd = player.currentItem.map(Self.hasReachedEnd) ?? true
      if atEnd { player.removeAllItems() }
      startLooper(continuingCurrentItem: !atEnd)
      dlog("video on screen \(screenID) converted to looping (continue=\(!atEnd))")
    } else {
      let time = player.currentItem?.currentTime()
      let wasPlaying = player.rate != 0
      looper?.disableLooping()
      looper = nil
      player.pause()
      player.removeAllItems()
      enqueueSingleItem(at: time)
      if wasPlaying {
        player.defaultRate = playbackRate
        player.play()
      }
      dlog("video on screen \(screenID) converted to play-once")
    }
  }

  /// 单次播放的条目是否已播放到结尾（停在末帧）。循环播放时恒为 false。
  var hasReachedEnd: Bool {
    guard !isLooping, let item = player.currentItem else { return false }
    return Self.hasReachedEnd(item)
  }

  /// 从头重新播放（单项连播列表循环时复用当前播放器）；seek 完成后在主线程回调。
  func restartFromBeginning(completion: @escaping @MainActor () -> Void) {
    guard !invalidated else { return }
    player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero) { _ in
      Task { @MainActor in completion() }
    }
  }

  private static func hasReachedEnd(_ item: AVPlayerItem) -> Bool {
    let duration = item.duration
    guard duration.isNumeric, duration.seconds > 0 else { return false }
    return item.currentTime().seconds >= duration.seconds - 0.05
  }

  // MARK: - 观察

  /// 开始观察 currentItem（带 .initial），并按当前音量设置音轨。装入会话后调用。
  /// 条目在之后才出现（looper 尚未插入副本）时，KVO 会在出现时再挂接条目级观察。
  func startObserving() {
    currentItemObservation = player.observe(\.currentItem, options: [.initial, .new]) { [weak self] _, _ in
      Task { @MainActor [weak self] in
        self?.attachItemObservations()
      }
    }
    applyOutputVolume()
  }

  /// 为当前播放项挂上状态（失败 / 就绪）、presentationSize（自定义缩放）、音轨（静音时停用解码）
  /// 以及播完 / 播放失败通知的观察。
  private func attachItemObservations() {
    guard !invalidated else { return }
    itemObservations.forEach { $0.invalidate() }
    itemObservations = []
    itemNotificationTokens.forEach { NotificationCenter.default.removeObserver($0) }
    itemNotificationTokens = []
    guard let item = player.currentItem else { return }
    if item.preferredForwardBufferDuration != Self.forwardBufferDuration {
      item.preferredForwardBufferDuration = Self.forwardBufferDuration
    }
    let status = item.observe(\.status, options: [.initial, .new]) { [weak self] observedItem, _ in
      let itemStatus = observedItem.status
      let message = observedItem.error?.localizedDescription
      Task { @MainActor [weak self] in
        self?.handleItemStatus(itemStatus, error: message)
      }
    }
    let size = item.observe(\.presentationSize, options: [.initial, .new]) { [weak self] observedItem, _ in
      let presentationSize = observedItem.presentationSize
      Task { @MainActor [weak self] in
        self?.applyPresentationSize(presentationSize)
      }
    }
    let tracks = item.observe(\.tracks, options: [.initial, .new]) { [weak self] _, _ in
      Task { @MainActor [weak self] in
        self?.applyOutputVolume()
      }
    }
    itemObservations = [status, size, tracks]

    let center = NotificationCenter.default
    itemNotificationTokens.append(center.addObserver(
      forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.handleItemDidPlayToEnd() }
    })
    itemNotificationTokens.append(center.addObserver(
      forName: .AVPlayerItemFailedToPlayToEndTime, object: item, queue: .main
    ) { [weak self] note in
      let message = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
      MainActor.assumeIsolated { self?.reportFailure(message) }
    })
    // 单次条目可能在观察挂上之前就已播完（极短视频）：补一次播完回调
    if hasReachedEnd { handleItemDidPlayToEnd() }
  }

  private func handleItemStatus(_ status: AVPlayerItem.Status, error: String?) {
    guard !invalidated else { return }
    switch status {
    case .failed:
      reportFailure(error)
    case .readyToPlay:
      onReadyToPlay?()
    default:
      break
    }
  }

  /// 失败只上报一次（多路来源：条目状态、FailedToPlayToEndTime、循环副本）。
  private func reportFailure(_ message: String?) {
    guard !invalidated, !didReportFailure else { return }
    didReportFailure = true
    errorLog("Video playback failed for \(url.lastPathComponent): \(message ?? "unknown error")")
    onItemFailed?(message)
  }

  private func handleItemDidPlayToEnd() {
    guard !invalidated, !isLooping else { return }
    dlog("play-once video reached its end on screen \(screenID)")
    onItemDidPlayToEnd?()
  }

  /// 视频解码就绪后回填原始尺寸（presentationSize），供自定义缩放计算 frame。
  private func applyPresentationSize(_ size: CGSize) {
    guard !invalidated, size.width > 0, size.height > 0 else { return }
    if container.contentSize != size {
      container.contentSize = size
      container.layoutSubtreeIfNeeded()
    }
  }

  /// 取出并清除自动路径的失败回调（只调用一次）。
  func takeFailureHandler() -> (() -> Void)? {
    defer { failureHandler = nil }
    return failureHandler
  }

  func applyScale(_ scale: WallpaperScaleMode) {
    self.scale = scale
    container.scaleMode = scale
    container.layoutSubtreeIfNeeded()
  }

  /// 更新视频播放倍速；若正在播放则立即生效，否则更新 defaultRate 供恢复时使用。
  func applyPlaybackRate(_ rate: Float) {
    guard !invalidated else { return }
    let clamped = Self.clampPlaybackRate(rate)
    playbackRate = clamped
    player.defaultRate = clamped
    if player.rate != 0 {
      player.rate = clamped
    }
    dlog("video playbackRate set to \(clamped) on screen \(screenID)")
  }

  /// 有效输出音量：全局静音时为 0（仅输出覆盖，不改保存的音量），否则为保存的音量。
  /// 音量为 0 时静音并停用音轨（不再解码音频、不占用音频设备），大于 0 时恢复音轨。
  func applyOutputVolume() {
    guard !invalidated else { return }
    let output: Float = AppState.shared.isGlobalMuted ? 0 : volume
    applyOutput(volume: output)
  }

  /// 直接设置输出音量（拖动滑块时的实时预览，不改保存值）。
  func previewOutput(volume output: Float) {
    player.volume = output
    player.isMuted = output == 0
  }

  private func applyOutput(volume output: Float) {
    if player.volume != output { player.volume = output }
    let muted = output == 0
    if player.isMuted != muted { player.isMuted = muted }
    guard let item = player.currentItem else { return }
    for track in item.tracks where track.assetTrack?.mediaType == .audio && track.isEnabled == muted {
      track.isEnabled = !muted
      dlog("audio track \(muted ? "disabled" : "enabled") on screen \(screenID)")
    }
  }

  /// 按策略结果暂停 / 播放；返回播放器速率是否实际变化。
  /// 单次播放已播完（停在末帧）时不再 play，等待连播切换或转为循环。
  @discardableResult
  func applyPaused(_ paused: Bool) -> Bool {
    guard !invalidated else { return false }
    if paused {
      guard player.rate != 0 else { return false }
      player.pause()
      return true
    }
    guard player.rate == 0, player.currentItem != nil || looper != nil, !hasReachedEnd else { return false }
    player.defaultRate = playbackRate
    player.play()
    return true
  }

  /// 停止播放并释放播放器、循环器、队列中的全部副本、条目观察与安全作用域。
  func invalidate() {
    guard !invalidated else { return }
    invalidated = true
    currentItemObservation?.invalidate()
    currentItemObservation = nil
    itemObservations.forEach { $0.invalidate() }
    itemObservations = []
    itemNotificationTokens.forEach { NotificationCenter.default.removeObserver($0) }
    itemNotificationTokens = []
    looper?.disableLooping()
    looper = nil
    player.pause()
    // 移除 looper 预先排队的全部副本，及时释放旧资源
    player.removeAllItems()
    playerView.player = nil
    container.removeFromSuperview()
    failureHandler = nil
    onItemFailed = nil
    onItemDidPlayToEnd = nil
    onReadyToPlay = nil
    // 先停播放器，再释放其文件的安全作用域
    scope?.release()
    scope = nil
    dlog("video renderer invalidated on screen \(screenID)")
  }
}
