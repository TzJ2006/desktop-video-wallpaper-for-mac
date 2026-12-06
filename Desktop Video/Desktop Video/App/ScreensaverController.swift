//
//  ScreensaverController.swift
//  desktop video
//

import AppKit
import SwiftUI
import Combine
import CoreGraphics
import IOKit

/// 屏保控制器：空闲计时、抑制判断、进入 / 退出、黑色背景窗口、时钟窗口与刷新、输入监听与退出、
/// 前台应用交还、屏保期间显示器热插拔、会话代次与手动启动。
/// AppDelegate 只负责转发菜单动作与生命周期事件；设置由 `ScreensaverSettings` 经 didSet 通知。
@MainActor
final class ScreensaverController {
    static let shared = ScreensaverController()

    /// 时钟中心在屏幕高度上的位置（自下而上的比例）
    private let clockVerticalPositionFactor: CGFloat = 0.85
    /// 进入屏保后多久才安装输入监听（宽限期：吸收进入时的残余输入、鼠标余动与激活过程，非等待某个任务完成）
    private let inputArmDelay: TimeInterval = 0.5
    /// 鼠标移动超过该距离才关闭屏保
    private let dismissMoveThreshold: CGFloat = 10
    /// 宽限期结束时本应用仍未成为前台：重试激活后再等这么久确认
    private let activationRetryGrace: TimeInterval = 0.5
    /// 自动屏保因激活被系统拒绝而退出时的系统空闲时间：此后用户没有任何输入（空闲时间未回落）期间不再自动进入，
    /// 避免「进入 → 激活被拒 → 退出」每隔几秒循环
    private var activationRefusedAtIdle: TimeInterval?

    /// 屏保是否正在运行
    private(set) var isActive = false

    // MARK: 计时与会话

    /// 屏保空闲检测计时器：一次性计时器，在「预计达到空闲阈值」的时刻触发，触发时再读空闲时间并按需重排
    private var idleTimer: Timer?
    /// 屏保会话代次：每次进入屏保递增，用于丢弃上一次会话残留的异步回调
    private var session = 0
    /// 屏保启动后延迟安装输入监听的任务；屏保提前关闭时取消，避免关闭后才装上全局监听
    private var eventMonitorInstallWorkItem: DispatchWorkItem?
    private var eventMonitors: [Any] = []
    private var cancellables = Set<AnyCancellable>()
    private var started = false

    // MARK: 窗口

    // 独立时钟窗口（per-screen UUID → NSWindow）
    private var clockWindows: [String: NSWindow] = [:]
    // 屏保期间每块屏幕的不透明黑色背景窗口（per-screen UUID → NSWindow），位于壁纸与时钟之下，
    // 保证透明壁纸（图片 / 自定义缩放）或无壁纸的屏幕都不会透出下面的工作窗口
    private var blackWindows: [String: NSWindow] = [:]
    /// 本次屏保中被提升到屏保层级的壁纸窗口所在屏幕（仅有壁纸内容的屏幕）
    private var raisedScreenIDs: Set<String> = []
    /// 屏保期间接收键盘的窗口（某块屏幕的黑色背景窗口），配合本地事件监听可靠退出屏保
    private weak var inputWindow: NSWindow?
    /// 输入监听已安装；之前的残余输入与激活过程不会关闭屏保
    private var inputArmed = false
    /// 监听安装时的鼠标位置；鼠标移动超过阈值才关闭屏保，避免刚手动启动时鼠标余动立即退出
    private var mouseOrigin: NSPoint = .zero
    /// 进入屏保前的前台应用；屏保为接收键盘而激活本应用，退出后把前台交还给它
    private var appActiveBeforeScreensaver: NSRunningApplication?

    // MARK: 时钟

    private var clockTimer: Timer?
    /// 屏保会话内复用的日期 / 时间格式器（进入屏保时按当前区域创建，退出时释放）
    private var clockDateFormatter: DateFormatter?
    private var clockTimeFormatter: DateFormatter?
    // 时钟尺寸缓存：时间为等宽数字(HH:mm:ss)整体宽度恒定，仅日期按天变化时才需重新测量，
    // 借此避免每秒在“在屏” NSHostingView 上读取 fittingSize（曾触发 _NSDetectedLayoutRecursion）。
    private var cachedClockSize: CGSize = .zero
    private var lastClockDateForSizing: String = ""
    // 仅用于离屏测量尺寸的 host，永不加入任何窗口，故读取其 fittingSize 不会与在屏布局发生递归。
    private lazy var clockSizingHost = NSHostingView(rootView: ScreensaverClockHighlight(dateText: "", timeText: ""))

    private var settings: ScreensaverSettings { .shared }
    private var manager: SharedWallpaperWindowManager { .shared }

    private init() {}

    // MARK: - 启动与外部事件

    /// 启动时调用一次（applicationDidFinishLaunching）：注册观察者并按当前设置开始空闲计时。
    func start() {
        guard !started else { return }
        started = true
        dlog("ScreensaverController.start")

        // 系统挂起（息屏 / 睡眠 / 锁屏 / 切换用户）变化：挂起时关闭屏保并停止空闲计时，恢复后重新计时
        NotificationCenter.default.publisher(for: SharedWallpaperWindowManager.systemSuspensionDidChangeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.systemSuspensionDidChange()
                }
            }
            .store(in: &cancellables)

        // 屏保运行中显示器接入 / 移除 / 分辨率变化：等管理器完成收敛（会话增删、内容恢复已发起、frame 已重设、
        // 策略已重新应用）后再增删并重设屏保窗口（收敛通知在主线程发出）
        NotificationCenter.default.publisher(for: SharedWallpaperWindowManager.screensDidReconcileNotification)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.screensDidReconcile()
                }
            }
            .store(in: &cancellables)

        // 屏保运行中某屏晚到的内容（新接入屏幕的图片在后台解码完成、内容恢复）：把它的壁纸窗口提升到黑色背景之上
        NotificationCenter.default.publisher(for: .wallpaperContentDidChange)
            .sink { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.raiseLateWallpaperWindows()
                }
            }
            .store(in: &cancellables)

        // 屏保检测 overlay 的遮挡变化（全屏应用 / 视频）可能改变抑制状态：重新评估并重排空闲计时
        manager.onScreensaverSuppressionMayHaveChanged = { [weak self] in
            self?.startIdleTimer()
        }

        // 按当前设置启动屏保空闲计时
        startIdleTimer()
    }

    /// 设置变化（由 ScreensaverSettings 的 didSet 调用）。
    /// - Parameter wasEnabled: 变化前的自动屏保开关。
    func settingsDidChange(wasEnabled: Bool) {
        dlog("screensaver settings changed enabled=\(settings.isEnabled) delayMinutes=\(settings.delayMinutes)")
        // 屏保运行中用户关闭了自动屏保开关：立即关闭屏保窗口。
        // 只在开关「由开变关」时关闭，手动启动的屏保（开关本就关闭）不受延迟等其他设置变化影响。
        if wasEnabled, !settings.isEnabled, isActive {
            exit()
        }
        startIdleTimer()
    }

    /// 应用变为前台（AppDelegate 转发）。
    func applicationDidBecomeActive() {
        // 进入屏保时会主动激活本应用，因此激活不再关闭屏保（退出交给输入监听）；
        // 激活时 AppKit 可能把主窗口设为 key，这里把 key 交回屏保输入窗口。
        if isActive {
            makeInputWindowKey()
        }
    }

    /// 应用失去前台（AppDelegate 转发）。
    func applicationDidResignActive() {
        if isActive {
            // 屏保接管输入后本应用失去前台（如用户切换应用 / 调度中心）：视为用户操作，关闭屏保，
            // 避免屏保层窗口继续盖住已在前台的其他应用。监听装好之前（激活过程中）不处理。
            if inputArmed {
                exit()
            }
        } else {
            startIdleTimer()
        }
    }

    /// 系统挂起状态变化：挂起时关闭屏保并停止空闲计时；恢复后重新计时。
    private func systemSuspensionDidChange() {
        let suspended = manager.isSystemSuspended
        dlog("systemSuspensionDidChange suspended=\(suspended)")
        if suspended {
            stopIdleTimer()
            if isActive {
                // 显示器已休眠 / 已锁屏：屏保没有意义，关闭并让播放随挂起状态暂停
                exit()
            }
        } else {
            startIdleTimer()
        }
    }

    // MARK: - 空闲计时

    /// 停止空闲计时器。
    private func stopIdleTimer() {
        if idleTimer != nil {
            dlog("stopScreensaverTimer")
        }
        idleTimer?.invalidate()
        idleTimer = nil
    }

    /// （重新）安排屏保空闲检测。可频繁调用（幂等）：每次都按「延迟 − 当前空闲时间」计算下一次检查时刻，
    /// 因此不会因被反复调用而推迟屏保；若已有计时器且触发时刻基本一致则保留不动。
    /// 屏保开关关闭、系统挂起、被遮挡抑制或正在屏保中时不安排计时器（不做任何轮询）。
    /// 开关关闭时只停止计时，不关闭屏保：运行中关掉开关由 settingsDidChange 处理，手动启动的屏保与自动开关无关。
    func startIdleTimer() {
        guard settings.isEnabled else {
            stopIdleTimer()
            return
        }
        guard !isActive else {
            dlog("Screensaver not started: is already in screensaver.")
            stopIdleTimer()
            return
        }
        guard !manager.isSystemSuspended else {
            dlog("Screensaver not started: system suspended (displays asleep / locked / session inactive)")
            stopIdleTimer()
            return
        }
        if manager.isScreensaverSuppressedByOcclusion {
            dlog("Screensaver not started: a screensaver overlay fully covered")
            stopIdleTimer()
            return
        }
        let delaySeconds = settings.delaySeconds
        let idle = Self.systemIdleTime()
        // 至少等待 5 秒，避免空闲时间读数抖动时频繁触发；上次因激活被拒退出后等满一个完整延迟再检查
        let remaining = activationRefusedAtIdle != nil ? delaySeconds : max(delaySeconds - idle, 5)
        let fireDate = Date().addingTimeInterval(remaining)
        if let timer = idleTimer, timer.isValid,
           abs(timer.fireDate.timeIntervalSince(fireDate)) < 1 {
            return
        }
        idleTimer?.invalidate()
        let timer = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.idleTimerFired()
            }
        }
        // 允许系统合并唤醒：容差为剩余时间的 10%（1~30 秒）
        timer.tolerance = min(max(remaining * 0.1, 1), 30)
        RunLoop.main.add(timer, forMode: .common)
        idleTimer = timer
        dlog("startScreensaverTimer delaySeconds=\(delaySeconds) idle=\(Int(idle)) nextCheckIn=\(Int(remaining))s")
    }

    /// 一次性空闲计时器触发：直接尝试自动进入屏保（会重新读取空闲时间，未达阈值时按剩余时间重排）。
    private func idleTimerFired() {
        idleTimer = nil
        enter(automatic: true)
    }

    /// 获取系统级用户空闲时间（秒）。读取 IOHIDSystem 的 HIDIdleTime（已验证可在沙盒内使用），
    /// 读取失败时回退到 CGEventSource。一次性计时器下每个延迟周期只调用一两次。
    private static func systemIdleTime() -> TimeInterval {
        if let idle = hidIdleTimeFromIORegistry() { return idle }
        if let anyInput = CGEventType(rawValue: ~0) {
            let idle = CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyInput)
            if idle.isFinite, idle >= 0 { return idle }
        }
        return 0
    }

    /// 从 IOHIDSystem 读取 HIDIdleTime（纳秒）并换算为秒；失败返回 nil。
    private static func hidIdleTimeFromIORegistry() -> TimeInterval? {
        let entry = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOHIDSystem"))
        guard entry != 0 else { return nil }
        defer { IOObjectRelease(entry) }
        guard let value = IORegistryEntryCreateCFProperty(entry, "HIDIdleTime" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? NSNumber else {
            return nil
        }
        return TimeInterval(value.uint64Value) / 1_000_000_000
    }

    // MARK: - 进入屏保

    /// 菜单 / 快捷键等手动入口：不写入（也不依赖）自动屏保开关，不检查空闲时间，不受全屏应用遮挡抑制。
    func startManually() {
        dlog("manualRunScreensaver")
        activationRefusedAtIdle = nil
        enter(automatic: false)
    }

    /// 进入屏保。
    /// - Parameter automatic: 由空闲计时触发时为 true：要求自动屏保开关打开，重新检查空闲时间，
    ///   并在全屏应用 / 视频遮挡屏保检测窗口时放弃。手动入口（false）不依赖开关、不受遮挡抑制。
    private func enter(automatic: Bool) {
        dlog("runScreenSaver automatic=\(automatic) isInScreensaver=\(isActive)")
        if isActive { return }

        // 显示器休眠 / 锁屏 / 会话切出时不启动屏保（否则会在黑屏下播放视频）
        if manager.isSystemSuspended {
            dlog("Screensaver not started: system suspended")
            return
        }
        if automatic {
            guard settings.isEnabled else { return }
            // 上次自动屏保因激活被拒而退出：用户此后没有任何输入时不再尝试（空闲时间回落说明有过输入）
            if let refusedIdle = activationRefusedAtIdle {
                if Self.systemIdleTime() >= refusedIdle {
                    dlog("Screensaver not started: activation was refused and there has been no input since")
                    startIdleTimer()
                    return
                }
                activationRefusedAtIdle = nil
            }
            // 空闲未达阈值（期间用户有操作）：放弃本次并按剩余时间重新计时
            if Self.systemIdleTime() < settings.delaySeconds {
                dlog("Screensaver not started: idle time below threshold")
                startIdleTimer()
                return
            }
            // 若全屏覆盖窗口被完全遮挡（全屏应用 / 视频播放中），则取消自动进入屏保
            if manager.isScreensaverSuppressedByOcclusion {
                dlog("Screensaver not started: overlay fully covered")
                startIdleTimer()
                return
            }
        }

        isActive = true
        session += 1
        inputArmed = false
        stopIdleTimer()
        dlog("Starting screensaver mode")

        // 管理器：退出所有浏览模式、标记屏保、隐藏两类检测 overlay（避免屏保期间触发遮挡暂停 / 抑制判断），
        // 把有内容的壁纸窗口提升到屏保层（层级 / 鼠标 / collectionBehavior 只由 ScreenSession.applyPresentation 设置），
        // 并按屏保规则重新应用播放策略（复用现有播放器，不重建、不重写历史 / 书签、不打断连播；
        // 屏保期间策略只尊重人工暂停与系统挂起）。本控制器只负责之后的窗口次序与淡入。
        // 不持有防息屏 / 防睡眠断言：显示器按系统自身的息屏时间休眠，届时经系统挂起通知关闭屏保。
        manager.setScreensaverPresentation(true)

        // 本次屏保会话使用的格式器（按当前区域创建一次，避免每秒新建）
        let dateFormatter = DateFormatter()
        dateFormatter.locale = Locale.current
        dateFormatter.dateFormat = DateFormatter.dateFormat(fromTemplate: "EEEEMMMMd", options: 0, locale: Locale.current)
        let timeFormatter = DateFormatter()
        timeFormatter.locale = Locale.current
        timeFormatter.dateFormat = "HH:mm:ss"
        clockDateFormatter = dateFormatter
        clockTimeFormatter = timeFormatter

        // 屏保期间隐藏迷你控制器，避免遮挡屏保画面与时钟；退出后再恢复
        MiniControllerWindowController.shared.hideForScreensaver()

        // 1. 每块屏幕都先放一个不透明黑色背景窗口；有壁纸内容的屏幕再把壁纸窗口提升到其上方
        raisedScreenIDs.removeAll()
        let now = Date()
        let dateText = dateFormatter.string(from: now)
        let timeText = timeFormatter.string(from: now)
        // 遮罩图对所有屏幕相同（同一文字、同一尺寸），只渲染一次
        var sharedMask: CGImage?
        for screen in NSScreen.screens {
            let windows = addWindows(for: screen, dateText: dateText, timeText: timeText, sharedMask: &sharedMask)
            fadeIn(windows, duration: 1.0)
        }
        dlog("screensaver shows \(raisedScreenIDs.count) wallpaper screen(s)")

        // 确保时钟窗口位于被提升的壁纸之上（未提升的屏幕时钟已在黑色背景之上）
        keepClocksAboveRaisedWallpapers()

        // 开始更新时钟标签：对齐到下一个整秒触发，带少量容差以便系统合并唤醒
        updateClockLabels()
        clockTimer?.invalidate()
        let nextSecond = Date(timeIntervalSinceReferenceDate: floor(Date().timeIntervalSinceReferenceDate) + 1.02)
        let tick = Timer(fire: nextSecond, interval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.updateClockLabels()
            }
        }
        tick.tolerance = 0.05
        RunLoop.main.add(tick, forMode: .common)
        clockTimer = tick

        // 2. 激活本应用并让一个屏保窗口成为 key：键盘事件才会送到本应用、被本地监听收到
        //    （沙盒应用没有辅助功能权限，全局监听收不到键盘事件；未激活时按键会落到下层应用）。
        let frontmost = NSWorkspace.shared.frontmostApplication
        appActiveBeforeScreensaver = (frontmost?.processIdentifier == NSRunningApplication.current.processIdentifier) ? nil : frontmost
        chooseInputWindow(screens: NSScreen.screens)
        NSApp.activate(ignoringOtherApps: true)
        makeInputWindowKey()

        // 3. 宽限期后再添加事件监听器（避免进入屏保时的残余输入与激活过程立刻关闭屏保）
        removeEventMonitors()
        eventMonitorInstallWorkItem?.cancel()
        let session = self.session
        let installWork = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                // 屏保已在宽限期内关闭（或已开始新会话）时不再安装，避免遗留系统级监听
                guard self.isActive, self.session == session else {
                    dlog("skip installing screensaver event monitors: session ended")
                    return
                }
                self.eventMonitorInstallWorkItem = nil
                self.installEventMonitors()
                self.verifyActivation(session: session)
            }
        }
        eventMonitorInstallWorkItem = installWork
        DispatchQueue.main.asyncAfter(deadline: .now() + inputArmDelay, execute: installWork)
    }

    /// 为一块屏幕创建屏保窗口：不透明黑色背景窗口 + 时钟窗口；该屏有壁纸内容时把壁纸窗口提升到黑色背景之上。
    /// 新窗口初始 alpha 为 0，返回需要淡入的窗口（含被提升的壁纸窗口）。进入屏保与屏保期间接入新屏幕共用。
    /// - Parameter sharedMask: 各屏共用的时钟遮罩图（文字与尺寸相同），首次需要时渲染。
    private func addWindows(for screen: NSScreen, dateText: String, timeText: String,
                            sharedMask: inout CGImage?) -> [NSWindow] {
        let id = screen.dv_displayUUID
        dlog("addScreensaverWindows screen id = \(id)")

        // 以「是否有壁纸内容」判断：启动时每块屏幕都有空的透明壁纸窗口，不能以窗口是否存在为准
        let wallpaperWindow: NSWindow? = manager.screenContent[id] != nil
            ? manager.windowControllers[id]?.window : nil

        // === 黑色背景窗口（所有屏幕）：挡住下面的一切，透明壁纸的空白处显示为黑色 ===
        let blackWin = ScreensaverBackingWindow(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        blackWin.isOpaque = true
        blackWin.backgroundColor = .black
        blackWin.hasShadow = false
        blackWin.ignoresMouseEvents = false
        blackWin.acceptsMouseMovedEvents = true
        blackWin.isReleasedWhenClosed = false
        blackWin.level = .screenSaver
        blackWin.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        blackWin.alphaValue = 0
        blackWin.orderFrontRegardless()
        blackWindows[id] = blackWin

        let referenceFrame: NSRect
        let referenceWindowNumber: Int
        if let wallpaperWindow {
            // === 有壁纸内容：管理器已把它提升到屏保层（层级 / 鼠标 / collectionBehavior）；
            //     这里只负责淡入起点与次序：置于黑色背景之上。退出时管理器恢复全部呈现属性（含 alpha） ===
            prepareRaisedWallpaperWindow(wallpaperWindow, above: blackWin, screenID: id)
            referenceFrame = wallpaperWindow.frame
            referenceWindowNumber = wallpaperWindow.windowNumber
        } else {
            referenceFrame = screen.frame
            referenceWindowNumber = blackWin.windowNumber
        }

        // === 时钟窗口（两种屏幕共用） ===
        let clockWin = NSWindow(
            contentRect: referenceFrame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        clockWin.isOpaque = false
        clockWin.backgroundColor = .clear
        clockWin.hasShadow = false
        clockWin.ignoresMouseEvents = true
        clockWin.isReleasedWhenClosed = false
        clockWin.level = .screenSaver
        clockWin.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let highlightHost = NSHostingView(rootView: ScreensaverClockHighlight(dateText: dateText, timeText: timeText))
        let clockSize = highlightHost.fittingSize
        let clockFrame = clockFrame(in: CGRect(origin: .zero, size: referenceFrame.size), clockSize: clockSize)
        highlightHost.frame = clockFrame
        highlightHost.wantsLayer = true
        highlightHost.layer?.backgroundColor = .clear

        if wallpaperWindow != nil {
            // 有壁纸：使用毛玻璃 + 高光
            let blurView = NSVisualEffectView(frame: clockFrame)
            blurView.blendingMode = .behindWindow
            blurView.material = .hudWindow
            blurView.state = .active
            blurView.wantsLayer = true
            blurView.autoresizingMask = []

            if sharedMask == nil {
                sharedMask = ScreensaverClockMask.render(dateText: dateText, timeText: timeText, size: clockSize)
            }
            let maskLayer = CALayer()
            maskLayer.frame = blurView.bounds
            maskLayer.contents = sharedMask
            maskLayer.contentsGravity = .resize
            blurView.layer?.mask = maskLayer

            clockWin.contentView?.addSubview(blurView)
        }
        // 无壁纸：黑色背景上直接显示白色文字（不需要毛玻璃）
        clockWin.contentView?.addSubview(highlightHost)

        clockWin.alphaValue = 0
        clockWin.order(.above, relativeTo: referenceWindowNumber)
        clockWindows[id] = clockWin

        return [wallpaperWindow, blackWin, clockWin].compactMap { $0 }
    }

    /// 时钟在给定内容区域中的 frame：水平居中，垂直位于 clockVerticalPositionFactor 处。
    private func clockFrame(in bounds: CGRect, clockSize: CGSize) -> CGRect {
        let originX = (bounds.width - clockSize.width) / 2
        let originY = bounds.height * clockVerticalPositionFactor - clockSize.height / 2
        return CGRect(origin: CGPoint(x: originX, y: originY), size: clockSize)
    }

    /// 屏保窗口淡入到不透明。
    private func fadeIn(_ windows: [NSWindow], duration: TimeInterval) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for win in windows {
                win.animator().alphaValue = 1
            }
        }, completionHandler: nil)
    }

    /// 屏保层的壁纸窗口：透明度归零作为淡入起点，并排在该屏黑色背景之上。
    private func prepareRaisedWallpaperWindow(_ wallpaperWindow: NSWindow, above blackWin: NSWindow, screenID id: String) {
        wallpaperWindow.contentView?.wantsLayer = true
        wallpaperWindow.alphaValue = 0
        wallpaperWindow.order(.above, relativeTo: blackWin.windowNumber)
        raisedScreenIDs.insert(id)
    }

    /// 屏保期间某屏才有了内容（新接入屏幕的图片解码完成、内容恢复等）：管理器已把它的壁纸窗口提升到屏保层，
    /// 这里把它排到黑色背景之上、淡入，并让时钟保持在最上。
    private func raiseLateWallpaperWindows() {
        guard isActive else { return }
        var raised: [NSWindow] = []
        for (sid, blackWin) in blackWindows where !raisedScreenIDs.contains(sid) {
            guard manager.screenContent[sid] != nil,
                  let wallpaperWindow = manager.windowControllers[sid]?.window,
                  wallpaperWindow.level == .screenSaver else { continue }
            dlog("screensaver raises late wallpaper window on screen \(sid)")
            prepareRaisedWallpaperWindow(wallpaperWindow, above: blackWin, screenID: sid)
            raised.append(wallpaperWindow)
        }
        guard !raised.isEmpty else { return }
        keepClocksAboveRaisedWallpapers()
        fadeIn(raised, duration: 0.5)
    }

    /// 时钟保持在被提升的壁纸之上。
    private func keepClocksAboveRaisedWallpapers() {
        for sid in raisedScreenIDs {
            if let clockWin = clockWindows[sid], let wallpaperWin = manager.windowControllers[sid]?.window {
                clockWin.order(.above, relativeTo: wallpaperWin.windowNumber)
            }
        }
    }

    // MARK: - 屏保期间的屏幕变化

    /// 管理器完成了一次屏幕收敛（接入 / 断开显示器、分辨率或排列变化、唤醒）。仅在屏保运行时处理。
    private func screensDidReconcile() {
        guard isActive else { return }
        refreshWindowsForScreenChange()
    }

    /// 屏保运行中按当前屏幕重建屏保窗口集合：移除已断开屏幕的窗口、为新屏幕补建、其余按新 frame 重设。
    private func refreshWindowsForScreenChange() {
        let screens = NSScreen.screens
        let activeIDs = Set(screens.map { $0.dv_displayUUID })
        dlog("screensaver screen change: active=\(activeIDs.count) clocks=\(clockWindows.count)")

        // 1. 已断开的屏幕：直接移除其黑色背景与时钟窗口（壁纸窗口由壁纸管理器清理）
        let goneIDs = Set(clockWindows.keys).union(blackWindows.keys).subtracting(activeIDs)
        for sid in goneIDs {
            clockWindows.removeValue(forKey: sid)?.orderOut(nil)
            if let blackWin = blackWindows.removeValue(forKey: sid) {
                if inputWindow === blackWin { inputWindow = nil }
                blackWin.orderOut(nil)
            }
            raisedScreenIDs.remove(sid)
        }

        // 2. 仍在的屏幕重设 frame；新屏幕补建窗口
        let now = Date()
        let dateText = clockDateFormatter?.string(from: now) ?? ""
        let timeText = clockTimeFormatter?.string(from: now) ?? ""
        var sharedMask: CGImage?
        var newWindows: [NSWindow] = []
        for screen in screens {
            let sid = screen.dv_displayUUID
            if let clockWin = clockWindows[sid] {
                // 时钟窗口与壁纸窗口 / 黑色背景同尺寸（均铺满屏幕）；时钟位置由 updateClockLabels 按新尺寸重算
                if let blackWin = blackWindows[sid], blackWin.frame != screen.frame {
                    blackWin.setFrame(screen.frame, display: false)
                }
                if clockWin.frame != screen.frame {
                    clockWin.setFrame(screen.frame, display: false)
                }
            } else {
                newWindows += addWindows(for: screen, dateText: dateText, timeText: timeText, sharedMask: &sharedMask)
            }
        }

        // 屏保呈现期间管理器新建的检测 overlay 不会显示，播放策略也已在收敛末尾按屏保规则重新应用
        if !newWindows.isEmpty {
            fadeIn(newWindows, duration: 0.5)
        }

        // 3. 时钟保持在被提升的壁纸之上；输入窗口所在屏幕被移除时改用其他屏幕的黑色背景
        keepClocksAboveRaisedWallpapers()
        if inputWindow == nil {
            chooseInputWindow(screens: screens)
            makeInputWindowKey()
        }

        // 4. 按新尺寸重新布局所有时钟
        updateClockLabels()
    }

    // MARK: - 输入监听与退出

    /// 本地监听的用户输入事件（应用已激活时键盘 / 鼠标都会送到这里）。
    private static let localEventMask: NSEvent.EventTypeMask = [
        .keyDown, .flagsChanged,
        .leftMouseDown, .rightMouseDown, .otherMouseDown,
        .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
        .scrollWheel, .magnify, .swipe, .rotate,
    ]
    /// 全局监听仅作鼠标兜底（激活失败时）：全局键盘事件需要辅助功能权限，沙盒应用收不到。
    private static let globalEventMask: NSEvent.EventTypeMask = [
        .leftMouseDown, .rightMouseDown, .otherMouseDown,
        .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
        .scrollWheel,
    ]

    /// 选择接收键盘的屏保窗口：主屏的黑色背景，否则任一黑色背景。
    private func chooseInputWindow(screens: [NSScreen]) {
        let inputScreenID = (NSScreen.main ?? screens.first)?.dv_displayUUID
        inputWindow = inputScreenID.flatMap { blackWindows[$0] } ?? blackWindows.values.first
    }

    /// 安装屏保的输入监听：本地监听为主（键盘 + 鼠标），全局监听为鼠标兜底。
    private func installEventMonitors() {
        mouseOrigin = NSEvent.mouseLocation
        inputArmed = true
        // 监听安装前应用可能已被激活，此时再确保一次 key 窗口
        makeInputWindowKey()

        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: Self.globalEventMask, handler: { [weak self] event in
            _ = self?.dismissIfUserInput(event)
        }) {
            eventMonitors.append(monitor)
        }
        if let localMonitor = NSEvent.addLocalMonitorForEvents(matching: Self.localEventMask, handler: { [weak self] event in
            // 触发退出的输入被吞掉，不再传给屏保窗口（避免未处理按键的提示音）
            (self?.dismissIfUserInput(event) == true) ? nil : event
        }) {
            eventMonitors.append(localMonitor)
        }
        dlog("screensaver event monitors installed count=\(eventMonitors.count)")
    }

    /// 宽限期结束时确认本应用已成为前台（键盘只会送到前台应用）。macOS 14 起激活是协作式的：
    /// 别的应用在前台时自动启动的屏保可能被拒绝激活，此时按键会落到被屏保盖住的前台应用，屏保也无法用键盘关闭。
    /// 先重试激活一次；仍未激活则直接退出屏保并记录日志。
    /// 不保留「只能用鼠标关闭」的屏保：沙盒应用没有辅助功能权限，全局监听收不到按键，用户按键会被看不见的前台应用
    /// 当作输入处理（可能在文档 / 终端里打字），比屏保没有出现更糟。
    private func verifyActivation(session: Int) {
        guard isActive, self.session == session, !NSApp.isActive else { return }
        errorLog("screensaver: app is not active after the input arm delay; retrying activation")
        NSApp.activate()
        makeInputWindowKey()
        DispatchQueue.main.asyncAfter(deadline: .now() + activationRetryGrace) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isActive, self.session == session else { return }
                guard !NSApp.isActive else {
                    dlog("screensaver: activation succeeded on retry")
                    return
                }
                errorLog("screensaver: activation refused by the system; exiting so keystrokes do not reach the hidden frontmost app")
                self.activationRefusedAtIdle = Self.systemIdleTime()
                self.exit()
            }
        }
    }

    private func removeEventMonitors() {
        eventMonitors.forEach { NSEvent.removeMonitor($0) }
        eventMonitors.removeAll()
    }

    /// 判断一次输入是否应退出屏保；鼠标移动需超过阈值。返回是否已关闭屏保。
    private func dismissIfUserInput(_ event: NSEvent) -> Bool {
        guard isActive, inputArmed else { return false }
        switch event.type {
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            let location = NSEvent.mouseLocation
            let distance = hypot(location.x - mouseOrigin.x, location.y - mouseOrigin.y)
            guard distance >= dismissMoveThreshold else { return false }
        default:
            break
        }
        dlog("screensaver dismissed by input type=\(event.type.rawValue)")
        exit()
        return true
    }

    /// 让屏保输入窗口成为 key（只设 key，不改变窗口次序，保持其在壁纸与时钟之下）。
    private func makeInputWindowKey() {
        guard isActive, let inputWindow, !inputWindow.isKeyWindow else { return }
        inputWindow.makeKey()
    }

    // MARK: - 退出屏保

    /// 退出屏保（输入、开关关闭、系统挂起、失去前台等路径共用）。
    private func exit() {
        dlog("closeScreensaverWindows")
        guard isActive else { return }
        dlog("Exiting screensaver mode")

        // 取消尚未执行的延迟任务
        eventMonitorInstallWorkItem?.cancel()
        eventMonitorInstallWorkItem = nil
        inputArmed = false
        inputWindow = nil

        // 清理时钟定时器与本会话的格式器
        clockTimer?.invalidate()
        clockTimer = nil
        clockDateFormatter = nil
        clockTimeFormatter = nil

        // 1. 先交给管理器：清除屏保标记，把壁纸窗口的层级 / ignoresMouseEvents / collectionBehavior / alpha(=1)
        //    恢复为桌面状态并在桌面层内置前，重新显示两类检测 overlay，再按当前模式（遮挡 / 挂起 / 人工暂停）
        //    重新应用播放策略。壁纸窗口不做透明度淡出：淡出期间会透出系统桌面图片造成闪烁。
        isActive = false
        manager.setScreensaverPresentation(false)

        // 2. 关闭黑色背景与时钟：有壁纸内容的屏幕立即移除黑色背景（壁纸已直接降回桌面，避免黑色盖住壁纸再淡出），
        //    其余屏幕与时钟一起淡出。捕获本次要关闭的窗口，完成回调不再读取可能已属于新会话的字典
        let closingClocks = Array(clockWindows.values)
        var fadingBlacks: [NSWindow] = []
        for (sid, blackWin) in blackWindows {
            if raisedScreenIDs.contains(sid) {
                blackWin.orderOut(nil)
            } else {
                fadingBlacks.append(blackWin)
            }
        }
        clockWindows.removeAll()
        blackWindows.removeAll()
        raisedScreenIDs.removeAll()

        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.5
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            for win in closingClocks + fadingBlacks {
                win.animator().alphaValue = 0
            }
        }, completionHandler: {
            for win in closingClocks + fadingBlacks {
                win.orderOut(nil)
            }
        })

        // 3. 移除事件监听器
        removeEventMonitors()

        // 恢复屏保前可见的迷你控制器
        MiniControllerWindowController.shared.restoreAfterScreensaver()

        // 4. 重置屏保计时器
        startIdleTimer()

        // 5. 屏保为接收键盘激活了本应用：把前台交还给进入屏保前的应用，让用户的按键继续落在原处
        if let previous = appActiveBeforeScreensaver {
            appActiveBeforeScreensaver = nil
            if NSApp.isActive, !previous.isTerminated {
                NSApp.yieldActivation(to: previous)
                previous.activate(options: [])
            }
        }
    }

    // MARK: - 时钟

    /// 更新时钟标签内容与位置。
    private func updateClockLabels() {
        // 格式器只在屏保会话内存在；会话外直接返回
        guard let dateFormatter = clockDateFormatter, let timeFormatter = clockTimeFormatter else { return }
        let now = Date()
        let dateString = dateFormatter.string(from: now)
        let timeString = timeFormatter.string(from: now)
        // 所有屏幕共用同一张遮罩图（文字与尺寸相同），每次刷新只渲染一次
        var sharedMask: CGImage?
        var maskRendered = false

        // 先算尺寸：时间为等宽数字(HH:mm:ss)宽度恒定，仅当日期变化（或首次）时才在“离屏” host 上重新测量。
        // 关键：fittingSize 只在离屏的 clockSizingHost 上读取，绝不在已加入窗口的在屏 host 上每秒读取，
        // 以规避 AppKit 的 _NSDetectedLayoutRecursion（在某次布局过程中再次触发布局）。
        if cachedClockSize == .zero || dateString != lastClockDateForSizing {
            clockSizingHost.rootView = ScreensaverClockHighlight(dateText: dateString, timeText: timeString)
            cachedClockSize = clockSizingHost.fittingSize
            lastClockDateForSizing = dateString
        }
        let clockSize = cachedClockSize

        for screen in NSScreen.screens {
            let sid = screen.dv_displayUUID
            guard let clockWin = clockWindows[sid] else { continue }

            // 以时钟窗口自身为参考尺寸：它创建时与壁纸窗口 / 黑色背景同 frame，屏幕变化时随之重设
            let contentBounds = clockWin.contentView?.bounds ?? CGRect(origin: .zero, size: screen.frame.size)

            // 更新高光文字：先改 rootView，再按缓存尺寸设 frame（不读在屏 host 的 fittingSize）
            guard let highlightHost = clockWin.contentView?.subviews
                .compactMap({ $0 as? NSHostingView<ScreensaverClockHighlight> }).first else { continue }
            highlightHost.rootView = ScreensaverClockHighlight(dateText: dateString, timeText: timeString)
            let frame = clockFrame(in: contentBounds, clockSize: clockSize)
            highlightHost.frame = frame

            // 更新 blur 遮罩（仅有壁纸的屏幕才有 blurView）
            // 禁用 CALayer 隐式动画，避免旧遮罩残留（默认 ~0.25s 交叉淡入淡出）
            if let blurView = clockWin.contentView?.subviews.compactMap({ $0 as? NSVisualEffectView }).first {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                blurView.frame = frame
                if !maskRendered {
                    sharedMask = ScreensaverClockMask.render(dateText: dateString, timeText: timeString, size: clockSize)
                    maskRendered = true
                }
                blurView.layer?.mask?.frame = blurView.bounds
                blurView.layer?.mask?.contents = sharedMask
                CATransaction.commit()
            }
        }
    }
}

/// 屏保黑色背景窗口：无边框窗口默认不能成为 key，这里允许，
/// 以便屏保期间由它接收键盘事件（本地监听据此退出屏保）。
private final class ScreensaverBackingWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
