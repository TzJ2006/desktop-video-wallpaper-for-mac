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

    /// 下拉框宽度：最长的选项文字（全部接入显示器的名称与「不跟随」）加上按钮自身的边距与箭头，限制在 120–280。
    private var pickerWidth: CGFloat {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let titles = screens.map(\.dv_localizedName) + [L("FollowIndependent"), L("FollowDisconnectedDisplay")]
        let longest = titles
            .map { ($0 as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        return min(max(ceil(longest) + 50, 120), 280)
    }

    /// 下拉选项：不跟随 + 可跟随的显示器（+ 保存的跟随对象未接入时的占位项，否则选择器显示空白）
    private func followOptions(stored: String?) -> [FixedWidthPopUp.Option] {
        var options = [FixedWidthPopUp.Option(title: L("FollowIndependent"), value: nil)]
        options += candidates.map { .init(title: $0.dv_localizedName, value: $0.dv_displayUUID) }
        if let stored, !candidates.contains(where: { $0.dv_displayUUID == stored }) {
            options.append(.init(title: L("FollowDisconnectedDisplay"), value: stored))
        }
        return options
    }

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

            // 用 AppKit 的 NSPopUpButton：SwiftUI 的菜单式 Picker 只按自己的选项定宽，给它更宽的 frame 也不会拉伸
            FixedWidthPopUp(
                options: followOptions(stored: stored),
                selection: stored,
                accessibilityLabel: L("Follow")
            ) { newValue in
                dlog("follow picker: \(screen.dv_localizedName) -> \(newValue ?? "independent")")
                screenSettings.setFollow(newValue, forScreenID: screenID)
            }
            // 宽度按「所有接入显示器里最长的名称」计算：既适配不同长度的显示器名称，
            // 又让每块显示器的页面上下拉框一样宽（随各页候选项定宽会在切换标签时忽长忽短）
            .frame(width: pickerWidth)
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

/// 宽度由外部 `frame(width:)` 决定的下拉按钮（NSPopUpButton）。选项值为可选字符串（nil = 第一类「无」选项）。
struct FixedWidthPopUp: NSViewRepresentable {
    struct Option: Equatable {
        let title: String
        let value: String?
    }

    let options: [Option]
    let selection: String?
    let accessibilityLabel: String
    let onSelect: (String?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSPopUpButton {
        let button = NSPopUpButton(frame: .zero, pullsDown: false)
        button.target = context.coordinator
        button.action = #selector(Coordinator.changed(_:))
        button.setContentHuggingPriority(.defaultLow, for: .horizontal)
        button.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        button.lineBreakMode = .byTruncatingMiddle
        return button
    }

    func updateNSView(_ button: NSPopUpButton, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.shownOptions != options {
            context.coordinator.shownOptions = options
            button.removeAllItems()
            // 逐项追加菜单项：addItems(withTitles:) 会合并同名项（两块同型号显示器）
            for option in options {
                button.menu?.addItem(NSMenuItem(title: option.title, action: nil, keyEquivalent: ""))
            }
        }
        if let index = options.firstIndex(where: { $0.value == selection }) {
            button.selectItem(at: index)
        }
        button.setAccessibilityLabel(accessibilityLabel)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSPopUpButton, context: Context) -> CGSize? {
        let fitting = nsView.fittingSize
        return CGSize(width: proposal.width ?? fitting.width, height: fitting.height)
    }

    final class Coordinator: NSObject {
        var parent: FixedWidthPopUp
        var shownOptions: [Option] = []

        init(_ parent: FixedWidthPopUp) { self.parent = parent }

        @objc func changed(_ sender: NSPopUpButton) {
            let index = sender.indexOfSelectedItem
            guard parent.options.indices.contains(index) else { return }
            parent.onSelect(parent.options[index].value)
        }
    }
}
