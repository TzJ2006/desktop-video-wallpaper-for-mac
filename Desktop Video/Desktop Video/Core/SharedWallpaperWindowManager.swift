//
//  SharedWallpaperWindowManager.swift
//  desktop video
//
//  Created by 汤子嘉 on 3/25/25.
//
//  壁纸的中央协调者：每块屏幕一个 `ScreenSession`（窗口 / overlay / 内容渲染器 / 人工暂停等），
//  这里只负责屏幕拓扑（接入 / 断开 / 重设 frame）、播放策略分发、遮挡与系统挂起事件，以及对外的兼容接口。
//  内容的显示 / 清除 / 持久化见 `SharedWallpaperWindowManager+Content.swift`，
//  网页与浏览模式见 `+Web.swift`，拖动预览见 `+LiveAdjust.swift`。
//

import AVFoundation
import AVKit
import Cocoa
import WebKit

@MainActor
final class SharedWallpaperWindowManager {
  static let shared = SharedWallpaperWindowManager()

  /// 系统挂起状态（息屏 / 睡眠 / 锁屏 / 会话切出）变化时发出的通知；连播等模块可据此暂停 / 恢复推进。
  static let systemSuspensionDidChangeNotification = Notification.Name("WallpaperSystemSuspensionDidChange")

  /// 每次 `applyPlaybackPolicyToAllScreens()` 完成后发出（遮挡、热状态 / 低电量、屏保、模式变化等所有路径；
  /// 无论视频 / 网页是否真的变化都会发出），图片连播据此重新判断是否搁置计时（`shouldPauseByPolicy(_:)`）。
  static let playbackPolicyDidReevaluateNotification = Notification.Name("WallpaperPlaybackPolicyDidReevaluate")

  /// 屏幕变化 / 唤醒后的一次收敛（`reconcile()`）完成时发出：已断开屏幕的会话已拆除、新屏幕的会话已建立
  /// 并发起内容恢复（图片解码可能仍在后台进行，完成时另发 `wallpaperContentDidChange`）、所有 frame 已重设、
  /// 播放策略已重新应用。屏保与连播据此处理屏幕增删，不再各自猜测防抖时长。
  static let screensDidReconcileNotification = Notification.Name("WallpaperScreensDidReconcile")

  /// 某屏的播放状态（供控制器 UI 显示与切换）。
  enum ScreenPlayState {
    /// 正在播放
    case playing
    /// 用户人工暂停（自动策略不会恢复）
    case pausedByUser
    /// 由播放策略 / 系统挂起自动暂停
    case pausedAutomatically
  }

  enum ContentType {
    case image
    case video
    case web
  }

  /// 每屏会话（按屏幕 UUID）。屏幕接入时创建，断开时拆除。
  private(set) var sessions: [String: ScreenSession] = [:]
  /// 每屏可观察的界面状态（按需创建，跨内容变化 / 屏幕断开保持同一对象）
  private var uiStates: [String: ScreenWallpaperState] = [:]
  /// 断开（未清除）时处于人工暂停的屏幕：重连恢复后仍保持暂停
  private var manualPauseOfDetachedScreens: Set<String> = []

  /// 系统挂起监听
  private let suspension = SystemSuspensionMonitor()

  /// 本 App 自带屏保是否正在呈现。屏保期间不按遮挡暂停，只尊重人工暂停与系统挂起；
  /// 有内容的壁纸窗口按屏保方式呈现。只经 `setScreensaverPresentation(_:)` 修改（同时重设窗口、overlay 与策略），
  /// 避免标记与窗口呈现不一致。会话不保存副本，呈现时直接读取这里。
  private(set) var isScreensaverActive = false

  /// 屏保检测 overlay 的遮挡状态变化（可能需要重新判断是否抑制自动屏保）时调用。
  var onScreensaverSuppressionMayHaveChanged: (() -> Void)?

  /// 屏幕变化 / 唤醒后的统一防抖收敛任务
  private var reconcileWork: DispatchWorkItem?
  /// 待执行的收敛是否由唤醒触发（唤醒后才做「内容缺失」恢复）
  private var reconcileAfterWake = false
  /// 收敛防抖时长：等待屏幕参数稳定后一次性处理拓扑、frame、会话与策略
  /// （完成时发出 `screensDidReconcileNotification`）
  static let reconcileDelay: TimeInterval = 0.3
  /// 遮挡变为被遮挡时的尾随防抖
  private var occlusionDebounceWork: DispatchWorkItem?
  private static let occlusionCoveredDebounce: TimeInterval = 0.5
  /// 几何遮挡判断的轮询计时器（其它 App 的窗口移动没有通知，只能定期查看）
  private var windowCoverageTimer: Timer?
  private static let windowCoverageInterval: TimeInterval = 1

  /// 浏览模式的 ESC 本地事件监听（任一屏处于浏览模式时存在）
  var browseEventMonitor: Any?
  /// 两次 ESC 之间的最大间隔（秒），超过则视为新的首个 ESC。
  let browseEscDoublePressInterval: TimeInterval = 1.0
  /// 连播切换时延迟写配置的时长
  static let deferredConfigSaveDelay: TimeInterval = 3

  private var observerTokens: [NSObjectProtocol] = []

  init() {
    suspension.onChange = { [weak self] reason, suspended, wasSuspended in
      self?.handleSuspensionChange(reason: reason, suspended: suspended, wasSuspended: wasSuspended)
    }
    let center = NotificationCenter.default
    observerTokens.append(center.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated {
        dlog("handling screen change")
        self?.scheduleReconcile(afterWake: false)
      }
    })
    observerTokens.append(center.addObserver(
      forName: NSWindow.didChangeScreenNotification, object: nil, queue: .main
    ) { [weak self] notification in
      MainActor.assumeIsolated {
        guard let self, let window = notification.object as? NSWindow,
              self.sessions.values.contains(where: { $0.owns(window) }) else { return }
        dlog("windowScreenDidChange for managed window")
        self.reassignAllWindows()
      }
    })
    // 外接 / 网络卷挂载后重试因文件不可用而显示「需重新授权」的屏幕
    observerTokens.append(NSWorkspace.shared.notificationCenter.addObserver(
      forName: NSWorkspace.didMountNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.retryUnavailableContent(reason: "volume mounted") }
    })
    // 切换 App / 空间、隐藏 / 退出 App 后马上做一次几何遮挡判断，不等下一次轮询
    for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification,
                 NSWorkspace.didHideApplicationNotification, NSWorkspace.didUnhideApplicationNotification,
                 NSWorkspace.didTerminateApplicationNotification] {
      observerTokens.append(NSWorkspace.shared.notificationCenter.addObserver(
        forName: name, object: nil, queue: .main
      ) { [weak self] _ in
        MainActor.assumeIsolated { self?.pollWindowCoverage() }
      })
    }
    let timer = Timer(timeInterval: Self.windowCoverageInterval, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated { self?.pollWindowCoverage() }
    }
    timer.tolerance = 0.3
    RunLoop.main.add(timer, forMode: .common)
    windowCoverageTimer = timer
    // 旧版本以临时文件副本播放视频，崩溃 / 强退后会遗留在 tmp；启动时在后台清理一次。
    AVDataAsset.sweepStaleTempFiles()
    // 旧版每屏扁平键一次性迁移为 ScreenConfig（含已断开的屏幕）
    ScreenConfigStore.migrateAllLegacyScreens()
  }

  /// 跟随关系的上一次解析结果（跟随者 → 根屏幕）；跟随解除 / 根屏幕断开时据此把跟随者的缩放恢复为它自己的
  var activeLeaderByFollower: [String: String] = [:]
  /// 内容刚装入、等待镜像到跟随者的根屏幕（同一轮主循环内合并）
  var pendingMirrorLeaders: Set<String> = []

  /// 某屏生效的播放模式（每屏设置；跟随接入的屏幕时为根屏幕的模式）。
  func playbackMode(forScreenID sid: String) -> AppState.PlaybackMode {
    ScreenSettingsStore.shared.effectiveSettings(forScreenID: sid).playbackMode
  }

  // MARK: - 兼容视图（只读，按会话计算）

  /// 壁纸窗口控制器（有壁纸窗口的屏幕）
  var windowControllers: [String: WallpaperWindowController] {
    sessions.compactMapValues { $0.windowController }
  }
  /// 是否有任一屏幕处于浏览模式（主窗口据此浮于可交互的网页壁纸之上）
  var isAnyScreenBrowsing: Bool {
    sessions.values.contains { $0.isBrowsing }
  }
  /// 各屏当前内容：类型、请求的 URL、缩放与保存的音量
  var screenContent: [String: (type: ContentType, url: URL, scale: WallpaperScaleMode, volume: Float?)] {
    sessions.compactMapValues { session in
      session.renderer.map { ($0.contentType, $0.url, $0.scale, Optional($0.volume)) }
    }
  }
  /// 是否处于系统挂起状态（息屏 / 睡眠 / 锁屏 / 会话切出）
  var isSystemSuspended: Bool { suspension.isSuspended }

  // MARK: - 会话

  /// 取得（必要时创建）某屏的会话；新会话同时创建屏保检测 overlay。
  @discardableResult
  func session(for screen: NSScreen) -> ScreenSession {
    let sid = screen.dv_displayUUID
    if let existing = sessions[sid] { return existing }
    let session = ScreenSession(screenID: sid)
    session.pausedByUser = manualPauseOfDetachedScreens.remove(sid) != nil
    session.onOcclusionChange = { [weak self] visible in
      self?.overlayOcclusionDidChange(visible: visible)
    }
    session.onScreensaverOverlayOcclusionChange = { [weak self] in
      self?.onScreensaverSuppressionMayHaveChanged?()
    }
    sessions[sid] = session
    session.ensureScreensaverOverlay(on: screen)
    dlog("created session for \(screen.dv_localizedName)")
    return session
  }

  /// 拆除某屏会话（屏幕断开，含息屏期间外接显示器 / 合盖导致的暂时断开）。未清除的人工暂停保留到重连。
  /// 同时让连播丢弃该屏的状态（计时器 / 播完回调都挂在已释放的渲染器上）：重连收敛后连播按恢复的内容重新建立。
  private func detachScreen(_ sid: String) {
    guard let session = sessions.removeValue(forKey: sid) else { return }
    dlog("detach session for disconnected screen \(sid)")
    SlideshowController.shared.screenDidDetach(forScreenID: sid)
    let wasBrowsing = session.isBrowsing
    let hadWeb = session.web != nil
    if session.pausedByUser { manualPauseOfDetachedScreens.insert(sid) }
    session.tearDown()
    if wasBrowsing {
      // 共享的 ESC 监听只在没有任何屏幕处于浏览模式时移除；主窗口层级随之恢复
      removeBrowseEscMonitorIfIdle()
      AppDelegate.shared?.refreshMainWindowLevelForBrowseMode()
    }
    if hadWeb { scheduleWebCacheClearIfIdle() }
  }

  /// 移除已断开的屏幕的会话（息屏时立即调用；收敛时也会处理）。
  private func detachDisconnectedScreens() {
    dlog("cleanup disconnected screens")
    let activeIDs = Set(NSScreen.screens.map { $0.dv_displayUUID })
    let gone = sessions.keys.filter { !activeIDs.contains($0) }
    guard !gone.isEmpty else { return }
    gone.forEach(detachScreen)
    applyPlaybackPolicyToAllScreens()
    notifyContentChanged()
  }

  // MARK: - 窗口

  /// 根据当前灵敏度计算遮挡检测 overlay 的 frame（居中于屏幕）。灵敏度限制在 0...100。
  static func overlayFrame(for screenFrame: CGRect) -> CGRect {
    let sensitivity = min(max(AppState.shared.idlePauseSensitivity, 0), 100)
    let portionSize = 1 - sensitivity / 200.0
    let overlaySize = CGSize(width: screenFrame.width * portionSize, height: screenFrame.height * portionSize)
    return CGRect(
      origin: CGPoint(x: screenFrame.midX - overlaySize.width / 2, y: screenFrame.midY - overlaySize.height / 2),
      size: overlaySize)
  }

  /// 灵敏度变化后调用：按新灵敏度重设所有 overlay 的尺寸（无需重建窗口）。
  /// 遮挡状态随之变化时会经遮挡通知重新评估播放。
  func refreshOverlayFrames() {
    dlog("refresh overlay frames sensitivity=\(AppState.shared.idlePauseSensitivity)")
    reassignAllWindows()
  }

  /// 确保某屏的壁纸窗口与遮挡检测 overlay（以及会话与屏保检测 overlay）存在。新建窗口后立即按策略调整播放。
  @discardableResult
  func ensureWallpaperController(for screen: NSScreen) -> WallpaperWindowController {
    dlog("ensure window for \(screen.dv_localizedName)")
    let session = session(for: screen)
    let overlayFrame = Self.overlayFrame(for: screen.frame)
    session.reframe(to: screen, overlayFrame: overlayFrame)
    let (controller, created) = session.ensureWallpaperWindow(on: screen, overlayFrame: overlayFrame)
    if created { applyPlaybackPolicy(for: session.screenID) }
    return controller
  }

  /// 启动时为每块屏幕确保壁纸窗口存在（无保存内容的屏幕为空的透明窗口）。
  func startForAllScreens() {
    dlog("startForAllScreens")
    for screen in NSScreen.screens {
      ensureWallpaperController(for: screen)
    }
  }

  /// 按当前屏幕重设所有窗口与 overlay 的 frame（分辨率 / 排列 / 灵敏度变化），图片按需重新解码。
  func reassignAllWindows() {
    dlog("reassignAllWindows")
    for screen in NSScreen.screens {
      sessions[screen.dv_displayUUID]?.reframe(to: screen, overlayFrame: Self.overlayFrame(for: screen.frame))
    }
  }

  // MARK: - 屏保呈现

  /// 进入 / 退出屏保呈现：设置 `isScreensaverActive`，进入时先退出所有浏览模式；
  /// 隐藏（进入）/ 恢复（退出）两类检测 overlay，按新状态重设每屏窗口呈现，并重新应用播放策略。
  /// 进入时有内容的壁纸窗口被提升到屏保层（之后的次序与淡入由屏保控制器负责）；
  /// 退出时壁纸窗口回到桌面层并在桌面层内置前。
  func setScreensaverPresentation(_ active: Bool) {
    dlog("setScreensaverPresentation \(active)")
    if active { exitAllBrowseModes() }
    isScreensaverActive = active
    for session in sessions.values {
      session.applyPresentation()
      if active {
        session.occlusionOverlay?.orderOut(nil)
        session.screensaverOverlay?.orderOut(nil)
      } else {
        session.occlusionOverlay?.orderFrontRegardless()
        session.screensaverOverlay?.orderFrontRegardless()
        session.window?.orderFrontRegardless()
      }
    }
    applyPlaybackPolicyToAllScreens()
    refreshUIStates()
  }

  /// 当前是否有屏保检测 overlay 被完全遮挡（全屏应用 / 视频播放中），此时不应启动自动屏保。
  var isScreensaverSuppressedByOcclusion: Bool {
    sessions.values.contains { $0.isScreensaverOverlayCovered }
  }

  // MARK: - 系统挂起

  /// 挂起原因变化：进入挂起时立即暂停所有视频与网页；全部原因清除后按当前模式恢复（人工暂停仍优先）。
  /// 息屏时退出浏览模式并移除已断开屏幕；屏幕 / 系统唤醒后安排一次统一收敛。
  private func handleSuspensionChange(reason: SystemSuspensionMonitor.Reason, suspended: Bool, wasSuspended: Bool) {
    if reason == .displaysAsleep && suspended { exitAllBrowseModes() }
    if isSystemSuspended {
      // 每次新增原因都再暂停一次：期间可能有其它路径恢复过播放
      if suspended { pauseAllForSuspension() }
    } else if wasSuspended {
      applyPlaybackPolicyToAllScreens()
    }
    if wasSuspended != isSystemSuspended {
      NotificationCenter.default.post(name: Self.systemSuspensionDidChangeNotification, object: nil)
      notifyContentChanged()
    }
    if reason == .displaysAsleep && suspended { detachDisconnectedScreens() }
    if !suspended && (reason == .displaysAsleep || reason == .systemSleep) {
      scheduleReconcile(afterWake: reason == .displaysAsleep)
    }
  }

  /// 挂起期间暂停所有视频播放器与网页媒体（不改变人工暂停标记）。
  private func pauseAllForSuspension() {
    dlog("pause all for system suspension")
    for (sid, session) in sessions {
      switch session.content {
      case .video(let renderer)?: renderer.applyPaused(true)
      case .web?: setWebPaused(true, forScreenID: sid)
      default: break
      }
    }
  }

  // MARK: - 屏幕变化 / 唤醒收敛

  /// 安排一次防抖收敛（屏幕参数变化、屏幕 / 系统唤醒）。多次触发合并为一次。
  func scheduleReconcile(afterWake: Bool) {
    reconcileAfterWake = reconcileAfterWake || afterWake
    reconcileWork?.cancel()
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated { self?.reconcile() }
    }
    reconcileWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.reconcileDelay, execute: work)
  }

  /// 一次性收敛：移除已断开屏幕的会话 → 为新接入屏幕建会话并按配置恢复内容 → 重设所有 frame →
  /// （唤醒后）恢复「配置有内容、会话却没有」的屏幕 → 重新应用播放策略。
  func reconcile() {
    reconcileWork = nil
    let afterWake = reconcileAfterWake
    reconcileAfterWake = false
    let screens = NSScreen.screens
    let activeIDs = Set(screens.map { $0.dv_displayUUID })
    dlog("reconcile screens=\(screens.count) sessions=\(sessions.count) afterWake=\(afterWake)")

    let gone = sessions.keys.filter { !activeIDs.contains($0) }
    gone.forEach(detachScreen)

    var added = Set<String>()
    for screen in screens {
      let sid = screen.dv_displayUUID
      guard sessions[sid] == nil else { continue }
      dlog("add session for \(screen.dv_localizedName)")
      session(for: screen)
      added.insert(sid)
      // 网页壁纸只有 URL 没有文件书签，也一并恢复
      if ScreenConfigStore.load(sid)?.lastURL != nil {
        restoreFromBookmark(for: screen)
      }
    }

    reassignAllWindows()
    if afterWake { recoverMissingContent(skipping: added) }
    // 根屏幕接入 / 断开会改变跟随关系：镜像新的根屏幕内容，或让失去根屏幕的跟随者恢复独立
    reconcileFollowers()
    applyPlaybackPolicyToAllScreens()
    if !gone.isEmpty { notifyContentChanged() }
    NotificationCenter.default.post(name: Self.screensDidReconcileNotification, object: nil)
  }

  /// 唤醒后的「内容缺失」恢复：配置里记录了内容但会话没有显示任何内容（如启动时外置卷尚未挂载、
  /// 自动恢复失败）的屏幕重试一次。连播管理的屏幕交给连播重载当前项。
  /// `skipping`：本次收敛刚建立并已发起恢复的屏幕（图片仍在后台解码，不重复恢复）。
  private func recoverMissingContent(skipping added: Set<String>) {
    for screen in NSScreen.screens {
      let sid = screen.dv_displayUUID
      guard !added.contains(sid), let session = sessions[sid], session.content == nil,
            ScreenConfigStore.load(sid)?.lastURL != nil else { continue }
      dlog("content missing on \(screen.dv_localizedName); recovering")
      if SlideshowController.shared.isRunning(on: screen) {
        SlideshowController.shared.reloadCurrent(on: screen)
      } else {
        restoreFromBookmark(for: screen)
      }
    }
  }

  // MARK: - 遮挡

  /// 遮挡检测 overlay 遮挡变化：变为可见立即重新评估（播放马上恢复）；变为被遮挡 0.5 秒尾随防抖，
  /// 避免短暂遮挡（切换窗口、Mission Control）导致过早暂停。每次评估后发出 `playbackPolicyDidReevaluateNotification`。
  private func overlayOcclusionDidChange(visible: Bool) {
    occlusionDebounceWork?.cancel()
    occlusionDebounceWork = nil
    if visible {
      dlog("occlusion change: overlay visible, re-evaluating immediately")
      // 先刷新几何遮挡：从不透明窗口切到毛玻璃窗口时不会先恢复播放再暂停
      refreshWindowCoverage()
      reevaluateAfterOcclusionChange()
      return
    }
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        self?.occlusionDebounceWork = nil
        self?.reevaluateAfterOcclusionChange()
      }
    }
    occlusionDebounceWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.occlusionCoveredDebounce, execute: work)
    dlog("occlusion change: overlay covered, debounced")
  }

  /// 重新评估由 `applyPlaybackPolicyToAllScreens()` 统一发出 `playbackPolicyDidReevaluateNotification`。
  private func reevaluateAfterOcclusionChange() {
    applyPlaybackPolicyToAllScreens()
  }

  /// 是否需要几何遮挡判断：未挂起、不在屏保中，且有屏幕的内容会按遮挡暂停
  /// （「自动」模式；图片也算，连播推进同样受遮挡搁置）。
  private var needsWindowCoverage: Bool {
    guard !isSystemSuspended, !isScreensaverActive else { return false }
    return sessions.contains { sid, session in
      session.content != nil && session.occlusionOverlay != nil && playbackMode(forScreenID: sid) == .automatic
    }
  }

  /// 刷新每屏的几何遮挡结果（见 `WindowCoverage`）；返回是否有屏幕的结果变化。不需要判断时不查询窗口列表。
  @discardableResult
  private func refreshWindowCoverage() -> Bool {
    let bounds = needsWindowCoverage ? WindowCoverage.onScreenNormalWindowBounds() : []
    // CoreGraphics 全局坐标以主屏（原点所在屏幕）左上角为原点
    let primaryHeight = NSScreen.screens.first?.frame.maxY ?? 0
    var changed = false
    for (sid, session) in sessions
    where session.updateWindowCoverage(windowBounds: bounds, primaryScreenHeight: primaryHeight) {
      dlog("window coverage for screen \(sid): \(session.coveredByWindows ? "covered" : "clear")")
      changed = true
    }
    return changed
  }

  /// 轮询 / 工作区事件：几何遮挡结果变化时重新评估播放策略。
  /// 与 overlay 的遮挡变化一致：有屏幕新变为被遮挡时走 0.5 秒防抖（切换窗口、拖动窗口经过时不立刻暂停），
  /// 只有解除遮挡时立即评估。
  private func pollWindowCoverage() {
    let before = coveredByWindowsScreenIDs
    guard refreshWindowCoverage() else { return }
    if coveredByWindowsScreenIDs.isSubset(of: before) {
      occlusionDebounceWork?.cancel()
      occlusionDebounceWork = nil
      reevaluateAfterOcclusionChange()
      return
    }
    guard occlusionDebounceWork == nil else { return }
    let work = DispatchWorkItem { [weak self] in
      MainActor.assumeIsolated {
        self?.occlusionDebounceWork = nil
        self?.reevaluateAfterOcclusionChange()
      }
    }
    occlusionDebounceWork = work
    DispatchQueue.main.asyncAfter(deadline: .now() + Self.occlusionCoveredDebounce, execute: work)
  }

  private var coveredByWindowsScreenIDs: Set<String> {
    Set(sessions.filter { $0.value.coveredByWindows }.keys)
  }

  /// 某屏是否被完全遮挡（仅看该屏自己的遮挡检测 overlay）。
  /// overlay 未显示（如屏保期间被隐藏）或该屏处于浏览模式时视为可见。
  func isScreenOccluded(_ sid: String) -> Bool {
    sessions[sid]?.isOccluded ?? false
  }

  /// 是否有任一有可播放内容（视频 / 网页）的屏幕被完全遮挡。图片 / 空屏不参与判定。
  func anyOverlayCompletelyCovered() -> Bool {
    sessions.values.contains { ($0.renderer?.isPlayable ?? false) && $0.isOccluded }
  }

  // MARK: - 播放策略

  /// 收集某屏的策略输入（所有单例 / 系统状态只在这里读取）。
  func policyInputs(for sid: String) -> PlaybackPolicy.Inputs {
    var inputs = PlaybackPolicy.Inputs()
    inputs.systemSuspended = isSystemSuspended
    inputs.screensaverActive = isScreensaverActive
    inputs.pausedByUser = sessions[sid]?.pausedByUser ?? false
    switch playbackMode(forScreenID: sid) {
    case .alwaysPlay: inputs.mode = .alwaysPlay
    case .automatic: inputs.mode = .automatic
    case .stationary: inputs.mode = .stationary
    }
    inputs.pauseAllWhenAnyScreenCovered = AppState.shared.pauseAllWhenAnyScreenCovered
    inputs.powerConstrained = AppState.isPowerConstrained
    inputs.thermalCritical = AppState.isThermalCritical
    inputs.screenOccluded = isScreenOccluded(sid)
    inputs.anyPlayableScreenCovered = anyOverlayCompletelyCovered()
    return inputs
  }

  /// 某屏（视频 / 网页播放与图片连播推进共用）是否应暂停：见 `PlaybackPolicy.decide(_:)`。
  func shouldPauseByPolicy(_ sid: String) -> Bool {
    PlaybackPolicy.decide(policyInputs(for: sid)) == .pause
  }

  /// 统一收敛点：对某屏的**视频与网页**应用正确的播放状态。
  /// 所有生命周期路径（加载 / 复用 / 同名同步 / 唤醒 / 重载 / 网页加载完成 / 人工播放）都应经此恢复。
  func applyPlaybackPolicy(for sid: String) {
    applyPlaybackPolicyReportingChange(for: sid)
    refreshUIState(sid)
  }

  /// 对某屏应用策略；返回实际播放状态（播放器速率 / 网页挂起状态）是否发生了变化。
  @discardableResult
  private func applyPlaybackPolicyReportingChange(for sid: String) -> Bool {
    guard let session = sessions[sid], let content = session.content else { return false }
    let changed: Bool
    let pause: Bool
    switch content {
    case .image:
      return false
    case .video(let renderer):
      pause = shouldPauseByPolicy(sid)
      changed = renderer.applyPaused(pause)
    case .web:
      pause = shouldPauseByPolicy(sid)
      // 网页暂停 / 恢复统一经 setWebPaused（挂起所有 frame 媒体并冻结渲染；状态不变时不重复执行）
      changed = setWebPaused(pause, forScreenID: sid)
    }
    if changed {
      dlog("playback policy for screen \(sid): \(pause ? "pause" : "play") mode=\(playbackMode(forScreenID: sid))")
    }
    return changed
  }

  /// 对所有有视频 / 网页的屏幕逐屏应用播放策略。任一屏实际状态变化时通知界面刷新。
  /// 最后总是发出 `playbackPolicyDidReevaluateNotification`：图片屏没有播放器，策略输入变化（热状态 / 低电量 /
  /// 屏保 / 模式 / 遮挡）时播放状态不变也要让图片连播重新判断搁置。
  func applyPlaybackPolicyToAllScreens() {
    // 模式切换、解除挂起、屏保退出等路径没有遮挡通知：评估前先刷新几何遮挡，避免用过期结果短暂恢复播放
    refreshWindowCoverage()
    var anyChanged = false
    for (sid, session) in sessions where session.renderer?.isPlayable == true {
      if applyPlaybackPolicyReportingChange(for: sid) { anyChanged = true }
    }
    if anyChanged {
      notifyContentChanged()
    } else {
      refreshUIStates()
    }
    NotificationCenter.default.post(name: Self.playbackPolicyDidReevaluateNotification, object: nil)
  }

  // MARK: - 人工暂停

  /// 由用户设置 / 清除「人工暂停」。标记的屏幕不会被自动策略恢复；连播同步暂停 / 恢复推进。
  /// 清除标记不会越过播放策略强行播放。该标记仅清除于：用户手动播放、用户为该屏设置新内容、或清除该屏壁纸。
  func setManuallyPaused(_ paused: Bool, for screen: NSScreen) {
    let sid = screen.dv_displayUUID
    sessions[sid]?.pausedByUser = paused
    dlog("manual pause \(paused ? "set" : "cleared") for \(screen.dv_localizedName)")
    applyPlaybackPolicy(for: sid)
    if paused {
      // 暂停连播推进：清除该屏待触发的图片计时器 / 视频结束观察者
      SlideshowController.shared.holdAdvance(on: screen)
    } else {
      // 恢复连播推进：按当前内容重新装载触发器（仍受统一策略约束）
      SlideshowController.shared.resumeAdvance(on: screen)
    }
    notifyContentChanged()
  }

  /// 某屏的播放状态：人工暂停优先；否则系统挂起或播放策略暂停时为「自动暂停」；其余为播放中。
  /// 网页按实际应用的暂停状态判断（浏览模式下策略性暂停不生效）。空屏视为自动暂停。
  func playState(for screen: NSScreen) -> ScreenPlayState {
    playState(forScreenID: screen.dv_displayUUID)
  }

  func playState(forScreenID sid: String) -> ScreenPlayState {
    guard let session = sessions[sid] else { return .pausedAutomatically }
    if session.pausedByUser { return .pausedByUser }
    if isSystemSuspended || session.content == nil { return .pausedAutomatically }
    if let web = session.web {
      return web.isPaused ? .pausedAutomatically : .playing
    }
    return shouldPauseByPolicy(sid) ? .pausedAutomatically : .playing
  }

  /// 切换指定屏幕的手动播放 / 暂停：人工暂停中则清除标记并按策略恢复；否则设置人工暂停。
  func toggleManualPlayPause(for screen: NSScreen) {
    guard sessions[screen.dv_displayUUID]?.content != nil else { return }
    setManuallyPaused(playState(for: screen) != .pausedByUser, for: screen)
  }

  // MARK: - 同名视频同步

  /// 同步所有屏幕上同一视频文件（按完整路径分组）的播放进度，然后按策略恢复。
  /// 以组内不跟随其它屏幕的视频为基准（跟随者对齐到根屏幕，而不是反过来）。
  func syncSameNamedVideos() {
    dlog("syncSameNamedVideos invoked")
    guard !isSystemSuspended else { return }
    var groups: [String: [VideoRenderer]] = [:]
    for session in sessions.values {
      guard let video = session.video else { continue }
      groups[Self.videoGroupKey(video.url), default: []].append(video)
    }
    let settings = ScreenSettingsStore.shared
    for (key, videos) in groups where videos.count > 1 {
      guard let reference = videos.first(where: { settings.activeLeaderID(forScreenID: $0.screenID) == nil })
              ?? videos.first else { continue }
      dlog("syncing \((key as NSString).lastPathComponent) across \(videos.count) screens")
      for video in videos where video !== reference {
        alignVideo(video, to: reference)
      }
    }
  }

  /// 同一视频文件的分组键（文件按标准化路径，其它按完整 URL）。
  static func videoGroupKey(_ url: URL) -> String {
    url.isFileURL ? url.standardizedFileURL.path : url.absoluteString
  }

  /// 把 `video` 的播放进度对齐到 `reference`：先暂停并 seek，再按当前播放策略恢复（人工暂停的屏幕只对齐不恢复）。
  /// 参考视频尚无播放项时不处理。
  func alignVideo(_ video: VideoRenderer, to reference: VideoRenderer) {
    guard let time = reference.player.currentItem?.currentTime() else { return }
    // 约 0.1 s 容差足以肉眼同步，且避免零容差 seek 触发的逐帧精确解码
    let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
    let sid = video.screenID
    video.player.pause()
    video.player.seek(to: time, toleranceBefore: tolerance, toleranceAfter: tolerance) { _ in
      Task { @MainActor in
        SharedWallpaperWindowManager.shared.applyPlaybackPolicy(for: sid)
      }
    }
  }

  // MARK: - 界面状态

  /// 某屏的可观察界面状态（稳定对象：按需创建，内容变化 / 屏幕断开后仍是同一个）。
  func uiState(forScreenID sid: String) -> ScreenWallpaperState {
    if let state = uiStates[sid] { return state }
    let state = ScreenWallpaperState(screenID: sid)
    uiStates[sid] = state
    state.apply(uiSnapshot(for: sid))
    return state
  }

  private func uiSnapshot(for sid: String) -> ScreenWallpaperState.Snapshot {
    let session = sessions[sid]
    let renderer = session?.renderer
    let kind: ScreenWallpaperState.ContentKind
    switch renderer?.contentType {
    case .video?: kind = .video
    case .image?: kind = .image
    case .web?: kind = .web
    case nil: kind = .none
    }
    return ScreenWallpaperState.Snapshot(
      contentType: kind,
      contentURL: renderer?.url,
      playState: playState(forScreenID: sid),
      storedVolume: storedVolume(forScreenID: sid),
      playbackRate: storedPlaybackRate(forScreenID: sid),
      scaleMode: renderer?.scale ?? WallpaperScaleMode.persisted(forScreenID: sid),
      isBrowsing: session?.isBrowsing ?? false,
      needsReauthorization: session?.needsReauthorization ?? false,
      isShowingWebErrorPage: session?.web?.isShowingErrorPage ?? false)
  }

  /// 刷新某屏的界面状态（仅当界面已请求过该屏的状态对象）。
  func refreshUIState(_ sid: String) {
    uiStates[sid]?.apply(uiSnapshot(for: sid))
  }

  func refreshUIStates() {
    for sid in uiStates.keys { refreshUIState(sid) }
  }

  /// 刷新界面状态并发出 `wallpaperContentDidChange`（旧界面仍据此刷新）。
  func notifyContentChanged() {
    refreshUIStates()
    NotificationCenter.default.post(name: .wallpaperContentDidChange, object: nil)
  }
}
