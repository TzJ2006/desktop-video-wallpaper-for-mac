//
//  AppDelegate.swift
//  desktop video
//
//  Created by 汤子嘉 on 3/25/25.
//

import AppKit
import SwiftUI

// AppDelegate: APP 启动项管理，启动 APP 的时候会先运行 AppDelegate。
// 只负责应用生命周期、主窗口与各控制器的连接：
// - 屏保：ScreensaverController（设置见 ScreensaverSettings）
// - 迷你控制器面板：MiniControllerWindowController
// - 菜单栏图标：StatusBarController
@MainActor
class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {

    static var shared: AppDelegate!

    /// 作为单元测试宿主运行（xcodebuild test / Xcode 测试）：跳过恢复壁纸、菜单栏图标、主窗口与屏保等启动流程，
    /// 也不在退出时写入存储，保证测试不读写用户的真实壁纸数据。
    static let isRunningUnitTests: Bool = {
        let env = ProcessInfo.processInfo.environment
        return env["XCTestConfigurationFilePath"] != nil || env["XCTestBundlePath"] != nil
            || env["XCTestSessionIdentifier"] != nil || NSClassFromString("XCTestCase") != nil
    }()

    /// 主控制窗口（只由 openMainWindow 以 AppKit 创建）
    var window: NSWindow?
    private let statusBar = StatusBarController()
    /// 基于 block 的通知观察者令牌（低电量 / 热状态），在主队列回调
    private var notificationTokens: [NSObjectProtocol] = []

    override init() {
        super.init()
        // 尽早设置：其他模块可能在启动早期经 AppDelegate.shared 回调
        AppDelegate.shared = self
    }

    // MARK: - 生命周期

    func applicationWillFinishLaunching(_: Notification) {
        dlog("applicationWillFinishLaunching")
        // 在任何设置项被读取前注册默认值（AppState.init 也会调用，重复注册无副作用）
        AppState.registerDefaults()
    }

    /// 退出前按顺序同步落盘：历史 / 壁纸库 → per-URL 书签文件 → 日志（最后一步，保证前面步骤的日志也写入）。
    /// 这是唯一的退出刷新入口（各存储不再各自观察 willTerminate，避免顺序不确定）。
    func applicationWillTerminate(_: Notification) {
        dlog("applicationWillTerminate")
        guard !Self.isRunningUnitTests else { LogFile.flush(); return }
        MediaStores.flushAll()
        URLBookmarkFileStore.shared.flush()
        LogFile.flush()
    }

    func applicationDidFinishLaunching(_: Notification) {
        dlog("applicationDidFinishLaunching")
        AppDelegate.shared = self
        AppState.registerDefaults()
        guard !Self.isRunningUnitTests else {
            dlog("hosted by unit tests: skipping wallpaper restore, status item, main window and screensaver")
            return
        }

        let manager = SharedWallpaperWindowManager.shared

        // 清理上次会话遗留的 WebKit 网络缓存（网页壁纸的 HTTP 缓存会无限堆积）。
        // 仅在曾保存过网页壁纸时执行（读取 ScreenConfig），避免无网页壁纸的用户每次启动都拉起 WebKit 网络进程；
        // 在恢复内容之前调用，使恢复的网页壁纸加载到最新内容。
        if SharedWallpaperWindowManager.hasPersistedWebWallpaper() {
            SharedWallpaperWindowManager.clearWebCache()
        }

        // 首次运行新版本：旧的全局连播开着时，用旧的连播列表一次性填充各屏队列（只执行一次）
        QueueStore.shared.seedFromLegacySlideshowIfNeeded()

        // 确保每块屏幕都有壁纸窗口（无保存内容的屏幕为空的透明窗口），再按 ScreenConfig 恢复各屏内容。
        // 所有屏幕的恢复尝试都结束（成功 / 失败；图片包括后台解码完成）后：跟随者镜像其根屏幕，
        // 连播逐屏按各自的设置与队列启动（从恢复出的当前项继续，不会重复加载）。
        manager.startForAllScreens()
        manager.restoreFromBookmark {
            dlog("launch restore finished; syncing followers and per-screen slideshows")
            manager.reconcileFollowers()
            manager.applyPlaybackPolicyToAllScreens()
            SlideshowController.shared.apply()
        }

        // 始终同时显示 Dock 图标与菜单栏图标；迁移旧的「仅菜单栏」偏好，让老用户恢复 Dock 图标。
        if UserDefaults.standard.bool(forKey: "isMenuBarOnly") {
            UserDefaults.standard.set(false, forKey: "isMenuBarOnly")
        }
        NSApp.setActivationPolicy(.regular)
        statusBar.install()
        // 主窗口只由 AppKit 创建（App 场景中没有 WindowGroup），启动时立即显示
        openMainWindow()

        // 屏保：注册系统挂起 / 屏幕变化观察者、遮挡抑制回调，并按当前设置启动空闲计时
        ScreensaverController.shared.start()

        // 监听低电量模式与热状态变化，用于自动模式的行为切换。
        // ProcessInfo 可能在后台线程发出这些通知，因此指定主队列回调。
        let powerNames: [Notification.Name] = [
            .NSProcessInfoPowerStateDidChange,
            ProcessInfo.thermalStateDidChangeNotification,
        ]
        for name in powerNames {
            let token = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    let info = ProcessInfo.processInfo
                    dlog("[LowPower] isLowPowerModeEnabled=\(info.isLowPowerModeEnabled) thermalState=\(info.thermalState.rawValue)")
                    SharedWallpaperWindowManager.shared.applyPlaybackPolicyToAllScreens()
                }
            }
            notificationTokens.append(token)
        }

        // 启动时按当前模式评估一次各屏播放状态
        manager.applyPlaybackPolicyToAllScreens()
    }

    func applicationDidBecomeActive(_: Notification) {
        dlog("applicationDidBecomeActiveNotification")
        guard !Self.isRunningUnitTests else { return }
        ScreensaverController.shared.applicationDidBecomeActive()
    }

    func applicationDidResignActive(_: Notification) {
        dlog("applicationDidResignActiveNotification")
        guard !Self.isRunningUnitTests else { return }
        ScreensaverController.shared.applicationDidResignActive()
    }

    // 重新打开窗口
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        dlog("applicationShouldHandleReopen visible=\(flag)")
        guard !Self.isRunningUnitTests else { return false }
        openMainWindow()
        return false
    }

    // MARK: - 主窗口

    // 打开窗口：主窗口只由此处（AppKit）创建；已存在时还原并置前，否则立即新建
    @objc func openMainWindow() {
        if let win = self.window {
            if win.isMiniaturized {
                win.deminiaturize(nil)
            }
            win.makeKeyAndOrderFront(nil)
            refreshMainWindowLevelForBrowseMode()
            NSRunningApplication.current.activate(options: [.activateAllWindows])
            return
        }
        dlog("openMainWindow creating main window")
        let newWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: AppMainWindow.minWidth, height: AppMainWindow.minHeight),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        newWindow.identifier = NSUserInterfaceItemIdentifier("MainWindow")
        newWindow.center()
        newWindow.title = L("Controller")
        // 在显示前同步应用整窗 liquid glass 外观，避免首帧闪现不透明背景。
        newWindow.applyGlassWindowStyle()
        newWindow.contentView = NSHostingView(rootView: ContentView())
        newWindow.isReleasedWhenClosed = false
        newWindow.delegate = self
        newWindow.makeKeyAndOrderFront(nil)
        self.window = newWindow
        refreshMainWindowLevelForBrowseMode()
        NSRunningApplication.current.activate(options: [.activateAllWindows])
    }

    // 打开主控制器界面（菜单栏、迷你控制器调用）
    @objc func toggleMainWindow() {
        dlog("toggleMainWindow")
        NSApp.activate(ignoringOtherApps: true)
        openMainWindow()
    }

    /// 偏好设置入口（⌘, / 菜单）：打开主窗口并切到「通用」设置页（不再有独立的偏好设置窗口）。
    @objc func openPreferences() {
        dlog("openPreferences")
        AppViewModel.shared.selection = .general
        openMainWindow()
    }

    /// 浏览模式下让主控制窗口浮于可交互的网页壁纸之上；当没有任何屏幕处于浏览模式时恢复普通层级。
    /// 浏览模式会把网页壁纸窗口提升到 `.normal` 层，故主窗口需用 `.floating` 才能稳定盖在其上。
    /// （SharedWallpaperWindowManager 在进入 / 退出浏览模式时调用）
    func refreshMainWindowLevelForBrowseMode() {
        guard let window else { return }
        let browseActive = SharedWallpaperWindowManager.shared.isAnyScreenBrowsing
        let targetLevel: NSWindow.Level = browseActive ? .floating : .normal
        guard window.level != targetLevel else { return }
        window.level = targetLevel
        dlog("refreshMainWindowLevelForBrowseMode browseActive=\(browseActive) level=\(targetLevel.rawValue)")
    }

    /// 将「外观」设置同步到所有带主题的窗口：主窗口与迷你控制器面板（无论是否可见）。（ThemeManager 调用）
    func syncThemedWindowsAppearance() {
        dlog("syncThemedWindowsAppearance")
        window?.syncAppearance(with: ThemeManager.shared)
        MiniControllerWindowController.shared.syncAppearance()
    }

    func windowWillClose(_ notification: Notification) {
        dlog("windowWillClose")
        if let win = notification.object as? NSWindow, win == self.window {
            self.window = nil
        }
    }

    // 主窗口最小化 / 还原联动迷你控制器
    func windowDidMiniaturize(_ notification: Notification) {
        guard let win = notification.object as? NSWindow, win == self.window else { return }
        MiniControllerWindowController.shared.mainWindowDidMiniaturize()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        guard let win = notification.object as? NSWindow, win == self.window else { return }
        MiniControllerWindowController.shared.mainWindowDidDeminiaturize()
    }
}
