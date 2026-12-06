import SwiftUI

/// 可折叠的玻璃卡片：头部始终显示（图标徽章 + 标题 + 摘要 + 快捷控件 + 展开箭头），
/// 点头部空白处或箭头展开 / 收起下面的低频设置。默认收起，让壁纸页首屏留给壁纸库。
/// 调用方需要从外部展开（如打开开关时）可传入 `expansion` 绑定；不传时用卡片自己的状态。
/// 标题、摘要与帮助文字接收已经由 `L()` 翻译好的字符串。
struct CollapsibleCard<Trailing: View, Content: View>: View {
    let title: String
    let systemImage: String
    /// 收起时也能看到的当前状态摘要（放不下时自动省略）。
    var summary: String?
    /// 展开后显示在头部的「?」说明。
    var help: String?
    /// 外部控制的展开状态；nil 时用内部状态
    var expansion: Binding<Bool>?
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    @State private var internalExpanded = false
    @Environment(\.theme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isExpanded: Bool { expansion?.wrappedValue ?? internalExpanded }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 摘要放不下（窄窗口 / 较长的本地化文字）时省略摘要，保证快捷控件完整
            ViewThatFits(in: .horizontal) {
                header(showsSummary: true)
                header(showsSummary: false)
            }
            // 整行空白处都可点按切换；行内的控件仍各自响应点击
            .contentShape(Rectangle())
            .onTapGesture { toggle() }

            if isExpanded {
                Divider().padding(.top, 11)
                content()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 14)
                    .padding(.bottom, 5)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        // 展开 / 收起动画期间，淡入淡出的内容不要溢出到相邻卡片上
        .clipShape(cardShape)
        .dvGlass(in: cardShape)
    }

    private func header(showsSummary: Bool) -> some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(theme.accent.opacity(0.15))
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(theme.accent)
            }
            .frame(width: 26, height: 26)

            Text(verbatim: title)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(theme.primaryText)
                .lineLimit(1)
                .fixedSize()

            if showsSummary, let summary, !summary.isEmpty {
                Text(verbatim: summary)
                    .font(.system(size: 12))
                    .foregroundStyle(theme.secondaryText)
                    .lineLimit(1)
                    .fixedSize()
            }

            Spacer(minLength: 8)

            trailing()

            if isExpanded, let help {
                HelpButton(help, compact: true)
            }

            Button(action: toggle) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(theme.secondaryText)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(isExpanded ? L("Collapse") : L("Expand"))
            .accessibilityLabel(title)
            .accessibilityValue(isExpanded ? L("Expanded") : L("Collapsed"))
            .accessibilityHint(isExpanded ? L("Collapse") : L("Expand"))
        }
    }

    private func toggle() {
        let newValue = !isExpanded
        let apply = {
            if let expansion { expansion.wrappedValue = newValue } else { internalExpanded = newValue }
        }
        if reduceMotion {
            apply()
        } else {
            withAnimation(.easeInOut(duration: 0.18), apply)
        }
        dlog("collapsible card \(title) expanded=\(newValue)")
    }
}
