import SwiftUI
import AppKit

/// 显示器页上的「跟随」栏（仅多显示器时显示）：选择不跟随，或跟随另一块接入的显示器（只列出不会成环的屏幕）。
/// - 跟随接入的显示器：下方显示「正在跟随 …」说明、「停止跟随」与跳到根显示器标签的按钮；
///   壁纸、缩放、播放模式、连播与队列都来自根显示器，音量与暂停仍按屏独立。
/// - 跟随的显示器未接入：提示正在使用本屏自己的设置，页面照常可编辑。
struct FollowScreenBar: View {
    let screen: NSScreen
    /// 接入的显示器（选项与名称）
    let screens: [NSScreen]
    /// 跳到某块显示器的标签
    let onSelectScreen: (String) -> Void

    @ObservedObject private var screenSettings = ScreenSettingsStore.shared
    @Environment(\.theme) private var theme

    private var screenID: String { screen.dv_displayUUID }

    var body: some View {
        // 直接跟随的对象（可能未接入）与解析后的根显示器（接入时）
        let stored = screenSettings.followedScreenID(forScreenID: screenID)
        let root = screenSettings.activeLeaderID(forScreenID: screenID)
        VStack(alignment: .leading, spacing: 0) {
            header(stored: stored)
            if let stored, let root {
                Divider().padding(.top, 11)
                followingNotice(direct: stored, root: root)
                    .padding(.top, 12)
                    .padding(.bottom, 3)
            } else if stored != nil {
                Text(verbatim: L("FollowLeaderDisconnected"))
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .dvGlass(in: RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous))
    }

    /// 与 CollapsibleCard 头部同样的图标徽章 + 标题，右侧为跟随对象选择器。
    private func header(stored: String?) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.accent.opacity(0.15))
                Image(systemName: "link")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .frame(width: 26, height: 26)

            Text(verbatim: L("Follow"))
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .fixedSize()

            Spacer(minLength: 8)

            Picker(L("Follow"), selection: Binding(
                get: { stored },
                set: { newValue in
                    dlog("follow picker: \(screen.dv_localizedName) -> \(newValue ?? "independent")")
                    screenSettings.setFollow(newValue, forScreenID: screenID)
                }
            )) {
                Text(verbatim: L("FollowIndependent")).tag(String?.none)
                ForEach(candidates, id: \.dv_displayUUID) { candidate in
                    Text(verbatim: candidate.dv_localizedName).tag(Optional(candidate.dv_displayUUID))
                }
                // 保存的跟随对象未接入：仍要有对应的选项，否则选择器显示空白
                if let stored, !candidates.contains(where: { $0.dv_displayUUID == stored }) {
                    Text(verbatim: L("FollowDisconnectedDisplay")).tag(Optional(stored))
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .accessibilityLabel(L("Follow"))
        }
    }

    /// 可跟随的接入显示器：不是自己，且跟随后不会形成环。
    private var candidates: [NSScreen] {
        screens.filter { screenSettings.canFollow($0.dv_displayUUID, forScreenID: screenID) }
    }

    private func name(of sid: String) -> String {
        screens.first { $0.dv_displayUUID == sid }?.dv_localizedName ?? sid
    }

    /// 跟随中的说明：正在跟随谁、哪些内容来自根显示器；操作为跳到根显示器与停止跟随。窄时按钮换到下一行。
    private func followingNotice(direct: String, root: String) -> some View {
        let message = VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: String(format: L("FollowingScreen"), name(of: direct)))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(theme.primaryText)
            Text(verbatim: String(format: L("FollowingExplanation"), name(of: root)))
                .font(.system(size: 12))
                .foregroundStyle(theme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
        let buttons = HStack(spacing: 8) {
            Button(String(format: L("GoToDisplay"), name(of: root))) { onSelectScreen(root) }
            Button(L("StopFollowing")) {
                dlog("stop following: \(screen.dv_localizedName)")
                screenSettings.setFollow(nil, forScreenID: screenID)
            }
        }
        .controlSize(.small)
        .fixedSize()

        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 12) {
                message
                Spacer(minLength: 8)
                buttons
            }
            VStack(alignment: .leading, spacing: 10) {
                message
                buttons
            }
        }
    }
}
