
import SwiftUI

/// Global application view model.
/// 只有一个主窗口，用共享实例保存侧边栏选择：AppDelegate（如 ⌘, 偏好设置入口）可直接切换到某一页，
/// 主窗口关闭后重新创建也保留上次的选择。
@MainActor
final class AppViewModel: ObservableObject {
    static let shared = AppViewModel()

    @Published var selection: SidebarSelection = .wallpaper
    /// 墙纸页（多显示器时）是否显示「概览」标签页；只在本次运行内保留（切换侧边栏页面后仍保持），不持久化。
    @Published var showsDisplayOverview = false
}

/// Sidebar items.
enum SidebarSelection: Hashable, CaseIterable {
    case wallpaper
    case discover
    case history
    case general
}
