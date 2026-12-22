//
//  SharedWallpaperWindowManager+Web.swift
//  Desktop Video
//
//  网页壁纸的显示、导航事件转发（来自 WebNavigationHandler）、暂停 / 快照入口与浏览模式。
//  网页本身的状态（冻结、重试、错误页、崩溃重载）都在 `WebRenderer` 中。
//

import AppKit
import WebKit

extension SharedWallpaperWindowManager {

  // MARK: - 显示

  /// 显示网页壁纸。`record` 为 true 表示用户主动设置（写历史、清除人工暂停并通知连播）；
  /// 启动恢复 / 重连等自动路径传 false。
  func showWeb(for screen: NSScreen, url: URL, volume: Float = 1.0, record: Bool = true) {
    let sid = screen.dv_displayUUID
    dlog("show web \(url.absoluteString) on \(screen.dv_localizedName) record=\(record)")
    let session = session(for: screen)
    guard let contentView = ensureWallpaperController(for: screen).window?.contentView else { return }

    let scale = WallpaperScaleMode.persisted(forScreenID: sid)
    let renderer = WebRenderer(url: url, scale: scale, volume: volume, frame: contentView.bounds, screenID: sid)
    renderer.isSystemSuspended = { [weak self] in self?.isSystemSuspended ?? false }
    // 替换旧内容（视频 / 图片 / 旧网页由各自渲染器释放，旧文件的安全作用域随之释放）
    commitContent(.web(renderer), to: session, screen: screen)
    // 先装好控制脚本（音量 / 静音 / 滚动条），再开始加载，首个文档即从正确状态开始
    renderer.load()
    // 诊断：每个网页壁纸对应一个 WKWebView；WebKit 会再为每个 view 派生独立沙盒辅助进程。
    dlog("active webViews: \(sessions.values.filter { $0.web != nil }.count) screen(s) with web wallpaper")

    if record {
      session.pausedByUser = false
      HistoryStore.shared.record(url: url, contentType: "web", screenID: sid)
    }
    persistContent(url: url, type: .web, scale: scale, volume: volume, screenID: sid, deferred: false)
    // 可播放屏幕集合可能变化：重新评估所有屏幕（新网页在加载完成后还会再评估一次）
    applyPlaybackPolicyToAllScreens()
    notifyContentChanged()
    if record { SlideshowController.shared.userDidSetContent(forScreenID: sid) }
  }

  /// 按 WKWebView 反查会话。
  private func webSession(for webView: WKWebView) -> ScreenSession? {
    sessions.values.first { $0.web?.webView === webView }
  }

  // MARK: - 导航事件（WebNavigationHandler 调用）

  /// 页面加载完成后应用音量、缩放与播放策略，并在需要时冻结渲染。
  func applyWebSettings(for webView: WKWebView) {
    guard let session = webSession(for: webView), let web = session.web else { return }
    web.didFinishNavigation()
    // 按当前播放策略应用播放/暂停（人工暂停保持暂停）
    applyPlaybackPolicy(for: session.screenID)
    web.refreshFreezeAfterLoad()
    refreshUIState(session.screenID)
  }

  /// 主框架导航已提交：真实页面提交时清除错误页标记，并通知界面（预览据此重新取快照）。
  func webDidCommitNavigation(_ webView: WKWebView) {
    guard let web = webSession(for: webView)?.web, web.didCommitNavigation() else { return }
    notifyContentChanged()
  }

  /// 主框架加载失败：显示错误页，必要时安排重试。
  func handleWebLoadFailure(_ webView: WKWebView, error: NSError) {
    guard let session = webSession(for: webView), let web = session.web else { return }
    let wasShowingErrorPage = web.isShowingErrorPage
    web.handleLoadFailure(error)
    if wasShowingErrorPage {
      refreshUIState(session.screenID)
    } else {
      // 刚切到错误页：与「真实页面重新提交」对称地通知界面（预览据此丢弃旧快照）；重试失败不重复通知
      notifyContentChanged()
    }
  }

  /// 内容进程被终止：按退避重载。
  func handleWebContentProcessTerminated(_ webView: WKWebView) {
    webSession(for: webView)?.web?.handleContentProcessTerminated()
  }

  /// 某 WKWebView 所在屏幕是否处于浏览模式（供 UI 代理决定是否打开新窗口请求）。
  func isBrowsing(_ webView: WKWebView) -> Bool {
    webSession(for: webView)?.isBrowsing ?? false
  }

  // MARK: - 状态 / 暂停 / 快照

  /// 网页暂停 / 恢复的唯一执行点（由播放策略 / 人工暂停 / 系统挂起调用，自身不做策略判断）。
  /// 浏览模式下页面由用户操作：仅人工暂停与系统挂起会挂起媒体，且从不冻结视图。返回挂起状态是否变化。
  @discardableResult
  func setWebPaused(_ paused: Bool, forScreenID sid: String) -> Bool {
    guard let session = sessions[sid], let web = session.web else { return false }
    let effective = paused && (!session.isBrowsing || isSystemSuspended || session.pausedByUser)
    return web.setMediaSuspended(effective)
  }

  /// 截取某屏正在运行的网页壁纸画面（供 UI 预览）；暂停冻结时直接返回快照。completion 在主线程调用。
  func webSnapshot(forScreenID sid: String, completion: @escaping @MainActor (NSImage?) -> Void) {
    dlog("web snapshot requested for screen \(sid)")
    guard let web = sessions[sid]?.web else {
      completion(nil)
      return
    }
    web.snapshot(completion: completion)
  }

  /// 更新某屏当前离线壁纸包的 Lively 参数并持久化。
  func applyLivelyProperty(name: String, value: LivelyPropertyValue, forScreenID sid: String) {
    guard let web = sessions[sid]?.web else { return }
    web.applyLivelyProperty(name: name, value: value)
  }

  /// 将某屏当前离线壁纸包的 Lively 参数恢复默认值。
  func resetLivelyProperties(forScreenID sid: String) {
    guard let web = sessions[sid]?.web else { return }
    web.resetLivelyProperties()
  }

  /// 获取某屏当前离线壁纸包的参数文档（无参数返回 nil）。
  func livelyProperties(forScreenID sid: String) -> LivelyPropertiesDocument? {
    sessions[sid]?.web?.livelyProperties
  }

  // MARK: - WebKit 缓存

  /// 清理网页壁纸 WebView 留下的持久化 HTTP 缓存（网络 / 磁盘 / 离线缓存），保留 cookies 与 localStorage，
  /// 以便浏览模式登录态可跨启动保留。在 App 启动时与最后一个网页壁纸被移除时调用。
  static func clearWebCache() {
    let cacheTypes: Set<String> = [
      WKWebsiteDataTypeDiskCache,
      WKWebsiteDataTypeMemoryCache,
      WKWebsiteDataTypeFetchCache,
      WKWebsiteDataTypeOfflineWebApplicationCache,
    ]
    WKWebsiteDataStore.default().removeData(ofTypes: cacheTypes, modifiedSince: .distantPast) {
      dlog("cleared WebKit cache (\(cacheTypes.count) types)")
    }
  }

  /// 已不再有任何网页壁纸时清缓存。延迟一拍再判空，以区分「替换网页壁纸」与「真正移除最后一个网页壁纸」。
  func scheduleWebCacheClearIfIdle() {
    guard !sessions.values.contains(where: { $0.web != nil }) else { return }
    DispatchQueue.main.async { [weak self] in
      MainActor.assumeIsolated {
        guard let self, !self.sessions.values.contains(where: { $0.web != nil }) else { return }
        Self.clearWebCache()
      }
    }
  }

  // MARK: - 浏览模式

  /// 进入浏览模式：网页壁纸窗口升到普通层并可交互；停止自动重试、显示滚动条，按浏览状态重新应用播放。
  func enterBrowseMode(for screen: NSScreen) {
    let sid = screen.dv_displayUUID
    guard let session = sessions[sid], session.web != nil else { return }
    session.setBrowsing(true)
    applyPlaybackPolicy(for: sid)
    session.applyPresentation()
    session.window?.orderBack(nil)
    installBrowseEscMonitor()
    if let contentView = session.window?.contentView {
      showBrowseToast(in: contentView)
    }
    // 浏览模式下网页壁纸窗口升到 .normal 层，主控制窗口需浮于其上以便随时操作。
    AppDelegate.shared?.refreshMainWindowLevelForBrowseMode()
    dlog("enter browse mode for \(screen.dv_localizedName)")
    notifyContentChanged()
  }

  /// 退出浏览模式：关闭进行中的全屏媒体呈现、恢复壁纸窗口呈现与 overlay 次序，再按策略收敛播放。
  func exitBrowseMode(for screen: NSScreen) {
    let sid = screen.dv_displayUUID
    guard let session = sessions[sid] else { return }
    session.setBrowsing(false)
    session.applyPresentation()
    removeBrowseEscMonitorIfIdle()
    // 恢复 overlay 窗口顺序
    session.occlusionOverlay?.orderFront(nil)
    AppDelegate.shared?.refreshMainWindowLevelForBrowseMode()
    // 窗口层级恢复后重新应用播放策略：浏览期间用户启动的媒体按当前模式 / 遮挡 / 人工暂停收敛
    applyPlaybackPolicy(for: sid)
    dlog("exit browse mode for \(screen.dv_localizedName)")
    notifyContentChanged()
  }

  func exitAllBrowseModes() {
    for (sid, session) in sessions where session.isBrowsing {
      if let screen = NSScreen.screen(forUUID: sid) {
        exitBrowseMode(for: screen)
      } else {
        session.setBrowsing(false)
        session.applyPresentation()
      }
    }
    // 屏幕对象已不存在的屏幕未经 exitBrowseMode：此处兜底移除 ESC 监听并恢复主窗口层级
    removeBrowseEscMonitorIfIdle()
    AppDelegate.shared?.refreshMainWindowLevelForBrowseMode()
  }

  private func showBrowseToast(in contentView: NSView) {
    let toast = NSTextField(labelWithString: L("EnterBrowseToast"))
    toast.font = .systemFont(ofSize: 16, weight: .medium)
    toast.textColor = .white
    toast.backgroundColor = NSColor.black.withAlphaComponent(0.6)
    toast.isBezeled = false
    toast.drawsBackground = true
    toast.alignment = .center
    toast.wantsLayer = true
    toast.layer?.cornerRadius = 8
    toast.sizeToFit()
    toast.frame.size.width += 24
    toast.frame.size.height += 12
    toast.frame.origin = CGPoint(
      x: (contentView.bounds.width - toast.frame.width) / 2,
      y: contentView.bounds.height - toast.frame.height - 40)
    toast.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
    contentView.addSubview(toast)
    DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
      NSAnimationContext.runAnimationGroup({ context in
        context.duration = 0.5
        toast.animator().alphaValue = 0
      }, completionHandler: {
        toast.removeFromSuperview()
      })
    }
  }

  /// 按事件所在窗口找到处于浏览模式的会话：壁纸窗口本身，或网页元素全屏时 WebKit 的全屏窗口。
  private func browsingSession(for window: NSWindow?) -> ScreenSession? {
    guard let window else { return nil }
    return sessions.values.first { session in
      session.isBrowsing && (session.window === window || session.web?.webView.window === window)
    }
  }

  private func installBrowseEscMonitor() {
    guard browseEventMonitor == nil else { return }
    browseEventMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard event.keyCode == 53 else { return event }  // 仅处理 ESC
      let window = event.window
      let timestamp = event.timestamp
      let consumed = MainActor.assumeIsolated {
        self?.handleBrowseEsc(window: window, timestamp: timestamp) ?? false
      }
      return consumed ? nil : event
    }
  }

  /// 处理一次 ESC；返回 true 表示已用于退出浏览模式（吞掉事件）。
  /// 只处理发往浏览中壁纸窗口的 ESC；主窗口等其它窗口的 ESC 原样放行且不计时。
  /// 双击 ESC 退出浏览模式：首个 ESC 透传给网页（如退出网页全屏），间隔内的第二个 ESC 才退出。
  private func handleBrowseEsc(window: NSWindow?, timestamp now: TimeInterval) -> Bool {
    guard let session = browsingSession(for: window),
          let screen = NSScreen.screen(forUUID: session.screenID) else { return false }
    if let last = session.lastBrowseEscTimestamp, now - last <= browseEscDoublePressInterval {
      session.lastBrowseEscTimestamp = nil
      exitBrowseMode(for: screen)
      return true
    }
    session.lastBrowseEscTimestamp = now
    dlog("browse ESC first press on screen \(session.screenID); press again within \(browseEscDoublePressInterval)s to exit")
    return false
  }

  /// 没有任何屏幕处于浏览模式时移除 ESC 监听。
  func removeBrowseEscMonitorIfIdle() {
    guard !sessions.values.contains(where: { $0.isBrowsing }), let monitor = browseEventMonitor else { return }
    NSEvent.removeMonitor(monitor)
    browseEventMonitor = nil
    dlog("browse ESC monitor removed")
  }
}
