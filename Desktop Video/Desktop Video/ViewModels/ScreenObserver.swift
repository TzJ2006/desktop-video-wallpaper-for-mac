
import SwiftUI
import AppKit
import Combine

/// 全局共享的显示器观察者：发布当前屏幕列表，并持有「当前选中显示器」。
/// 墙纸页、历史页与迷你浮窗共用同一实例，使三处的屏幕选择实时一致（持久化到 `lastScreen`）。
/// 单例常驻，只注册一次屏幕参数变化通知，避免每次视图重建都泄漏一个观察者。
@MainActor
final class ScreenObserver: ObservableObject {
    static let shared = ScreenObserver()

    @Published private(set) var screens: [NSScreen] = NSScreen.screens

    /// 当前选中的显示器 UUID（`dv_displayUUID`）。写入时持久化到 `lastScreen`。
    /// 选中的显示器断开时保留该值（不回写），重新接入后自动恢复选择；回退只发生在 `selectedScreen`。
    @Published var selectedScreenID: String {
        didSet {
            guard oldValue != selectedScreenID else { return }
            UserDefaults.standard.set(selectedScreenID, forKey: Self.selectionKey)
            dlog("ScreenObserver selected screen -> \(selectedScreenID)")
        }
    }

    /// 选中显示器的持久化键（沿用旧版 `BookmarkStore` 生成的键名，保留已保存的选择）
    private static let selectionKey = "lastScreen-0"

    private var cancellables = Set<AnyCancellable>()

    private init() {
        let saved = UserDefaults.standard.string(forKey: Self.selectionKey)
        selectedScreenID = saved ?? (NSScreen.main?.dv_displayUUID ?? "")
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshScreens() }
            .store(in: &cancellables)
        dlog("ScreenObserver init screens=\(screens.count) selected=\(selectedScreenID)")
    }

    /// 当前选中的屏幕；选中项已断开时回退到第一块屏幕（不修改持久化的选择）。
    var selectedScreen: NSScreen? {
        screens.first { $0.dv_displayUUID == selectedScreenID } ?? screens.first
    }

    /// 实际生效的选中 UUID（选中项断开时为第一块屏幕），供选择器绑定显示。
    var resolvedSelectedScreenID: String {
        selectedScreen?.dv_displayUUID ?? selectedScreenID
    }

    /// 屏幕参数变化：刷新列表（分辨率变化时对象可能不变，故总是发布）。
    /// 不校正选择：断开的显示器重新接入时恢复为选中。
    private func refreshScreens() {
        let current = NSScreen.screens
        screens = current
        dlog("ScreenObserver screens changed count=\(current.count)")
    }
}
