//
//  ScreenSession.swift
//  Desktop Video
//
//  一块屏幕的全部壁纸状态：壁纸窗口、播放策略用的遮挡检测 overlay、屏保抑制检测 overlay、
//  人工暂停 / 需重新授权 / 浏览模式标记，以及「唯一的」内容渲染器。
//  - 替换内容 = 先建好并校验新渲染器，再 `invalidate()` 旧渲染器（各自释放自己的资源）。
//  - 窗口呈现（层级 / 鼠标 / collectionBehavior / 不透明度）只由 `applyPresentation()` 依据状态推导。
//  生命周期：屏幕接入时创建，屏幕断开时 `tearDown()`。壁纸窗口与遮挡检测 overlay 随内容需要创建、
//  清除壁纸时移除；屏保检测 overlay 跟随屏幕本身（空屏上的全屏应用同样应抑制自动屏保）。
//

import AppKit

@MainActor
final class ScreenSession {
  /// 一屏的内容：三种渲染器之一。
  enum Content {
    case video(VideoRenderer)
    case image(ImageRenderer)
    case web(WebRenderer)

    var renderer: WallpaperRenderer {
      switch self {
      case .video(let renderer): return renderer
      case .image(let renderer): return renderer
      case .web(let renderer): return renderer
      }
    }
  }

  let screenID: String

  private(set) var windowController: WallpaperWindowController?
  /// 播放策略用的遮挡检测 overlay（尺寸随灵敏度变化，居中于屏幕）
  private(set) var occlusionOverlay: NSWindow?
  /// 屏保抑制检测 overlay（全屏，透明）
  private(set) var screensaverOverlay: NSWindow?
  private var occlusionToken: NSObjectProtocol?
  /// 几何遮挡判断的最近结果（管理器定期刷新，见 `WindowCoverage`）：普通窗口合起来盖住了检测 overlay
  private(set) var coveredByWindows = false
  private var screensaverOverlayToken: NSObjectProtocol?

  /// 当前内容（nil = 空屏）
  private(set) var content: Content?
  /// 内容代次：每次发起图片加载 / 替换 / 清除内容时递增，用于丢弃过期的异步解码结果
  private(set) var contentGeneration = 0
  /// 用户人工暂停（自动策略不会恢复）
  var pausedByUser = false
  /// 内容文件不可用（被移动 / 删除、权限失效、所在卷已卸载）时记下的 URL：界面显示「需重新授权」，
  /// 重新授权按钮请求的正是这个文件；卷挂载后据此自动重试。成功装入新内容或清除壁纸时清空。
  var unavailableURL: URL?
  /// 自动路径加载失败、需用户重新授权（或等待所在卷重新挂载）
  var needsReauthorization: Bool { unavailableURL != nil }
  /// 浏览模式（仅网页）；设置时同步给网页渲染器
  private(set) var isBrowsing = false
  /// 浏览模式下最近一次 ESC 的时间戳（双击 ESC 退出）
  var lastBrowseEscTimestamp: TimeInterval?
  /// 屏保呈现中（有内容的壁纸窗口被提升到屏保层）。不保存副本，直接读取管理器的唯一状态。
  private var screensaverPresentation: Bool { SharedWallpaperWindowManager.shared.isScreensaverActive }
  /// 连播切换时延迟写入的配置
  var pendingConfigSave: DispatchWorkItem?

  /// 遮挡检测 overlay 遮挡变化（参数为 overlay 当前是否可见）
  var onOcclusionChange: ((_ visible: Bool) -> Void)?
  /// 屏保检测 overlay 遮挡变化
  var onScreensaverOverlayOcclusionChange: (() -> Void)?

  init(screenID: String) {
    self.screenID = screenID
  }

  private static var desktopLevel: NSWindow.Level { NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow))) }

  // MARK: 内容访问

  var video: VideoRenderer? { if case .video(let r)? = content { return r } else { return nil } }
  var image: ImageRenderer? { if case .image(let r)? = content { return r } else { return nil } }
  var web: WebRenderer? { if case .web(let r)? = content { return r } else { return nil } }
  var renderer: WallpaperRenderer? { content?.renderer }
  var window: NSWindow? { windowController?.window }

  /// 发起一次异步加载：递增并返回代次（结果返回时代次不变才可采用）。
  func beginContentRequest() -> Int {
    contentGeneration += 1
    return contentGeneration
  }

  /// 替换内容：装入新渲染器的视图后立即 invalidate 旧渲染器（释放其播放器 / KVO / 作用域 / 快照 / 重试等），
  /// 递增代次使未完成的异步加载作废，并重新推导窗口呈现。传 nil 清空内容。
  /// 调用方须已完成新内容的校验（validate-before-teardown）。
  func replaceContent(with newContent: Content?) {
    let old = content
    contentGeneration += 1
    content = newContent
    if let renderer = newContent?.renderer, let contentView = window?.contentView {
      renderer.attach(to: contentView)
    }
    if let web = newContent.flatMap({ if case .web(let r) = $0 { return r } else { return nil } }) {
      web.isBrowsing = isBrowsing
    }
    old?.renderer.invalidate()
    applyPresentation()
  }

  /// 设置浏览模式标记（窗口呈现由调用方随后 `applyPresentation()`）。
  func setBrowsing(_ browsing: Bool) {
    isBrowsing = browsing
    lastBrowseEscTimestamp = nil
    web?.setBrowsing(browsing)
  }

  // MARK: 窗口

  /// 确保壁纸窗口与遮挡检测 overlay 存在且铺满屏幕；返回控制器与是否新建。
  @discardableResult
  func ensureWallpaperWindow(on screen: NSScreen, overlayFrame: CGRect) -> (WallpaperWindowController, created: Bool) {
    let created: Bool
    let controller: WallpaperWindowController
    if let existing = windowController {
      controller = existing
      existing.start(on: screen)
      created = false
    } else {
      let frame = screen.frame
      let win = WallpaperWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
      win.hasShadow = false
      win.contentView = NSView(frame: frame)
      controller = WallpaperWindowController(window: win)
      windowController = controller
      applyPresentation()
      controller.start(on: screen)
      created = true
    }
    // 控制器存在但 overlay 可能已被移除：补建，保证遮挡检测不丢失
    ensureOcclusionOverlay(frame: overlayFrame, screenName: screen.dv_localizedName)
    return (controller, created)
  }

  /// 移除壁纸窗口与遮挡检测 overlay（清除壁纸时；屏保检测 overlay 保留）。
  func removeWallpaperWindow() {
    removeOcclusionOverlay()
    windowController?.stop()
    windowController = nil
  }

  private func makeOverlay(frame: CGRect, level: NSWindow.Level) -> NSWindow {
    let overlay = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    overlay.hasShadow = false
    overlay.level = level
    overlay.isOpaque = false
    overlay.backgroundColor = .clear  // keep fully transparent for occlusion checks
    overlay.ignoresMouseEvents = true
    // alpha 为 0 的窗口可能不参与遮挡计算：几乎不可见但仍参与
    overlay.alphaValue = 0.0001
    overlay.collectionBehavior = [.canJoinAllSpaces, .stationary]
    overlay.isReleasedWhenClosed = false
    // 屏保呈现中新建的 overlay 先不显示，退出屏保时统一恢复
    if !screensaverPresentation { overlay.orderFrontRegardless() }
    return overlay
  }

  /// 遮挡检测 overlay：必须高于屏保检测 overlay，但仍低于普通窗口。窗口与观察者同生同灭。
  private func ensureOcclusionOverlay(frame: CGRect, screenName: String) {
    guard occlusionOverlay == nil else { return }
    let overlay = makeOverlay(frame: frame, level: Self.desktopLevel + 2)
    occlusionToken = NotificationCenter.default.addObserver(
      forName: NSWindow.didChangeOcclusionStateNotification, object: overlay, queue: .main
    ) { [weak self, weak overlay] _ in
      MainActor.assumeIsolated {
        guard let self, let overlay else { return }
        self.onOcclusionChange?(overlay.occlusionState.contains(.visible))
      }
    }
    occlusionOverlay = overlay
    dlog("created occlusion overlay on \(screenName) level=\(overlay.level.rawValue)")
  }

  private func removeOcclusionOverlay() {
    if let token = occlusionToken { NotificationCenter.default.removeObserver(token) }
    occlusionToken = nil
    occlusionOverlay?.orderOut(nil)
    occlusionOverlay = nil
    coveredByWindows = false
  }

  /// 屏保检测 overlay：位于遮挡检测 overlay 之下、壁纸窗口之上。
  func ensureScreensaverOverlay(on screen: NSScreen) {
    guard screensaverOverlay == nil else { return }
    let overlay = makeOverlay(frame: screen.frame, level: Self.desktopLevel + 1)
    screensaverOverlayToken = NotificationCenter.default.addObserver(
      forName: NSWindow.didChangeOcclusionStateNotification, object: overlay, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.onScreensaverOverlayOcclusionChange?() }
    }
    screensaverOverlay = overlay
    dlog("created screensaver overlay on \(screen.dv_localizedName)")
  }

  /// 屏保检测 overlay 是否显示中且被完全遮挡（全屏应用 / 视频播放中）。
  var isScreensaverOverlayCovered: Bool {
    guard let overlay = screensaverOverlay else { return false }
    return overlay.isVisible && !overlay.occlusionState.contains(.visible)
  }

  /// 该屏是否被完全遮挡（仅看自己的遮挡检测 overlay）。overlay 未显示或处于浏览模式时视为可见。
  /// 窗口服务器报告被遮挡，或几何判断发现普通窗口（含毛玻璃 / 半透明窗口）盖住了检测区域，都算被遮挡。
  var isOccluded: Bool {
    if isBrowsing { return false }
    guard let overlay = occlusionOverlay, overlay.isVisible else { return false }
    return !overlay.occlusionState.contains(.visible) || coveredByWindows
  }

  /// 按几何遮挡结果更新 `coveredByWindows`；返回是否变化。overlay 不存在或未显示时为 false。
  /// `windowBounds`：当前普通层窗口的 bounds（CoreGraphics 全局坐标）。
  func updateWindowCoverage(windowBounds: [CGRect], primaryScreenHeight: CGFloat) -> Bool {
    var covered = false
    if let overlay = occlusionOverlay, overlay.isVisible {
      let target = WindowCoverage.cgRect(fromAppKit: overlay.frame, primaryScreenHeight: primaryScreenHeight)
      covered = WindowCoverage.isCovered(target, by: windowBounds)
    }
    guard covered != coveredByWindows else { return false }
    coveredByWindows = covered
    return true
  }

  /// 重设壁纸窗口与两个 overlay 的 frame（分辨率 / 排列变化后，只改 frame 不重建窗口）。
  func reframe(to screen: NSScreen, overlayFrame: CGRect) {
    let screenFrame = screen.frame
    if let win = window, win.frame != screenFrame {
      dlog("reframe wallpaper window on \(screen.dv_localizedName) to \(screenFrame)")
      win.setFrame(screenFrame, display: false)
    }
    if let overlay = occlusionOverlay, overlay.frame != overlayFrame {
      dlog("reframe occlusion overlay on \(screen.dv_localizedName)")
      overlay.setFrame(overlayFrame, display: false)
    }
    if let saverOverlay = screensaverOverlay, saverOverlay.frame != screenFrame {
      saverOverlay.setFrame(screenFrame, display: false)
    }
    // 分辨率 / 缩放因子变化后，图片可能需要以更高分辨率重新解码
    image?.redecodeIfNeeded(for: screen)
  }

  /// 本会话是否拥有该窗口（壁纸窗口 / 任一 overlay / 网页元素全屏窗口不算）。
  func owns(_ window: NSWindow) -> Bool {
    self.window === window || occlusionOverlay === window || screensaverOverlay === window
  }

  // MARK: 呈现

  /// 依据状态推导壁纸窗口的全部呈现属性（唯一的修改点）：
  /// - 屏保呈现且有内容：屏保层、忽略鼠标（只负责显示；点击落到其下同为屏保层的黑色背景窗口，由屏保输入监听处理，
  ///   因此进入屏保的输入宽限期内点击也不会传给网页壁纸）、可在全屏空间显示；
  /// - 浏览模式：普通层、接收鼠标、可成为 key；
  /// - 其余：桌面层、忽略鼠标、所有空间 + 固定。
  /// 不透明度：网页不透明；视频除自定义缩放外不透明；图片只有「填充」不透明；空屏透明。
  /// 透明度（alpha）：提升到屏保层时置 0，非屏保呈现时恢复为 1（屏保的淡入由屏保控制器负责）。
  func applyPresentation() {
    guard let win = window else { return }
    let level: NSWindow.Level
    let ignoresMouse: Bool
    let behavior: NSWindow.CollectionBehavior
    let becomesKey: Bool
    if screensaverPresentation && content != nil {
      level = .screenSaver
      ignoresMouse = true
      behavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
      becomesKey = false
    } else if isBrowsing {
      level = .normal
      ignoresMouse = false
      behavior = [.canJoinAllSpaces, .stationary]
      becomesKey = true
    } else {
      level = Self.desktopLevel
      ignoresMouse = true
      behavior = [.canJoinAllSpaces, .stationary]
      becomesKey = false
    }
    // 刚提升到屏保层时先把透明度归零：层级变化立即生效，否则在屏保控制器设置淡入起点之前，
    // 不透明的壁纸会短暂盖住所有窗口（之后的淡入由屏保控制器负责）
    if level == .screenSaver && win.level != .screenSaver { win.alphaValue = 0 }
    if win.level != level { win.level = level }
    if win.ignoresMouseEvents != ignoresMouse { win.ignoresMouseEvents = ignoresMouse }
    if win.collectionBehavior != behavior { win.collectionBehavior = behavior }
    if let wallpaperWindow = win as? WallpaperWindow, wallpaperWindow.allowsBecomeKey != becomesKey {
      wallpaperWindow.allowsBecomeKey = becomesKey
    }
    if !screensaverPresentation && win.alphaValue != 1 { win.alphaValue = 1 }

    let opaque: Bool
    switch content {
    case .web?: opaque = true
    case .video(let renderer)?: opaque = !renderer.scale.isCustom
    case .image(let renderer)?: opaque = renderer.scale == .fill
    case nil: opaque = false
    }
    if win.isOpaque != opaque {
      dlog("wallpaper window opaque=\(opaque) for screen \(screenID)")
      win.isOpaque = opaque
      win.backgroundColor = opaque ? .black : .clear
    }
  }

  // MARK: 拆除

  /// 屏幕断开：释放内容与所有窗口 / 观察者。
  func tearDown() {
    pendingConfigSave?.cancel()
    pendingConfigSave = nil
    replaceContent(with: nil)
    removeWallpaperWindow()
    if let token = screensaverOverlayToken { NotificationCenter.default.removeObserver(token) }
    screensaverOverlayToken = nil
    screensaverOverlay?.orderOut(nil)
    screensaverOverlay = nil
    onOcclusionChange = nil
    onScreensaverOverlayOcclusionChange = nil
  }
}
