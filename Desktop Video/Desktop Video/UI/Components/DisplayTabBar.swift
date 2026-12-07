import SwiftUI
import AppKit

/// 墙纸页顶部的显示器标签栏（仅多显示器时显示），仿显示器管理类 App：
/// 第一个是「概览」，细竖线分隔后每块接入的显示器一个标签（内建显示器为笔记本图标，其余为显示器图标，名称在下方）。
/// 选中的标签用强调色；正在跟随另一块（接入的）显示器的屏幕在图标上带一个小链接徽标。
/// 标签是按钮（键盘 / 旁白可达，选中项带 `.isSelected`）；选择本身由调用方写入。
struct DisplayTabBar: View {
    let screens: [NSScreen]
    /// 实际生效的选中显示器（选中项断开时为回退的屏幕）
    let selectedScreenID: String
    let showsOverview: Bool
    let onSelectOverview: () -> Void
    let onSelectScreen: (String) -> Void

    /// 跟随关系（徽标）随每屏设置的 revision 刷新
    @ObservedObject private var screenSettings = ScreenSettingsStore.shared
    @Environment(\.theme) private var theme

    /// 标签最小宽度与高度；名称较长时标签加宽到 `maxTabWidth`，再长才从中间截断
    private static let tabSize = CGSize(width: 92, height: 52)
    private static let maxTabWidth: CGFloat = 190

    var body: some View {
        // 显示器很多时横向滚动，而不是把标签挤到看不清
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                tab(title: L("Overview"),
                    systemImage: "list.bullet.circle",
                    isSelected: showsOverview,
                    leaderName: nil,
                    action: onSelectOverview)

                Divider()
                    .frame(height: 36)
                    .padding(.horizontal, 6)

                ForEach(screens, id: \.dv_displayUUID) { screen in
                    let sid = screen.dv_displayUUID
                    tab(title: screen.dv_localizedName,
                        systemImage: screen.dv_isBuiltin ? "laptopcomputer" : "display",
                        isSelected: !showsOverview && sid == selectedScreenID,
                        leaderName: leaderName(of: sid),
                        action: { onSelectScreen(sid) })
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
        }
        .scrollIndicators(.never)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
    }

    /// 跟随的（接入的）根显示器名称；不跟随或根显示器未接入时为 nil。
    private func leaderName(of sid: String) -> String? {
        screenSettings.activeLeaderID(forScreenID: sid).map { leader in
            screens.first { $0.dv_displayUUID == leader }?.dv_localizedName ?? leader
        }
    }

    private func tab(title: String, systemImage: String, isSelected: Bool,
                     leaderName: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                ZStack(alignment: .bottomTrailing) {
                    Image(systemName: systemImage)
                        .font(.system(size: 21, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? theme.accent : theme.primaryText)
                        .frame(width: 34, height: 26)
                    if leaderName != nil {
                        Image(systemName: "link")
                            .font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 14, height: 14)
                            .background(Circle().fill(theme.accent))
                            .offset(x: 5, y: 3)
                    }
                }
                Text(verbatim: title)
                    .font(.system(size: 11, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            // 名称始终用正文色：强调色文字叠在强调色选中底上（透出亮色壁纸时）几乎看不清
            .foregroundStyle(theme.primaryText)
            .padding(.horizontal, 10)
            .frame(minWidth: Self.tabSize.width, maxWidth: Self.maxTabWidth)
            .frame(height: Self.tabSize.height)
            .fixedSize(horizontal: true, vertical: false)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? theme.selectionFill : Color.clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(leaderName.map { "\(title) · \(String(format: L("FollowingScreen"), $0))" } ?? title)
        .accessibilityLabel(title)
        .accessibilityValue(leaderName.map { String(format: L("FollowingScreen"), $0) } ?? "")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
