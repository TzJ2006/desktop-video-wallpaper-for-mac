//
//  WebRenderer.swift
//  Desktop Video
//
//  网页壁纸：一个 WKWebView 及其全部按屏状态——注入的控制脚本（音量 / 静音 / 滚动条）、
//  暂停（媒体挂起 + 快照冻结）、错误页标记、网络失败的指数退避重试、内容进程崩溃后的重载。
//  播放 / 暂停的决策不在这里：管理器经播放策略算出结果后调用 `setMediaSuspended(_:)`。
//

import AppKit
import Network
import WebKit

@MainActor
final class WebRenderer: WallpaperRenderer {
  /// 冻结前的延迟：让暂停后的最后一帧先完成绘制，再截取快照。
  private static let freezeDelay: TimeInterval = 1.0
  /// 冻结延迟（默认 1.0 s，可由测试调短）。
  var freezeDelay: TimeInterval = WebRenderer.freezeDelay
  /// 网络失败重试的退避上限（秒）。
  private static let retryMaxDelay: TimeInterval = 600
  /// 崩溃循环保护：该时间窗内内容进程终止超过上限次数则停止自动重载。
  private static let terminationWindow: TimeInterval = 300
  private static let terminationLimit = 5

  let url: URL
  let screenID: String
  /// 离线网页壁纸包（包含内置场景，在线网页为 nil）。
  let package: WebWallpaperPackage?
  /// 当前网页包的 Lively 参数状态（仅离线包存在 LivelyProperties.json 时非 nil）。
  private(set) var livelyProperties: LivelyPropertiesDocument?
  /// 持有自定义协议处理器，避免 WebKit 提前释放。
  private let schemeHandler: WebPackageSchemeHandler?
  private(set) var scale: WallpaperScaleMode
  var volume: Float
  var contentType: SharedWallpaperWindowManager.ContentType { .web }
  var isPlayable: Bool { true }
  var view: NSView { webView }

  let webView: WKWebView
  /// 是否处于浏览模式（由会话设置）：浏览中不冻结、不自动重试、滚动条可见
  var isBrowsing = false
  /// 是否系统挂起（由管理器注入）：挂起期间重试只推迟、不计次
  var isSystemSuspended: () -> Bool = { false }

  /// 当前「已应用」的暂停状态（媒体已挂起）
  private(set) var isPaused = false
  /// 是否显示本地错误页（而非真实网页）：不算「已加载」、不冻结截图、不作为网页缩略图保存
  private(set) var isShowingErrorPage = false
  /// 是否至少完成过一次真实页面加载；加载完成前不冻结，避免把空白页定格为快照
  private var hasLoaded = false
  /// 暂停期间覆盖在（已隐藏的）WKWebView 之上的静态快照视图
  private var snapshotView: NSImageView?
  /// 已解冻、正等待延迟移除的旧快照视图（invalidate 时立即移除，避免盖住新壁纸）
  private var snapshotPendingRemoval: NSImageView?
  /// 冻结请求代次：任何解冻 / 状态变化都会使尚未完成的冻结作废
  private var freezeGeneration = 0
  private var retryWork: DispatchWorkItem?
  private var retryAttempts = 0
  private var terminationTimes: [Date] = []
  /// 全屏状态观察（元素全屏期间不冻结，全屏结束后按暂停状态重新冻结）
  private var fullscreenObservation: NSKeyValueObservation?
  private var invalidated = false

  /// 当前是否已冻结（快照视图已覆盖且 WKWebView 已隐藏）。
  var isFrozen: Bool { snapshotView != nil && webView.isHidden }

  init(
    url: URL,
    scale: WallpaperScaleMode,
    volume: Float,
    frame: CGRect,
    screenID: String,
    package: WebWallpaperPackage? = nil
  ) {
    self.url = url
    self.scale = scale
    self.volume = volume
    self.screenID = screenID
    let scene = package == nil ? OfflineScene.from(url: url) : nil
    let installed = (package == nil && scene == nil) ? WebPackageStore.shared.installedPackage(forURL: url) : nil
    let resolvedPackage = package ?? scene?.package ?? WebPackageStore.shared.package(forURL: url)
    self.package = resolvedPackage
    if let scene {
      self.livelyProperties = scene.document(screenID: screenID)
    } else if let resolvedPackage, installed != nil {
      self.livelyProperties = WebPackageStore.shared.loadDocument(for: resolvedPackage, screenID: screenID)
    } else {
      self.livelyProperties = resolvedPackage?.propertiesDocument
    }
    let config = WKWebViewConfiguration()
    config.mediaTypesRequiringUserActionForPlayback = []
    // 开启 WebKit 原生元素全屏（HTML5 Fullscreen API），否则 YouTube 等站点的全屏按钮无效
    config.preferences.isElementFullscreenEnabled = true
    if let package = self.package {
      config.websiteDataStore = .nonPersistent()
      let allowInline = installed?.allowInlineScripts ?? false
      let handler = WebPackageSchemeHandler(package: package, allowInlineScripts: allowInline)
      config.setURLSchemeHandler(handler, forURLScheme: WebWallpaperPackage.scheme)
      self.schemeHandler = handler
      dlog("WebRenderer configured for offline package '\(package.id)' (inline=\(allowInline)) on screen \(screenID)")
    } else {
      self.schemeHandler = nil
    }
    webView = WKWebView(frame: frame, configuration: config)
    webView.navigationDelegate = WebNavigationHandler.shared
    webView.uiDelegate = WebNavigationHandler.shared
    webView.autoresizingMask = [.width, .height]
    webView.customUserAgent = WKWebView.dv_wallpaperUserAgent
    // 网页缩放用 pageZoom：适应屏幕等价于正常浏览（1.0），自定义按百分比放大/缩小页面，始终铺满屏幕。
    webView.pageZoom = scale.webPageZoom
  }

  /// 装好控制脚本后开始加载（首个文档即从正确的音量 / 浏览状态开始），并观察全屏状态。
  /// 离线壁纸包会先挂载外联拦截规则，再加载入口 URL。
  func load() {
    installUserScripts()
    let sid = screenID
    fullscreenObservation = webView.observe(\.fullscreenState, options: [.new]) { [weak self] observedWebView, _ in
      let state = observedWebView.fullscreenState.rawValue
      Task { @MainActor [weak self] in
        dlog("web fullscreen state for screen \(sid): \(state)")
        self?.updateFreeze()
      }
    }
    if package != nil {
      Task { @MainActor [weak self] in
        guard let self, !self.invalidated else { return }
        guard let ruleList = await WebPackageSchemeHandler.compileOfflineIsolationRuleList() else {
          self.handleLoadFailure(URLError(.cannotLoadFromNetwork) as NSError)
          return
        }
        guard !self.invalidated else { return }
        self.webView.configuration.userContentController.add(ruleList)
        dlog("loading offline web package \(self.url.absoluteString) on screen \(sid)")
        self.webView.load(URLRequest(url: self.url))
      }
    } else {
      webView.load(URLRequest(url: url))
    }
  }

  // MARK: 脚本 / 音量 / 缩放

  /// 网页的输出音量与静音状态（全局静音为输出覆盖，不改保存值）。
  private var outputVolume: (volume: Double, muted: Bool) {
    let output = AppState.shared.isGlobalMuted ? 0 : Double(volume)
    return (output, output == 0)
  }

  /// 按当前音量 / 静音 / 浏览状态重建注入脚本（影响之后的导航与新建 iframe）。
  func installUserScripts() {
    guard !invalidated else { return }
    let output = outputVolume
    let source = WKWebView.dv_controllerScriptSource(volume: output.volume, muted: output.muted, browsing: isBrowsing)
    let controller = webView.configuration.userContentController
    controller.removeAllUserScripts()
    controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart, forMainFrameOnly: false))
    dlog("installed web controller script for screen \(screenID) volume=\(output.volume) muted=\(output.muted)")
  }

  /// 应用输出音量：更新注入脚本（后续文档 / iframe），并实时推送给当前页面所有 frame。
  func applyOutputVolume() {
    guard !invalidated else { return }
    installUserScripts()
    let output = outputVolume
    webView.dv_evaluateJS(WKWebView.jsSetVolume(output.volume, muted: output.muted))
  }

  /// 直接设置输出音量（拖动滑块时的实时预览，不改保存值与注入脚本）。
  func previewOutput(volume output: Float) {
    webView.dv_evaluateJS(WKWebView.jsSetVolume(Double(output), muted: output == 0))
  }

  func applyScale(_ scale: WallpaperScaleMode) {
    self.scale = scale
    webView.pageZoom = scale.webPageZoom
  }

  // MARK: Lively 参数

  /// 更新单个 Lively 参数并立即推送给页面 `window.livelyPropertyListener`。
  func applyLivelyProperty(name: String, value: LivelyPropertyValue) {
    guard !invalidated else { return }
    livelyProperties?.setValue(value, forKey: name)
    if let props = livelyProperties {
      if let scene = OfflineScene.from(url: url) {
        scene.save(document: props, screenID: screenID)
      } else if let pkg = package, WebPackageStore.shared.installedPackage(forID: pkg.id) != nil {
        WebPackageStore.shared.saveDocument(props, forID: pkg.id, screenID: screenID)
      }
    }
    let script = LivelyPropertiesDocument.jsCall(name: name, value: value)
    guard !script.isEmpty else { return }
    dlog("apply lively property '\(name)' on screen \(screenID)")
    webView.dv_evaluateJS(script)
  }

  /// 将全部 Lively 参数恢复为默认值并同步给页面。
  func resetLivelyProperties() {
    guard !invalidated, var props = livelyProperties else { return }
    props.resetToDefaults()
    if let scene = OfflineScene.from(url: url),
       let idx = props.properties.firstIndex(where: { $0.key == "hue" }),
       case .slider(let low, let high, _) = props.properties[idx].kind {
      props.properties[idx].value = .number(min(high, max(low, scene.defaultHue)))
      scene.save(document: props, screenID: screenID)
    } else if let pkg = package, WebPackageStore.shared.installedPackage(forID: pkg.id) != nil {
      WebPackageStore.shared.saveDocument(props, forID: pkg.id, screenID: screenID)
    }
    livelyProperties = props
    let script = props.jsApplyAllScript()
    if !script.isEmpty {
      dlog("reset lively properties on screen \(screenID)")
      webView.dv_evaluateJS(script)
    }
  }

  // MARK: 浏览模式

  /// 进入 / 退出浏览模式：进入时停止自动重试；退出时关闭可能进行中的全屏媒体呈现。两者都更新滚动条脚本。
  func setBrowsing(_ browsing: Bool) {
    guard !invalidated else { return }
    isBrowsing = browsing
    if browsing {
      cancelRetry(resetAttempts: true)
    } else if webView.fullscreenState != .notInFullscreen {
      // 避免壁纸窗口降回桌面层后遗留全屏窗口
      let sid = screenID
      webView.closeAllMediaPresentations {
        dlog("closed media presentations on exit browse for screen \(sid)")
      }
    }
    installUserScripts()
    webView.dv_evaluateJS(WKWebView.jsSetBrowse(browsing))
  }

  // MARK: 暂停 / 冻结

  /// 应用（已由调用方算好的）有效暂停状态：`setAllMediaPlaybackSuspended` 挂起所有 frame 的媒体并阻止页面自行恢复；
  /// 页面加载完成后再截取快照覆盖并隐藏 WKWebView，WebKit 随之把页面视为不可见（停止 rAF、节流定时器、停止合成）。
  /// 恢复时取消挂起（只恢复被挂起的媒体），显示视图并移除快照。状态不变时不重复执行。返回挂起状态是否变化。
  @discardableResult
  func setMediaSuspended(_ suspended: Bool) -> Bool {
    guard !invalidated else { return false }
    var changed = false
    if isPaused != suspended {
      isPaused = suspended
      if OfflineScene.from(url: url) != nil {
        webView.dv_evaluateJS("window.scenePaused = \(suspended); window.setScenePaused?.(window.scenePaused)")
      }
      webView.setAllMediaPlaybackSuspended(suspended, completionHandler: nil)
      dlog("web media \(suspended ? "suspended" : "resumed") on screen \(screenID)")
      changed = true
    }
    updateFreeze()
    return changed
  }

  /// 是否应冻结（快照 + 隐藏）：已暂停、非浏览、已加载过、非错误页、未处于元素全屏。
  private var shouldFreeze: Bool {
    !invalidated && isPaused && !isBrowsing && hasLoaded && !isShowingErrorPage
      && webView.fullscreenState == .notInFullscreen
  }

  /// 使冻结状态与期望一致：需要冻结且尚未冻结时延迟截图后隐藏；不需要时立即解冻。
  func updateFreeze() {
    guard !invalidated else { return }
    if shouldFreeze {
      guard snapshotView == nil, !webView.isHidden else { return }
      freeze()
    } else {
      unfreeze()
    }
  }

  /// 延迟截取快照，覆盖到 WKWebView 之上后隐藏 WKWebView。截图失败则保持视图可见（媒体仍挂起），避免黑屏。
  private func freeze() {
    freezeGeneration += 1
    let generation = freezeGeneration
    let sid = screenID
    dlog("schedule web freeze on screen \(sid)")
    DispatchQueue.main.asyncAfter(deadline: .now() + freezeDelay) { [weak self] in
      guard let self, self.freezeGeneration == generation, self.shouldFreeze, self.snapshotView == nil else { return }
      self.webView.takeSnapshot(with: nil) { [weak self] image, error in
        guard let self, self.freezeGeneration == generation, self.shouldFreeze, self.snapshotView == nil else { return }
        guard let image, let superview = self.webView.superview else {
          errorLog("web snapshot failed on screen \(sid): \(error?.localizedDescription ?? "no image"); keeping live view")
          return
        }
        let imageView = NSImageView(frame: self.webView.frame)
        imageView.image = image
        imageView.imageScaling = .scaleAxesIndependently
        imageView.autoresizingMask = [.width, .height]
        superview.addSubview(imageView, positioned: .above, relativeTo: self.webView)
        self.snapshotView = imageView
        self.webView.isHidden = true
        dlog("web view frozen (snapshot shown, view hidden) on screen \(sid)")
      }
    }
  }

  /// 解冻：先显示 WKWebView，稍后移除快照，避免重绘前的短暂黑帧。
  private func unfreeze() {
    freezeGeneration += 1
    if webView.isHidden {
      webView.isHidden = false
      dlog("web view unfrozen on screen \(screenID)")
    }
    guard let snapshot = snapshotView else { return }
    snapshotView = nil
    // 上一张仍在等待移除的快照直接移除，只保留最新的一张待移除
    snapshotPendingRemoval?.removeFromSuperview()
    snapshotPendingRemoval = snapshot
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self, weak snapshot] in
      guard let snapshot else { return }
      if let self, self.snapshotPendingRemoval === snapshot { self.snapshotPendingRemoval = nil }
      snapshot.removeFromSuperview()
    }
  }

  /// 截取正在运行的网页画面（供 UI 预览）；暂停冻结时直接返回快照，错误页不提供快照。
  func snapshot(completion: @escaping @MainActor (NSImage?) -> Void) {
    if isShowingErrorPage || invalidated {
      completion(nil)
      return
    }
    if let image = snapshotView?.image {
      completion(image)
      return
    }
    guard !webView.isHidden else {
      completion(nil)
      return
    }
    let sid = screenID
    webView.takeSnapshot(with: nil) { image, error in
      if let error { errorLog("web snapshot failed on screen \(sid): \(error.localizedDescription)") }
      completion(image)
    }
  }

  // MARK: 导航事件（经管理器由 WebNavigationHandler 转发）

  /// 是否为真实网页导航的 URL（非 nil 且不是本地错误页使用的 about: 文档）。
  private static func isRealPageURL(_ url: URL?) -> Bool {
    guard let scheme = url?.scheme?.lowercased() else { return false }
    return scheme != "about"
  }

  /// 主框架导航已提交：真实页面提交时清除错误页标记。返回标记是否被清除（调用方据此通知界面）。
  func didCommitNavigation() -> Bool {
    guard !invalidated, Self.isRealPageURL(webView.url), isShowingErrorPage else { return false }
    isShowingErrorPage = false
    dlog("real web navigation committed on screen \(screenID); error page cleared")
    return true
  }

  /// 页面加载完成（播放策略之前）：更新错误页 / 已加载标记、重置重试计数，回填音量与缩放，
  /// 新文档 / 重建的内容进程可能丢失媒体挂起状态，已暂停时重新挂起。
  func didFinishNavigation() {
    guard !invalidated else { return }
    if Self.isRealPageURL(webView.url) { isShowingErrorPage = false }
    if !isShowingErrorPage { hasLoaded = true }
    if !isShowingErrorPage, let url = webView.url, url.scheme == "http" || url.scheme == "https" {
      cancelRetry(resetAttempts: true)
    }
    if OfflineScene.from(url: url) != nil, let props = livelyProperties {
      OfflineScene.update(webView, values: props.sceneValues, paused: isPaused)
    } else if let props = livelyProperties {
      let script = props.jsApplyAllScript()
      if !script.isEmpty {
        webView.dv_evaluateJS(script)
        dlog("applied \(props.properties.count) initial lively property(ies) on screen \(screenID)")
      }
    }
    applyOutputVolume()
    webView.pageZoom = scale.webPageZoom
    if isPaused {
      webView.setAllMediaPlaybackSuspended(true, completionHandler: nil)
    }
  }

  /// 页面加载完成（播放策略之后）：冻结期间重试 / 崩溃重载完成了新页面时旧快照已过时，先解冻再按策略重新截图。
  func refreshFreezeAfterLoad() {
    guard !invalidated else { return }
    if snapshotView != nil { unfreeze() }
    updateFreeze()
    dlog("applied web settings for screen \(screenID) zoom=\(scale.webPageZoom) errorPage=\(isShowingErrorPage)")
  }

  /// 网络类错误：可在网络恢复后重试。
  private static func isRetriable(_ error: NSError) -> Bool {
    guard error.domain == NSURLErrorDomain else { return false }
    let codes: Set<Int> = [
      NSURLErrorNotConnectedToInternet, NSURLErrorCannotConnectToHost, NSURLErrorTimedOut,
      NSURLErrorNetworkConnectionLost, NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed,
      NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff, NSURLErrorCallIsActive,
      NSURLErrorSecureConnectionFailed, NSURLErrorBadServerResponse,
    ]
    return codes.contains(error.code)
  }

  /// 主框架加载失败（已排除取消 / 策略中断）：显示错误页；壁纸模式下网络类错误按指数退避重试，
  /// 并在网络恢复时立即重试。浏览模式不自动重试，避免与用户导航冲突。
  func handleLoadFailure(_ error: NSError) {
    guard !invalidated else { return }
    // 先标记再加载错误页：错误页的 didFinish 不会被当作页面已加载
    isShowingErrorPage = true
    WebNavigationHandler.shared.showErrorPage(in: webView, error: error)
    guard !isBrowsing, Self.isRetriable(error) else { return }
    scheduleRetry()
  }

  /// 安排一次指数退避重试（5 s 起，翻倍，上限 10 分钟）。
  private func scheduleRetry() {
    retryWork?.cancel()
    let attempt = retryAttempts
    // 系统挂起期间的重试只是推迟，不计入次数，避免退避时间在息屏 / 锁屏期间无谓增长
    if !isSystemSuspended() { retryAttempts = attempt + 1 }
    let delay = min(5 * pow(2, Double(min(attempt, 10))), Self.retryMaxDelay)
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated { self?.performRetry() }
    }
    retryWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    WebRetryNetworkMonitor.shared.register(self)
    dlog("web retry #\(attempt + 1) for screen \(screenID) in \(Int(delay))s")
  }

  /// 执行重试：重新加载壁纸网址。挂起中则推迟，浏览中则放弃。
  func performRetry() {
    retryWork?.cancel()
    retryWork = nil
    guard !invalidated else { return }
    if isBrowsing {
      cancelRetry(resetAttempts: true)
      return
    }
    if isSystemSuspended() {
      // 息屏 / 锁屏期间不联网重试，稍后再试
      scheduleRetry()
      return
    }
    dlog("retry loading web wallpaper on screen \(screenID)")
    webView.load(URLRequest(url: url))
    WebRetryNetworkMonitor.shared.unregister(self)
  }

  /// 是否有待执行的重试（网络恢复时据此立即重试）。
  var hasPendingRetry: Bool { retryWork != nil }

  private func cancelRetry(resetAttempts: Bool) {
    retryWork?.cancel()
    retryWork = nil
    if resetAttempts { retryAttempts = 0 }
    WebRetryNetworkMonitor.shared.unregister(self)
  }

  /// 内容进程被终止：按退避重新加载当前页面（浏览中则重载当前网址，否则重载壁纸网址）；
  /// 短时间内反复终止则放弃自动重载，避免崩溃循环。
  func handleContentProcessTerminated() {
    guard !invalidated else { return }
    let now = Date()
    terminationTimes = terminationTimes.filter { now.timeIntervalSince($0) < Self.terminationWindow }
    terminationTimes.append(now)
    let count = terminationTimes.count
    guard count <= Self.terminationLimit else {
      errorLog("web content process for screen \(screenID) terminated \(count) times in \(Int(Self.terminationWindow))s; giving up auto reload")
      return
    }
    let delay = min(pow(2, Double(count - 1)), 30)
    dlog("reload web wallpaper on screen \(screenID) after process termination in \(Int(delay))s")
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
      guard let self, !self.invalidated else { return }
      let target = (self.isBrowsing ? self.webView.url : nil) ?? self.url
      self.webView.load(URLRequest(url: target))
    }
  }

  // MARK: 释放

  /// 关闭可能存在的全屏 / 画中画媒体呈现、停止加载、断开代理、移除脚本与快照、取消重试。
  func invalidate() {
    guard !invalidated else { return }
    invalidated = true
    fullscreenObservation?.invalidate()
    fullscreenObservation = nil
    retryWork?.cancel()
    retryWork = nil
    WebRetryNetworkMonitor.shared.unregister(self)
    freezeGeneration += 1
    snapshotView?.removeFromSuperview()
    snapshotView = nil
    snapshotPendingRemoval?.removeFromSuperview()
    snapshotPendingRemoval = nil
    let sid = screenID
    // 先关闭媒体呈现，避免移除 WebView 后遗留独立全屏窗口（闭包持有 webView 直到关闭完成）
    webView.closeAllMediaPresentations {
      dlog("closed media presentations for screen \(sid)")
    }
    webView.stopLoading()
    webView.navigationDelegate = nil
    webView.uiDelegate = nil
    webView.configuration.userContentController.removeAllUserScripts()
    webView.removeFromSuperview()
    dlog("cleaned up webView for screen \(sid)")
  }
}

/// 仅在有待重试网页时运行的网络路径监听：网络恢复（不可用 → 可用）时立即重试所有待重试的网页壁纸。
@MainActor
final class WebRetryNetworkMonitor {
  static let shared = WebRetryNetworkMonitor()

  private var monitor: NWPathMonitor?
  private var wasSatisfied = true
  private let waiting = NSHashTable<WebRenderer>.weakObjects()

  func register(_ renderer: WebRenderer) {
    waiting.add(renderer)
    guard monitor == nil else { return }
    let monitor = NWPathMonitor()
    wasSatisfied = true
    monitor.pathUpdateHandler = { [weak self] path in
      let satisfied = path.status == .satisfied
      DispatchQueue.main.async {
        MainActor.assumeIsolated {
          guard let self, self.monitor === monitor else { return }
          let recovered = satisfied && !self.wasSatisfied
          self.wasSatisfied = satisfied
          guard recovered else { return }
          let renderers = self.waiting.allObjects.filter(\.hasPendingRetry)
          dlog("network recovered; retrying \(renderers.count) web wallpaper(s)")
          renderers.forEach { $0.performRetry() }
        }
      }
    }
    monitor.start(queue: DispatchQueue.global(qos: .utility))
    self.monitor = monitor
    dlog("web path monitor started")
  }

  func unregister(_ renderer: WebRenderer) {
    waiting.remove(renderer)
    guard waiting.allObjects.isEmpty, let monitor else { return }
    monitor.cancel()
    self.monitor = nil
    dlog("web path monitor stopped")
  }
}
