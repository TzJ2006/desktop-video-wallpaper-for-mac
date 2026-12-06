//
//  MiniControllerWindowController.swift
//  desktop video
//

import AppKit
import SwiftUI

/// 迷你浮窗控制器（悬浮小球）的窗口管理：创建、显示 / 隐藏 / 切换、位置持久化、
/// 随主窗口最小化自动显示 / 收起（「自动弹出」标记）、屏保期间的隐藏与恢复、外观同步。
/// 面板类型 `MiniControllerPanel` 定义在 UI/Components/MiniControllerView.swift。
@MainActor
final class MiniControllerWindowController: NSObject, NSWindowDelegate {
    static let shared = MiniControllerWindowController()

    private var panel: NSPanel?
    /// 迷你控制器是否由「主窗口最小化」自动弹出；只有自动弹出的才在主窗口还原时自动收起，
    /// 用户手动打开的面板不受影响。
    private var autoShown = false
    /// 进入屏保前迷你控制器是否可见，用于退出屏保后恢复
    private var wasVisibleBeforeScreensaver = false
    private let frameKey = "miniControllerFrameOrigin"
    /// 位置写入的防抖任务（拖动结束后才持久化）
    private var persistWorkItem: DispatchWorkItem?
    /// 拖动时的写入防抖间隔（纯防抖，非等待其他任务）
    private let persistDebounce: TimeInterval = 0.5

    var isVisible: Bool { panel?.isVisible == true }

    private override init() {
        super.init()
    }

    // MARK: - 显示 / 隐藏

    /// 切换显示 / 隐藏（菜单与快捷键入口）。
    func toggle() {
        // 用户手动切换后，面板的显示与否归用户管理，不再随主窗口还原自动收起
        autoShown = false
        if isVisible {
            hide()
        } else {
            show()
        }
    }

    /// 显示迷你控制器；首次调用时创建悬浮面板并恢复上次位置。
    func show() {
        if ScreensaverController.shared.isActive {
            dlog("skip showing mini controller during screensaver")
            return
        }
        if let panel {
            panel.orderFrontRegardless()
            return
        }
        let vm = MiniControllerViewModel()
        let hosting = NSHostingController(rootView: MiniControllerView(viewModel: vm))
        hosting.sizingOptions = [.preferredContentSize]

        let panel = MiniControllerPanel(
            contentRect: NSRect(x: 0, y: 0, width: 316, height: 220),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.contentViewController = hosting
        panel.delegate = self
        // 面板的 NSAppearance 与主窗口一样跟随「外观」设置（此后由 syncAppearance 维护）
        panel.syncAppearance(with: ThemeManager.shared)

        position(panel)
        panel.orderFrontRegardless()

        self.panel = panel
        dlog("mini controller shown")
    }

    /// 隐藏迷你控制器（保留实例，下次显示更快）。
    func hide() {
        guard let panel else { return }
        persistOrigin()
        panel.orderOut(nil)
        dlog("mini controller hidden")
    }

    /// 将「外观」设置同步到面板（无论是否可见）。
    func syncAppearance() {
        panel?.syncAppearance(with: ThemeManager.shared)
    }

    // MARK: - 主窗口最小化联动

    /// 主窗口最小化：面板未显示时自动弹出，并标记为「自动弹出」。
    func mainWindowDidMiniaturize() {
        // 面板已由用户手动打开时不接管，还原主窗口时也就不会把它收起
        guard !isVisible else { return }
        dlog("main window miniaturized; showing mini controller")
        show()
        autoShown = isVisible
    }

    /// 主窗口还原：只收起由最小化自动弹出的面板。
    func mainWindowDidDeminiaturize() {
        guard autoShown else { return }
        autoShown = false
        dlog("main window deminiaturized; hiding auto-shown mini controller")
        hide()
    }

    // MARK: - 屏保

    /// 进入屏保：隐藏可见的面板，记住以便退出后恢复。
    func hideForScreensaver() {
        wasVisibleBeforeScreensaver = isVisible
        if wasVisibleBeforeScreensaver {
            panel?.orderOut(nil)
        }
    }

    /// 退出屏保：恢复进入前可见的面板。
    func restoreAfterScreensaver() {
        guard wasVisibleBeforeScreensaver else { return }
        wasVisibleBeforeScreensaver = false
        panel?.orderFrontRegardless()
    }

    // MARK: - NSWindowDelegate（面板）

    func windowDidMove(_ notification: Notification) {
        guard let moved = notification.object as? NSPanel, moved === panel else { return }
        // 拖动时每个移动事件都会回调：防抖后再写入 UserDefaults，隐藏时也会立即写入
        persistWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                self?.persistOrigin()
            }
        }
        persistWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + persistDebounce, execute: work)
    }

    func windowDidResize(_ notification: Notification) {
        guard let resized = notification.object as? NSPanel, resized === panel else { return }
        // 展开 / 收起会改变窗口尺寸；确保其始终完整落在可见屏幕内
        clampIntoScreen(resized)
    }

    // MARK: - 位置

    /// 恢复上次保存的位置；无记录时放到主屏右上角。
    private func position(_ panel: NSPanel) {
        if let dict = UserDefaults.standard.dictionary(forKey: frameKey),
           let x = dict["x"] as? Double, let y = dict["y"] as? Double {
            panel.setFrameOrigin(NSPoint(x: x, y: y))
            clampIntoScreen(panel)
            return
        }
        if let screen = NSScreen.main {
            let vf = screen.visibleFrame
            let size = panel.frame.size
            panel.setFrameOrigin(NSPoint(x: vf.maxX - size.width - 24, y: vf.maxY - size.height - 24))
        }
    }

    /// 将面板钳制回所在（或主）屏幕的可见区域，避免超出屏幕。
    private func clampIntoScreen(_ panel: NSPanel) {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let vf = screen.visibleFrame
        let size = panel.frame.size
        var origin = panel.frame.origin
        origin.x = min(max(origin.x, vf.minX), max(vf.minX, vf.maxX - size.width))
        origin.y = min(max(origin.y, vf.minY), max(vf.minY, vf.maxY - size.height))
        if origin != panel.frame.origin {
            panel.setFrameOrigin(origin)
        }
    }

    private func persistOrigin() {
        persistWorkItem?.cancel()
        persistWorkItem = nil
        guard let panel else { return }
        let origin = panel.frame.origin
        UserDefaults.standard.set(["x": Double(origin.x), "y": Double(origin.y)], forKey: frameKey)
    }
}
