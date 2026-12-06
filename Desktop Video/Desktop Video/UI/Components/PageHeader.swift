//
//  PageHeader.swift
//  Desktop Video
//
//  页面级标题区：左对齐大标题 + 副标题，
//  右上角放「恢复默认设置 / 帮助」等动作按钮。
//

import SwiftUI

/// 页面顶部标题区：左侧大标题 + 副标题，右侧可放动作按钮。
struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String?
    let trailing: () -> Trailing

    @Environment(\.theme) private var theme

    init(_ title: String, subtitle: String? = nil, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = trailing
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(theme.primaryText)
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 13))
                        .foregroundStyle(theme.secondaryText)
                }
            }
            Spacer(minLength: 12)
            trailing()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension PageHeader where Trailing == EmptyView {
    /// 无右侧动作按钮的标题区（墙纸 / 历史记录页）。
    init(_ title: String, subtitle: String? = nil) {
        self.init(title, subtitle: subtitle) { EmptyView() }
    }
}


/// 圆形「?」帮助按钮，点按弹出说明。页面标题区用常规尺寸，卡片头部用紧凑尺寸（`compact: true`）。
struct HelpButton: View {
    /// 已本地化的说明文字（调用方传 `L(key)`；按原样显示，不再二次本地化）。
    let help: String
    /// 紧凑尺寸（卡片头部）：更小的圆与次要文字色。
    var compact: Bool = false
    @State private var show = false
    @Environment(\.theme) private var theme

    init(_ help: String, compact: Bool = false) {
        self.help = help
        self.compact = compact
    }

    var body: some View {
        Button { show.toggle() } label: {
            Image(systemName: "questionmark")
                .font(.system(size: compact ? 11 : 13, weight: .semibold))
                .foregroundStyle(compact ? theme.secondaryText : theme.primaryText)
                .frame(width: compact ? 22 : 32, height: compact ? 22 : 32)
                .background(Circle().fill(theme.controlBackground))
                .overlay(Circle().strokeBorder(theme.cardBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: L("help")))
        .popover(isPresented: $show) {
            Text(verbatim: help).padding().frame(width: compact ? 220 : 240)
        }
    }
}
