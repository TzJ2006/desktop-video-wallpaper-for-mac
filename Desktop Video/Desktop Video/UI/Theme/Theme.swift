//
//  Theme.swift
//  Desktop Video
//
//  应用外观系统：把颜色 / 材质 / 圆角等抽象成一组「设计 token」，
//  组件通过 `@Environment(\.theme)` 读取，从而与具体配色解耦。
//
//  与早期「经典 / 玻璃深色」两套独立主题不同，现在全 App 统一一套
//  「liquid glass」设计——半透明磨砂玻璃 + 整窗模糊透出桌面，
//  仅由「外观」（跟随系统 / 浅色 / 深色）驱动明暗。macOS 26 上采用原生 Liquid Glass，
//  macOS 14/15 自动退化为系统材质——统一经 `GlassCompat.swift` 的 `dvGlass` / `DVGlassContainer`。
//

import SwiftUI

// MARK: - 设计 Token

/// 一套外观的全部「设计 token」。
/// 作用范围仅限 App 的设置 / 主界面 UI，不影响壁纸窗口、屏保时钟等独立外观。
struct ThemeTokens {
    // MARK: 表面（材质或纯色，统一用 AnyShapeStyle 承载）
    /// 侧边栏背景（AppMainWindow 读取）。
    var sidebarBackground: AnyShapeStyle
    /// 卡片（CardSection / 分组设置框）背景。
    var cardBackground: AnyShapeStyle
    /// 控件/缩略图底板背景（预览框、添加磁贴、分组检查器等）。
    var controlBackground: AnyShapeStyle
    /// 内容类型徽标后面的胶囊材质。
    var badgeBackground: AnyShapeStyle
    /// 整窗玻璃上的色彩校正层。
    var windowTint: Color
    /// 侧边栏玻璃上的色彩校正层。
    var sidebarTint: Color

    // MARK: 文字与强调色
    var primaryText: Color
    var secondaryText: Color
    var accent: Color
    var errorText: Color

    // MARK: 线条 / 边框 / 选中
    var cardBorder: Color
    var tileBorder: Color
    var selectionFill: Color

    // MARK: 圆角
    var cardCornerRadius: CGFloat
    var tileCornerRadius: CGFloat
    var previewCornerRadius: CGFloat

    /// 内容类型前景色（网页紫 / 视频蓝 / 图片绿，明暗外观相同）。
    func contentTypeColor(isWeb: Bool, isVideo: Bool) -> Color {
        isWeb ? .purple : (isVideo ? .blue : .green)
    }

    /// 内容类型徽标背景色（前景色的低透明度版本）。
    func contentTypeBadgeBackground(isWeb: Bool, isVideo: Bool) -> Color {
        contentTypeColor(isWeb: isWeb, isVideo: isVideo).opacity(0.15)
    }
}

// MARK: - 外观注册表

/// 可选外观。代码内置注册表：三档外观共用同一套玻璃设计，仅明暗不同。
enum AppTheme: String, CaseIterable, Identifiable {
    /// 跟随系统明暗。
    case system
    /// 强制浅色。
    case light
    /// 强制深色。
    case dark

    var id: String { rawValue }

    /// 本地化显示名（用于设置里的 Picker）。
    var displayName: String {
        switch self {
        case .system: return L("AppearanceSystem")
        case .light:  return L("AppearanceLight")
        case .dark:   return L("AppearanceDark")
        }
    }

    /// 用户强制的明暗；「跟随系统」时为 nil。
    var forcedColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light:  return .light
        case .dark:   return .dark
        }
    }
}

// MARK: - 玻璃预设

extension ThemeTokens {
    /// 统一的 Liquid Glass 设计 token——唯一的 token 计算入口。三档外观共用，仅明暗不同。
    /// 明暗必须是「实际生效」的值（不能传 nil 再默认浅色），由 ThemeManager / ThemeApplier 解析后传入。
    ///
    /// 卡片/侧栏等表面由 `dvGlass`（原生玻璃或系统材质）渲染，再用轻 tint 把浅色外观提亮。
    static func glass(_ scheme: ColorScheme) -> ThemeTokens {
        let isDark = scheme == .dark
        let groupedSurface = isDark ? Color.white.opacity(0.08) : Color.white.opacity(0.54)

        return ThemeTokens(
            sidebarBackground: AnyShapeStyle(Color.clear),
            cardBackground: AnyShapeStyle(groupedSurface),
            controlBackground: AnyShapeStyle(groupedSurface),
            badgeBackground: AnyShapeStyle(isDark ? Color.white.opacity(0.10) : Color.white.opacity(0.48)),
            windowTint: isDark ? Color.black.opacity(0.18) : Color.white.opacity(0.42),
            sidebarTint: isDark ? Color.black.opacity(0.14) : Color.white.opacity(0.34),
            primaryText: .primary,
            secondaryText: .secondary,
            accent: .accentColor,
            errorText: .red,
            cardBorder: Color.primary.opacity(0.10),
            tileBorder: Color.primary.opacity(0.12),
            selectionFill: Color.accentColor.opacity(0.18),
            cardCornerRadius: 16,
            tileCornerRadius: 10,
            previewCornerRadius: 14
        )
    }
}

// MARK: - Environment 注入

private struct ThemeTokensKey: EnvironmentKey {
    /// 未经 `applyTheme` 注入的视图层级（理论上不应出现）也按当前实际明暗取 token，
    /// 不再静默退回浅色——否则深色外观下会出现浅色底 + 白字。
    static var defaultValue: ThemeTokens { ThemeManager.shared.tokens }
}

extension EnvironmentValues {
    /// 当前外观的设计 token。组件用 `@Environment(\.theme) private var theme` 读取。
    var theme: ThemeTokens {
        get { self[ThemeTokensKey.self] }
        set { self[ThemeTokensKey.self] = newValue }
    }
}
