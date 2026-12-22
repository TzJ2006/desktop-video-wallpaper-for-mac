//
//  SharedWallpaperWindowManager+Content.swift
//  Desktop Video
//
//  显示 / 清除图片与视频壁纸、音量与缩放、按屏配置（ScreenConfig）的持久化与启动恢复、重新授权。
//  所有内容切换都遵循「先解析并校验新内容 → 建好新渲染器 → 再让会话替换（旧渲染器自行释放）」。
//

import AppKit
import AVKit
import UniformTypeIdentifiers

extension SharedWallpaperWindowManager {

  // MARK: - 访问权限 / 重新授权

  /// 应用历史/画廊条目前确保文件可访问：可访问直接返回；不可访问时**先**弹窗请求重新授权，
  /// 授权成功保存新书签并返回新 URL，用户取消返回 nil（调用方应据此放弃切换、保留当前壁纸）。
  /// 网络/远程 URL 始终视为可访问。仅供用户主动操作调用。
  func ensureAccessibleURL(_ url: URL, isVideo: Bool) -> URL? {
    if !url.isFileURL { return url }
    if MediaAccess.isAccessible(url) { return url }
    dlog("ensureAccessibleURL: \(url.lastPathComponent) inaccessible, requesting re-authorization")
    let allowedTypes: [UTType] = isVideo ? [.movie, .video] : [.image]
    guard let newURL = requestFileReaccess(for: url, allowedTypes: allowedTypes) else {
      dlog("ensureAccessibleURL: user cancelled re-authorization for \(url.lastPathComponent)")
      return nil
    }
    MediaAccess.saveURLBookmark(for: newURL)
    // 重新授权成功：清除缩略图负缓存，让画廊 / 历史立即重试
    ThumbnailGenerator.clearNegative(for: [url, newURL])
    return newURL
  }

  /// 用户主动触发：为需要重新授权的屏幕弹出文件选择面板，授权后重新加载该屏内容。
  /// 请求的是记下的不可用文件（`ScreenSession.unavailableURL`）：失败的可能是另一项（如连播的下一项），
  /// 此时旧内容仍在显示，不能按当前内容去请求。只能由用户操作调用，自动路径不得调用（会弹出模态面板）。
  func reauthorizeContent(for screen: NSScreen) {
    let sid = screen.dv_displayUUID
    let session = sessions[sid]
    guard let url = session?.unavailableURL ?? session?.renderer?.url
            ?? ScreenConfigStore.load(sid)?.lastContentURL else {
      dlog("reauthorizeContent: no known content for \(screen.dv_localizedName)")
      return
    }
    dlog("reauthorizeContent for \(screen.dv_localizedName) url=\(url.lastPathComponent)")
    let isVideo = MediaAccess.isVideo(url)
    guard let newURL = requestFileReaccess(for: url, allowedTypes: isVideo ? [.movie, .video] : [.image]) else {
      return
    }
    MediaAccess.saveURLBookmark(for: newURL)
    ThumbnailGenerator.clearNegative(for: [url, newURL])
    let scale = currentScaleMode(for: screen)
    if isVideo {
      showVideo(for: screen, url: newURL, scale: scale, volume: storedVolume(forScreenID: sid), allowReuse: false)
    } else {
      showImage(for: screen, url: newURL, scale: scale)
    }
  }

  /// 当文件因权限不足无法访问时，通过 NSOpenPanel 让用户重新选择以获取访问权限。
  /// allowedTypes 限定可选类型，避免把图片重选成视频（或反之）。模态面板：只能由用户主动操作的路径调用。
  private func requestFileReaccess(for url: URL, allowedTypes: [UTType]) -> URL? {
    dlog("requestFileReaccess: requesting user to re-authorize \(url.lastPathComponent)")
    let panel = NSOpenPanel()
    panel.directoryURL = url.deletingLastPathComponent()
    panel.allowedContentTypes = allowedTypes
    panel.allowsMultipleSelection = false
    panel.canChooseDirectories = false
    panel.message = L("The file requires re-authorization. Please select it again.")
    panel.prompt = L("Open")
    guard panel.runModal() == .OK, let newURL = panel.url else { return nil }
    return newURL
  }

  /// 媒体加载失败的统一处理：不弹窗，只记录日志；文件不可用（丢失 / 权限失效 / 所在卷已卸载）时
  /// 记下该 URL、把屏幕标记为「需重新授权」（卷重新挂载时自动重试，见 `retryUnavailableContent`），
  /// 并回调 onFailure（连播据此跳过该项）。重新授权只经 UI 按钮调用 `reauthorizeContent(for:)`。
  func handleMediaLoadFailure(
    forScreenID sid: String, url: URL, permissionProblem: Bool, onFailure: (() -> Void)?
  ) {
    let name = NSScreen.screen(forUUID: sid)?.dv_localizedName ?? sid
    if permissionProblem {
      errorLog("Media \(url.lastPathComponent) is missing or not readable on \(name); needs re-authorization")
      sessions[sid]?.unavailableURL = url
      notifyContentChanged()
    } else {
      errorLog("Media \(url.lastPathComponent) could not be loaded on \(name)")
    }
    onFailure?()
  }

  // MARK: - 查询

  /// 屏幕保存的（非全局静音覆盖的）音量：优先当前内容，其次持久化值，默认 1。
  /// 连播、画廊与历史切换内容时共用，全局静音只是输出覆盖，不应把 0 当作新内容的音量。
  func storedVolume(forScreenID sid: String) -> Float {
    if let volume = sessions[sid]?.renderer?.volume { return volume }
    return ScreenConfigStore.load(sid)?.volume ?? 1.0
  }

  /// 屏幕保存的视频播放倍速（优先当前视频渲染器，其次持久化配置，默认 1.0）。
  func storedPlaybackRate(forScreenID sid: String) -> Float {
    if let rate = sessions[sid]?.video?.playbackRate {
      return VideoRenderer.clampPlaybackRate(rate)
    }
    return VideoRenderer.clampPlaybackRate(ScreenConfigStore.load(sid)?.playbackRate ?? 1.0)
  }

  /// 某屏当前生效的缩放模式：优先取当前内容，其次取持久化值（从未保存过时为「填充」）。
  func currentScaleMode(for screen: NSScreen) -> WallpaperScaleMode {
    let sid = screen.dv_displayUUID
    return sessions[sid]?.renderer?.scale ?? WallpaperScaleMode.persisted(forScreenID: sid)
  }

  /// 某屏保存的配置（上次内容 URL / 类型、缩放、音量、最近的自定义百分比）。
  func savedConfig(forScreenID sid: String) -> ScreenConfig? {
    ScreenConfigStore.load(sid)
  }

  /// 卷挂载（或其它「文件可能又可用了」的时机）：重试标记为不可用、且不可用的正是该屏保存内容的屏幕。
  /// 连播管理的屏幕由连播自己在卷挂载时重试；用户手动选择失败的另一文件不自动切换过去。
  func retryUnavailableContent(reason: String) {
    for (sid, session) in sessions {
      guard let url = session.unavailableURL, let screen = NSScreen.screen(forUUID: sid),
            !SlideshowController.shared.isRunning(on: screen),
            let saved = ScreenConfigStore.load(sid)?.lastContentURL,
            MediaAccess.isSameMedia(saved, url) else { continue }
      guard MediaAccess.isAccessible(url) else {
        dlog("retry unavailable content on \(screen.dv_localizedName) (\(reason)): \(url.lastPathComponent) still unavailable")
        continue
      }
      dlog("retry unavailable content on \(screen.dv_localizedName) (\(reason)): \(url.lastPathComponent)")
      restoreFromBookmark(for: screen)
    }
  }

  /// 是否有任一屏幕保存过网页壁纸（启动时据此决定是否清理 WebKit 缓存）。
  static func hasPersistedWebWallpaper() -> Bool {
    let found = ScreenConfigStore.hasPersistedWebWallpaper()
    dlog("hasPersistedWebWallpaper=\(found)")
    return found
  }

  // MARK: - 装入内容

  /// 校验通过后让会话装入新内容：网页换成其它内容时先退出浏览模式；最后一个网页被替换时清理 WebKit 缓存。
  /// 这是所有内容装入的唯一入口，也是跟随镜像的钩子：该屏有跟随者时（在本轮主循环之后）把新内容镜像过去。
  func commitContent(_ content: ScreenSession.Content, to session: ScreenSession, screen: NSScreen) {
    if session.isBrowsing, session.web != nil {
      if case .web = content {} else { exitBrowseMode(for: screen) }
    }
    let hadWeb = session.web != nil
    session.replaceContent(with: content)
    session.unavailableURL = nil
    if hadWeb && session.web == nil { scheduleWebCacheClearIfIdle() }
    scheduleMirrorToFollowers(of: session.screenID)
  }

  // MARK: - 图片

  /// 显示图片：先解析并校验文件，在后台解码与降采样，成功后才替换旧内容；失败时旧内容保持不变。
  /// - Parameter onSettled: 本次请求结束时恰好调用一次（成功装入、失败，或被更新的请求作废），
  ///   在 `onFailure` 之后调用。启动恢复据此判断「所有屏幕的恢复尝试已结束」。
  func showImage(
    for screen: NSScreen, url: URL, scale: WallpaperScaleMode, record: Bool = true,
    onFailure: (() -> Void)? = nil, onSettled: (() -> Void)? = nil
  ) {
    dlog("show image \(url.lastPathComponent) on \(screen.dv_localizedName) scale=\(scale)")
    let session = session(for: screen)
    let sid = session.screenID
    ensureWallpaperController(for: screen)
    // 新的请求使更早发起的图片解码作废；旧内容在新图片解码成功前保持不动
    let generation = session.beginContentRequest()

    let access = MediaAccess.resolve(url)
    let readableURL = access.url
    if readableURL.isFileURL && !FileManager.default.isReadableFile(atPath: readableURL.path) {
      access.scope?.release()
      handleMediaLoadFailure(forScreenID: sid, url: url, permissionProblem: true, onFailure: onFailure)
      onSettled?()
      return
    }
    guard !readableURL.isFileURL || MediaAccess.isImage(readableURL) else {
      access.scope?.release()
      errorLog("Unsupported image type for \(readableURL.lastPathComponent)")
      onFailure?()
      onSettled?()
      return
    }

    let params = ImageRenderer.decodeParams(for: screen, scale: scale)
    Task { [weak self] in
      // 无论下面从哪条路径返回（装入 / 失败 / 作废），都结束本次请求
      defer { onSettled?() }
      // 解码与降采样在后台线程完成，主线程只负责装载视图
      let decoded = await Task.detached(priority: .userInitiated) {
        ImageRenderer.decodeImage(at: readableURL, params: params)
      }.value
      guard let self, self.sessions[sid] === session, session.contentGeneration == generation else {
        dlog("discard stale image decode for \(url.lastPathComponent) on screen \(sid)")
        access.scope?.release()
        return
      }
      guard let decoded, decoded.hasImage else {
        access.scope?.release()
        self.handleMediaLoadFailure(forScreenID: sid, url: url, permissionProblem: false, onFailure: onFailure)
        return
      }
      guard let screen = NSScreen.screen(forUUID: sid),
            let contentView = self.ensureWallpaperController(for: screen).window?.contentView else {
        access.scope?.release()
        onFailure?()
        return
      }
      // 图片没有音量，但要保留该屏幕已保存的音量，切回视频/网页（幻灯片、图库、历史）时沿用。
      let keptVolume = self.storedVolume(forScreenID: sid)
      let renderer = ImageRenderer(
        url: url, readableURL: readableURL, scope: access.scope, decoded: decoded, scale: scale,
        volume: keptVolume, frame: contentView.bounds, screenID: sid)
      dlog("image decoded \(url.lastPathComponent) original=\(decoded.originalSize) decodedMax=\(decoded.decodedMaxPixel)")
      self.commitContent(.image(renderer), to: session, screen: screen)
      // 用户主动设置新内容：清除该屏的人工暂停
      if record {
        session.pausedByUser = false
        HistoryStore.shared.record(url: url, contentType: "image", screenID: sid)
      }
      self.persistContent(url: url, type: .image, scale: scale, volume: keptVolume, screenID: sid, deferred: !record)
      // 可播放屏幕集合可能变化（图片替换了视频 / 网页）：重新评估所有屏幕
      self.applyPlaybackPolicyToAllScreens()
      self.notifyContentChanged()
      if record { SlideshowController.shared.userDidSetContent(forScreenID: sid) }
    }
  }

  // MARK: - 视频

  /// 为指定屏幕播放视频：直接从（安全作用域内的）文件流式播放。
  /// 先解析并校验新文件，校验通过后才替换旧内容；失败时旧内容与其访问权限保持不变。
  /// - Parameters:
  ///   - volume: 该屏保存的音量（全局静音只是输出覆盖，不应传 0 表示静音）。
  ///   - record: 是否用户主动设置（写历史、立即写配置、清除人工暂停并通知连播）。
  ///   - onReady: 播放器创建完成后回调（连播据此观察播放结束）。
  ///   - onFailure: 加载失败（含播放项 status 变为 .failed）时回调（连播据此跳过该项）。
  func showVideo(
    for screen: NSScreen, url: URL, scale: WallpaperScaleMode, volume: Float, allowReuse: Bool = true,
    loop: Bool = true, playbackRate: Float? = nil, record: Bool = true,
    onReady: (() -> Void)? = nil, onFailure: (() -> Void)? = nil
  ) {
    let session = session(for: screen)
    let sid = session.screenID
    session.reframe(to: screen, overlayFrame: Self.overlayFrame(for: screen.frame))
    // 全局静音时调用方可能传入 0（旧调用约定），此时沿用该屏保存的音量，避免把 0 写入持久化
    let volume = (AppState.shared.isGlobalMuted && volume == 0) ? storedVolume(forScreenID: sid) : volume
    let resolvedRate = VideoRenderer.clampPlaybackRate(playbackRate ?? storedPlaybackRate(forScreenID: sid))
    dlog("show video \(url.lastPathComponent) on \(screen.dv_localizedName) scale=\(scale) volume=\(volume) rate=\(resolvedRate) UID=\(sid)")

    // 快速路径：同屏同源时复用现有播放器（该视频已失败 / 文件不可用时不复用，重新打开文件）
    if allowReuse, !session.needsReauthorization, let video = session.video, video.url == url {
      dlog("reuse existing video player on same screen \(sid)")
      video.volume = volume
      video.applyScale(scale)
      video.applyPlaybackRate(resolvedRate)
      if record { session.pausedByUser = false }
      video.failureHandler = onFailure
      video.applyOutputVolume()
      session.applyPresentation()
      // 按当前播放策略应用播放/暂停（人工暂停优先；总是播放必定恢复）
      applyPlaybackPolicy(for: sid)
      if record { HistoryStore.shared.record(url: url, contentType: "video", screenID: sid) }
      notifyContentChanged()
      onReady?()
      if record { SlideshowController.shared.userDidSetContent(forScreenID: sid) }
      return
    }

    let access = MediaAccess.resolve(url)
    let playableURL = access.url
    if playableURL.isFileURL && !FileManager.default.isReadableFile(atPath: playableURL.path) {
      // 文件被移动 / 删除或权限丢失
      access.scope?.release()
      handleMediaLoadFailure(forScreenID: sid, url: url, permissionProblem: true, onFailure: onFailure)
      return
    }
    guard !playableURL.isFileURL || MediaAccess.isVideo(playableURL) else {
      access.scope?.release()
      errorLog("Unsupported video type for \(playableURL.lastPathComponent)")
      onFailure?()
      return
    }
    guard let contentView = ensureWallpaperController(for: screen).window?.contentView else {
      access.scope?.release()
      onFailure?()
      return
    }

    let renderer = VideoRenderer(
      url: url, playableURL: playableURL, scope: access.scope, scale: scale, volume: volume, loop: loop,
      playbackRate: resolvedRate, frame: contentView.bounds, screenID: sid)
    renderer.failureHandler = onFailure
    renderer.onReadyToPlay = { [weak self] in self?.applyPlaybackPolicy(for: sid) }
    renderer.onItemFailed = { [weak self, weak renderer] _ in
      // 回调到达时该屏可能已换内容：只处理仍是同一视频的失败
      guard let self, let renderer, self.sessions[sid]?.video === renderer else { return }
      // 播放中文件变得不可读（外置卷被卸载 / 文件被移走）：按「不可用」标记，卷挂载后自动重试
      let unavailable = !MediaAccess.isAccessible(url)
      self.handleMediaLoadFailure(
        forScreenID: sid, url: url, permissionProblem: unavailable, onFailure: renderer.takeFailureHandler())
    }
    commitContent(.video(renderer), to: session, screen: screen)
    if record { session.pausedByUser = false }
    // 观察 currentItem：循环副本切换时重挂状态 / 尺寸 / 音轨观察；就绪时再评估一次策略
    renderer.startObserving()

    if record { HistoryStore.shared.record(url: url, contentType: "video", screenID: sid) }
    persistContent(url: url, type: .video, scale: scale, volume: volume, screenID: sid, deferred: !record)
    // 播放只经统一策略开始；可播放屏幕集合可能变化：重新评估所有屏幕
    applyPlaybackPolicyToAllScreens()
    notifyContentChanged()
    onReady?()
    if record { SlideshowController.shared.userDidSetContent(forScreenID: sid) }
  }

  // MARK: - 清除

  /// 清除某屏壁纸：释放内容、移除壁纸窗口与遮挡检测 overlay（屏保检测 overlay 保留），
  /// 清除人工暂停与「需重新授权」，该屏退出连播。`purgeBookmark` 为 true 时同时删除该屏保存的配置。
  /// 跟随该屏的屏幕一并清除（每屏播放设置与跟随关系保留）。
  func clear(for screen: NSScreen, purgeBookmark: Bool = true) {
    dlog("clear content for \(screen.dv_localizedName) purge=\(purgeBookmark)")
    let sid = screen.dv_displayUUID
    let followers = ScreenSettingsStore.shared.followerIDs(ofScreenID: sid)
    if purgeBookmark { ScreenConfigStore.remove(sid) }
    if let session = sessions[sid] {
      // 取消尚未写入的连播配置，避免清除后又被写回
      session.pendingConfigSave?.cancel()
      session.pendingConfigSave = nil
      if session.isBrowsing { exitBrowseMode(for: screen) }
      let hadWeb = session.web != nil
      session.replaceContent(with: nil)
      session.removeWallpaperWindow()
      session.unavailableURL = nil
      session.pausedByUser = false
      if hadWeb { scheduleWebCacheClearIfIdle() }
    }
    // 该屏退出连播：否则待触发的图片计时 / 视频结束观察会推进并把内容重新放回被清除的屏幕
    SlideshowController.shared.screenDidClear(forScreenID: sid)
    // 根屏幕被清除：跟随者镜像为空（跟随者自己没有跟随者，不会递归）
    for follower in followers {
      guard let followerScreen = NSScreen.screen(forUUID: follower), sessions[follower]?.content != nil else { continue }
      dlog("clear follower \(followerScreen.dv_localizedName) with its leader")
      clear(for: followerScreen, purgeBookmark: purgeBookmark)
    }
    // 可播放屏幕集合变化：重新评估其余屏幕（如「任一被遮挡即暂停」）
    applyPlaybackPolicyToAllScreens()
    notifyContentChanged()
  }

  // MARK: - 音量 / 静音 / 缩放

  /// 全局静音：只作为输出覆盖，把所有视频 / 网页的输出音量置 0，不修改各屏保存的音量。
  func muteAllScreens() {
    dlog("mute all screens")
    applyOutputVolumeToAllScreens()
  }

  /// 取消全局静音：按各屏保存的音量重新应用输出音量。
  func restoreAllScreens() {
    dlog("restore all screens")
    applyOutputVolumeToAllScreens()
    notifyContentChanged()
  }

  private func applyOutputVolumeToAllScreens() {
    for session in sessions.values {
      session.renderer?.applyOutputVolume()
    }
  }

  /// 设置某屏保存的音量（持久化）并应用输出。音量 > 0 时取消全局静音
  /// （先写入新音量，再触发取消静音，使 restoreAllScreens 读到的是新值）。
  func setVolume(_ volume: Float, for screen: NSScreen) {
    dlog("set volume for \(screen.dv_localizedName) volume=\(volume)")
    let sid = screen.dv_displayUUID
    if let content = sessions[sid]?.content {
      switch content {
      case .video(let video):
        video.volume = volume
        video.applyOutputVolume()
        ScreenConfigStore.update(sid) { $0.volume = volume }
      case .web(let web):
        web.volume = volume
        // 通过注入脚本设置网页（含 iframe 与之后新建的媒体）的音量（全局静音时输出仍为 0）
        web.applyOutputVolume()
        persistContent(url: web.url, type: .web, scale: web.scale, volume: volume, screenID: sid, deferred: false)
      case .image:
        break
      }
      if volume > 0 && AppState.shared.isGlobalMuted {
        AppState.shared.isGlobalMuted = false
      }
    }
    notifyContentChanged()
  }

  /// 实时更新某屏的缩放模式：直接调整已有内容视图（无需重载媒体），持久化并通知界面刷新。
  func updateScaleMode(_ scale: WallpaperScaleMode, for screen: NSScreen) {
    let sid = screen.dv_displayUUID
    guard let session = sessions[sid], let renderer = session.renderer else { return }
    dlog("update scale mode \(scale) for \(screen.dv_localizedName)")
    // 图片放大超出已解码分辨率时由渲染器按需重新解码
    renderer.applyScale(scale)
    session.applyPresentation()
    scale.persist(forScreenID: sid)
    // 跟随者使用根屏幕的缩放（只应用、不写入跟随者自己的配置）
    for follower in ScreenSettingsStore.shared.followerIDs(ofScreenID: sid) {
      applyMirroredScale(scale, toScreenID: follower)
    }
    notifyContentChanged()
  }

  /// 设置某屏视频播放倍速：实时更新当前视频、持久化到 ScreenConfig 并同步给跟随者。
  func setPlaybackRate(_ rate: Float, for screen: NSScreen) {
    let sid = screen.dv_displayUUID
    let clamped = VideoRenderer.clampPlaybackRate(rate)
    dlog("set playbackRate \(clamped) for \(screen.dv_localizedName)")
    sessions[sid]?.video?.applyPlaybackRate(clamped)
    ScreenConfigStore.update(sid) { $0.playbackRate = clamped }
    for follower in ScreenSettingsStore.shared.followerIDs(ofScreenID: sid) {
      applyMirroredPlaybackRate(clamped, toScreenID: follower)
    }
    notifyContentChanged()
  }

  // MARK: - 持久化（ScreenConfig）

  /// 持久化某屏当前内容。连播（deferred）切换时延迟 3 秒写入且只保留最后一次；用户主动切换立即写入并取消待写项。
  /// 延迟写入只把内容字段（lastURL / lastType）合并进写入时的最新配置：期间用户调整的缩放 / 音量已各自持久化，
  /// 不能被切换时捕获的旧值覆盖。
  func persistContent(
    url: URL, type: ContentType, scale: WallpaperScaleMode, volume: Float?, screenID sid: String, deferred: Bool
  ) {
    let session = sessions[sid]
    session?.pendingConfigSave?.cancel()
    session?.pendingConfigSave = nil
    guard deferred, let session else {
      saveContentConfig(url: url, type: type, scale: scale, volume: volume, screenID: sid)
      return
    }
    let work = DispatchWorkItem { [weak self, weak session] in
      MainActor.assumeIsolated {
        session?.pendingConfigSave = nil
        guard NSScreen.screen(forUUID: sid) != nil else { return }
        self?.saveContentConfig(url: url, type: type, scale: nil, volume: nil, screenID: sid)
      }
    }
    session.pendingConfigSave = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.deferredConfigSaveDelay, execute: work)
  }

  /// 写入某屏配置：缩放 / 音量只在有值时写入（延迟写入传 nil，只合并内容字段）；文件内容先创建
  /// per-URL 安全作用域书签，创建失败（沙盒内非安全作用域书签重启后无法再访问）时保留原有的上次内容与书签不变。
  private func saveContentConfig(
    url: URL, type: ContentType, scale: WallpaperScaleMode?, volume: Float?, screenID sid: String
  ) {
    dlog("save config for \(sid) url=\(url.lastPathComponent) scale=\(String(describing: scale)) volume=\(String(describing: volume))")
    let bookmarked = url.isFileURL ? MediaAccess.saveURLBookmark(for: url) : true
    if !bookmarked {
      errorLog("Failed to create security-scoped bookmark for \(url.lastPathComponent); keeping existing saved content")
    }
    let kind: ScreenConfig.ContentKind
    switch type {
    case .video: kind = .video
    case .image: kind = .image
    case .web: kind = .web
    }
    ScreenConfigStore.update(sid) { $0.mergeSave(url: bookmarked ? url : nil, kind: kind, scale: scale, volume: volume) }
  }

  // MARK: - 视频播放方式（连播经此使用，不直接接触播放器）

  /// 该屏视频是否循环播放；没有视频时为 nil。
  func isVideoLooping(forScreenID sid: String) -> Bool? {
    sessions[sid]?.video?.isLooping
  }

  /// 在循环与单次播放之间转换该屏视频（不重建资源），随后按统一策略重新应用播放状态。
  func setVideoLooping(_ loop: Bool, forScreenID sid: String) {
    guard let video = sessions[sid]?.video, video.isLooping != loop else { return }
    video.setLooping(loop)
    applyPlaybackPolicy(for: sid)
  }

  /// 设置该屏当前视频的事件回调（nil 移除）：单次播放播完、播放失败（失败回调与 `showVideo` 的 onFailure
  /// 是同一个槽位，渲染器只上报一次、管理器只取出调用一次）。只作用于当前视频渲染器，内容替换后自然失效。
  func setVideoHandlers(forScreenID sid: String, onEnd: (() -> Void)?, onFailure: (() -> Void)?) {
    guard let video = sessions[sid]?.video else { return }
    video.onItemDidPlayToEnd = onEnd
    video.failureHandler = onFailure
  }

  /// 该屏单次视频是否已播完停在末帧。
  func videoHasReachedEnd(forScreenID sid: String) -> Bool {
    sessions[sid]?.video?.hasReachedEnd ?? false
  }

  /// 该屏视频回到开头，再经统一策略恢复播放（人工暂停 / 遮挡 / 挂起均在其中判断）。
  /// 返回 false 表示该屏没有视频。
  @discardableResult
  func restartVideoFromBeginning(forScreenID sid: String) -> Bool {
    guard let video = sessions[sid]?.video else { return false }
    video.restartFromBeginning { [weak self, weak video] in
      guard let self, let video, self.sessions[sid]?.video === video else { return }
      self.applyPlaybackPolicy(for: sid)
    }
    return true
  }

  // MARK: - 启动恢复

  /// 启动时恢复所有屏幕保存的内容（自动路径，失败不弹窗）。
  /// - Parameter completion: 每块屏幕的恢复尝试都结束后（成功或失败；图片包括后台解码完成）在主线程调用一次。
  ///   没有任何屏幕需要恢复时同步调用。
  func restoreFromBookmark(completion: (() -> Void)? = nil) {
    dlog("restore from bookmark")
    let screens = NSScreen.screens
    // 先置为「屏幕数 + 1」，循环结束后再减去占位的 1：同步结束的屏幕不会让计数提前归零
    var pending = screens.count + 1
    let finishOne = {
      pending -= 1
      guard pending == 0 else { return }
      dlog("restore from bookmark finished for \(screens.count) screen(s)")
      completion?()
    }
    for screen in screens {
      restoreFromBookmark(for: screen, onSettled: finishOne)
    }
    finishOne()
  }

  /// 恢复指定屏幕保存的内容（自动路径，失败不弹窗，只标记需重新授权）。
  /// 文件访问统一经 `MediaAccess.resolve`（per-URL 书签）在各渲染器中解析。
  /// - Parameter onSettled: 恢复尝试结束时恰好调用一次：视频 / 网页在装入（或失败）后同步调用，
  ///   图片在后台解码结束后调用；没有保存内容时立即调用。
  func restoreFromBookmark(for screen: NSScreen, onSettled: (() -> Void)? = nil) {
    dlog("restoreFromBookmark \(screen.dv_localizedName)")
    let sid = screen.dv_displayUUID
    guard let config = ScreenConfigStore.load(sid), let url = config.lastContentURL else {
      onSettled?()
      return
    }
    // 从未保存过缩放时默认「填充」（与 WallpaperScaleMode.persisted 一致）
    let scale = config.scale ?? .fill
    let volume = config.volume ?? 1.0
    var kind = config.lastType ?? .unknown
    if kind == .unknown {
      kind = !url.isFileURL ? .web : MediaAccess.isVideo(url) ? .video : MediaAccess.isImage(url) ? .image : .unknown
    }
    switch kind {
    case .video:
      dlog("restoring video \(url.lastPathComponent) on \(screen.dv_localizedName)")
      showVideo(for: screen, url: url, scale: scale, volume: volume, playbackRate: config.playbackRate, record: false)
      onSettled?()
    case .image:
      dlog("restoring image \(url.lastPathComponent) on \(screen.dv_localizedName)")
      showImage(for: screen, url: url, scale: scale, record: false, onSettled: onSettled)
    case .web:
      dlog("restoring web \(url.absoluteString) on \(screen.dv_localizedName)")
      showWeb(for: screen, url: url, volume: volume, record: false)
      onSettled?()
    case .unknown:
      dlog("restore: unsupported media type for \(url.lastPathComponent)")
      onSettled?()
    }
  }
}
