import SwiftUI

struct SidebarItem: View {
    let icon: String
    /// 已本地化的名称（`L(key)`），按原样显示。
    let name: String
    let selection: SidebarSelection
    @Binding var current: SidebarSelection

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: {
            let previous = current
            current = selection
            dlog("sidebar button tapped: target=\(selection), previous=\(previous), changed=\(previous != selection)", level: .info)
        }) {
            // 图标固定宽度 + 左对齐：各项图标与文字纵向对齐（原先整体居中，文字长短不同导致图标错位）
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15))
                    .frame(width: 22)
                Text(name)
                    .font(.system(size: 14, weight: current == selection ? .semibold : .regular))
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 7)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(current == selection ? theme.selectionFill : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        // 选中底色内缩为圆角胶囊，不再贴满侧边栏两侧
        .padding(.horizontal, 10)
    }
}
