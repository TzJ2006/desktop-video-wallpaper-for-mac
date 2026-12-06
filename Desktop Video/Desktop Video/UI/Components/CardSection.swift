import SwiftUI

/// 卡片分区。左对齐的「图标徽章 + 标题 + 可选配件」头部 + 玻璃卡面（经 GlassCompat 兼容 macOS 14+）。
/// 标题与帮助文字接收已经由 `L()` 翻译好的字符串，以 `Text(verbatim:)` 显示，避免再次查表造成混合语言。
struct CardSection<Content: View, Trailing: View>: View {
    let title: String
    let systemImage: String
    let help: String?
    let trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    @Environment(\.theme) private var theme

    init(title: String,
         systemImage: String,
         help: String? = nil,
         @ViewBuilder trailing: @escaping () -> Trailing,
         @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.systemImage = systemImage
        self.help = help
        self.trailing = trailing
        self.content = content
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: theme.cardCornerRadius, style: .continuous)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            content()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        // 与 CollapsibleCard 相同的头部尺寸与内边距
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .dvGlass(in: cardShape)
    }

    private var header: some View {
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
                .minimumScaleFactor(0.8)

            Spacer(minLength: 8)

            trailing()

            if let help {
                HelpButton(help, compact: true)
            }
        }
    }
}

extension CardSection where Trailing == EmptyView {
    init(title: String,
         systemImage: String,
         help: String? = nil,
         @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, systemImage: systemImage, help: help,
                  trailing: { EmptyView() }, content: content)
    }
}
