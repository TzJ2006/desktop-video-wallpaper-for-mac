//
//  ThemeManager.swift
//  Desktop Video
//
//  全局外观管理器。仿照 LanguageManager / AppState 的模式：
//  单例 + @Published + UserDefaults 持久化。
//  与语言切换不同，外观切换实时生效，无需重启。
//

import Foundation
import SwiftUI
import AppKit

/// 全局外观管理器（单例）。
final class ThemeManager: ObservableObject {
    static let shared = ThemeManager()

    /// 当前选中的外观；变化时写入 UserDefaults 持久化。
    @Published var current: AppTheme {
        didSet {
            guard oldValue != current else { return }
            dlog("ThemeManager.current = \(current.rawValue)")
            UserDefaults.standard.set(current.rawValue, forKey: "selectedTheme")
            applyWindowAppearance()
        }
    }

    /// 系统实际明暗：以 `NSApp.effectiveAppearance`（KVO）为唯一来源，
    /// 不依赖任何窗口回报——主窗口关闭 / 最小化时迷你控制器也能跟随系统明暗切换。
    @Published private(set) var systemColorScheme: ColorScheme

    /// 当前生效的明暗（跟随系统时取系统值，否则取用户指定值）。
    var resolvedColorScheme: ColorScheme {
        current.forcedColorScheme ?? systemColorScheme
    }

    /// 当前外观的设计 token（未经 `applyTheme` 注入时的环境默认值也取这里）。
    var tokens: ThemeTokens { .glass(resolvedColorScheme) }

    private static let storageKey = "selectedTheme"
    /// `NSApp.effectiveAppearance` 的 KVO 观察令牌。
    private var appearanceObservation: NSKeyValueObservation?

    private init() {
        let raw = UserDefaults.standard.string(forKey: Self.storageKey)
        self.current = Self.resolve(raw)
        self.systemColorScheme = Self.readSystemColorScheme()
        // 初始化可能早于 NSApp（SwiftUI App 结构体初始化阶段）：待主队列下一轮 NSApp 已存在时再挂 KVO
        DispatchQueue.main.async { [weak self] in
            self?.startObservingAppAppearance()
        }
    }

    /// 观察 App 的实际外观。App 本身从不设置 `NSApp.appearance`，故它始终反映系统明暗；
    /// 用户强制的浅色 / 深色只作用在各窗口上，不会污染这里。
    private func startObservingAppAppearance() {
        guard appearanceObservation == nil, let app = NSApp else { return }
        appearanceObservation = app.observe(\.effectiveAppearance, options: [.initial, .new]) { [weak self] _, _ in
            // KVO 回调线程不保证为主线程；@Published 的变化须在主线程发布
            DispatchQueue.main.async {
                self?.handleSystemAppearanceChange()
            }
        }
    }

    /// 将当前外观同步到主窗口与迷你控制器面板（NSAppearance）。
    func applyWindowAppearance() {
        DispatchQueue.main.async {
            AppDelegate.shared?.syncThemedWindowsAppearance()
        }
    }

    private func handleSystemAppearanceChange() {
        let newScheme = Self.readSystemColorScheme()
        guard systemColorScheme != newScheme else { return }
        dlog("ThemeManager systemColorScheme = \(newScheme == .dark ? "dark" : "light")")
        systemColorScheme = newScheme
        if current == .system {
            applyWindowAppearance()
        }
    }

    /// 解析持久化值，并兼容早期「经典 / 玻璃深色」两套主题的旧值：
    /// classic → 跟随系统；glassDark → 深色。
    private static func resolve(_ raw: String?) -> AppTheme {
        if let raw, let mode = AppTheme(rawValue: raw) { return mode }
        switch raw {
        case "classic":   return .system
        case "glassDark": return .dark
        default:          return .system
        }
    }

    /// 读取系统当前明暗。
    /// `ThemeManager.shared` 可能早于 `NSApp` 创建，此时不能把「读不到」当成浅色——
    /// 否则深色系统下会套用浅色 token。因此 `NSApp` 不可用时回退到全局偏好 `AppleInterfaceStyle`。
    private static func readSystemColorScheme() -> ColorScheme {
        if let app = NSApp {
            let match = app.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua])
            return match == .darkAqua ? .dark : .light
        }
        let style = UserDefaults.standard.string(forKey: "AppleInterfaceStyle")
        return style?.caseInsensitiveCompare("Dark") == .orderedSame ? .dark : .light
    }
}

/// 主题注入修饰器：token 的明暗取自 SwiftUI 环境中「实际生效」的 colorScheme，
/// 而不是另行缓存的系统值，二者永远不会不一致。
private struct ThemeApplier: ViewModifier {
    @ObservedObject var manager: ThemeManager
    @Environment(\.colorScheme) private var environmentScheme

    func body(content: Content) -> some View {
        let forced = manager.current.forcedColorScheme
        content
            .environment(\.theme, .glass(forced ?? environmentScheme))
            .preferredColorScheme(forced)
    }
}

extension View {
    /// 在视图根部应用当前主题：注入 token 环境 + 设定明暗外观。
    /// 每个独立窗口（主窗口、迷你控制器面板）的根视图都必须调用，否则子树读到的是环境默认值。
    /// 调用方需以 `@ObservedObject` 持有该 manager，主题切换才能实时刷新。
    /// 不再用 `.id` 强制重建整棵视图：环境值与 `preferredColorScheme` 的变化已能驱动刷新，
    /// 重建会重置侧边栏选中页、重启缩略图任务并重载网页预览。
    func applyTheme(_ manager: ThemeManager) -> some View {
        modifier(ThemeApplier(manager: manager))
    }
}

