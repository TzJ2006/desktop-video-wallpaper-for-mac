import SwiftUI
import AppKit
import Combine

/// 卷挂载事件（NSWorkspace 通知中心发出），在主线程投递。
/// 画廊磁贴与历史行据此在外接盘挂载后重新请求此前失败的缩略图。
enum VolumeMountEvents {
    static let publisher = NSWorkspace.shared.notificationCenter
        .publisher(for: NSWorkspace.didMountNotification)
        .map { _ in () }
        .receive(on: DispatchQueue.main)
}

/// 画廊中的单个壁纸缩略图磁贴（Apple「墙纸」面板风格）。
/// 单击应用到目标屏幕（同系统「墙纸」设置，冷却由画廊负责）；选中项显示强调色描边。
/// 画廊多选模式下单击改为勾选（`isChecked` 非 nil 时显示勾选圈）；已在目标屏幕队列中的条目带一个小队列徽标。
struct WallpaperTile: View {
    let entry: LibraryItem
    let isSelected: Bool
    /// 多选模式下是否已勾选；不在多选模式为 nil
    let isChecked: Bool?
    /// 已在目标屏幕的播放队列中
    let isQueued: Bool
    /// 单击：应用（或多选模式下切换勾选）
    let onTap: () -> Void

    @State private var thumbnail: NSImage?
    /// 卷挂载后重试缩略图的次数（作为加载任务 id 的一部分，变化即重新加载）
    @State private var reloadAttempt = 0
    @Environment(\.theme) private var theme

    static let tileSize = CGSize(width: 132, height: 84)

    init(entry: LibraryItem, isSelected: Bool, isChecked: Bool?, isQueued: Bool,
         onTap: @escaping () -> Void) {
        self.entry = entry
        self.isSelected = isSelected
        self.isChecked = isChecked
        self.isQueued = isQueued
        self.onTap = onTap

        // 纯内存查询（不 stat 文件）：SwiftUI 每次父视图重绘都会调用 init，这里不能有 I/O。
        // 网页条目命中的是已缓存的网页快照。
        _thumbnail = State(initialValue: entry.url.flatMap { ThumbnailGenerator.cachedImageIfAvailable(for: $0) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 缩略图按「填充」缩放后会比磁贴大；先把它限制在磁贴尺寸内，再叠加各个角标。
            // 若让角标与放大的图片共用一个 ZStack，角标会按图片的边缘对齐而被裁到磁贴之外。
            thumbView
                .frame(width: Self.tileSize.width, height: Self.tileSize.height)
                .clipped()
                .overlay(alignment: .bottomTrailing) { badge }
                .overlay(alignment: .topLeading) { queuedBadge }
                .overlay(alignment: .topTrailing) { checkmark }
                .clipShape(RoundedRectangle(cornerRadius: theme.tileCornerRadius))
            .overlay(selectionRing)

            Text(entry.displayName)
                .font(.system(size: 11))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: Self.tileSize.width, alignment: .leading)
                .foregroundStyle(isSelected ? theme.accent : theme.primaryText)
        }
        // 多选模式下网页不可选：弱化显示
        .opacity(isChecked != nil && entry.isWeb ? 0.45 : 1)
        .contentShape(Rectangle())
        .onTapGesture { onTap() }
        .help(entry.displayName)
        // 无障碍：点按手势对 VoiceOver 不可达，补充按钮语义与默认动作
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits((isChecked ?? isSelected) ? [.isButton, .isSelected] : .isButton)
        .accessibilityValue(isQueued ? L("InQueue") : "")
        .accessibilityAction { onTap() }
        .task(id: "\(entry.id)#\(reloadAttempt)") { await loadThumbnail() }
        // 外接盘挂载后：只有当前没有缩略图时才重新请求（先清掉本条目的负缓存，不依赖观察者先后顺序）
        .onReceive(VolumeMountEvents.publisher) { _ in
            guard thumbnail == nil, !entry.isWeb, let url = entry.url else { return }
            ThumbnailGenerator.clearNegative(for: [url])
            reloadAttempt += 1
        }
    }

    @ViewBuilder private var thumbView: some View {
        if let thumbnail {
            Image(nsImage: thumbnail)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Color.secondary.opacity(0.12)
                Image(systemName: entry.isWeb ? "globe" : (entry.isVideo ? "film" : "photo"))
                    .font(.title3)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var badge: some View {
        Text(L(entry.isWeb ? "Web" : (entry.isVideo ? "Video" : "Image")))
            .font(.system(size: 9, weight: .semibold))
            .foregroundColor(theme.contentTypeColor(isWeb: entry.isWeb, isVideo: entry.isVideo))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(theme.badgeBackground, in: Capsule())
            .padding(5)
    }

    /// 已在目标屏幕队列中的小徽标
    @ViewBuilder private var queuedBadge: some View {
        if isQueued {
            Image(systemName: "list.bullet")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(theme.primaryText)
                .frame(width: 18, height: 16)
                .background(theme.badgeBackground, in: Capsule())
                .padding(5)
                .help(L("InQueue"))
        }
    }

    /// 多选模式的勾选圈
    @ViewBuilder private var checkmark: some View {
        if let isChecked, !entry.isWeb {
            Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17, weight: .semibold))
                .symbolRenderingMode(.palette)
                .foregroundStyle(isChecked ? Color.white : Color.white.opacity(0.9),
                                 isChecked ? theme.accent : Color.black.opacity(0.25))
                .shadow(color: .black.opacity(0.3), radius: 1.5)
                .padding(5)
        }
    }

    @ViewBuilder private var selectionRing: some View {
        // 多选模式下描边表示勾选，否则表示当前壁纸
        let highlighted = isChecked ?? isSelected
        RoundedRectangle(cornerRadius: theme.tileCornerRadius)
            .strokeBorder(highlighted ? theme.accent : theme.tileBorder,
                          lineWidth: highlighted ? 3 : 1)
    }

    /// 后台获取缩略图。即使 init 已从内存预填，也再走一次 `cached()`：它在后台校验文件修改时间，
    /// 文件被原地替换时给出新图（命中内存时几乎零成本）。网页条目只取已缓存的快照。
    private func loadThumbnail() async {
        guard let url = entry.url else { return }
        let image = await ThumbnailGenerator.cached(for: url, isVideo: entry.isVideo)
        if Task.isCancelled { return }
        if let image, image !== thumbnail { thumbnail = image }
    }
}

/// 画廊中的「添加」磁贴：虚线边框 + 图标 + 文案。
struct AddWallpaperTile: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    @Environment(\.theme) private var theme

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                ZStack {
                    RoundedRectangle(cornerRadius: theme.tileCornerRadius)
                        .fill(theme.controlBackground)
                    VStack(spacing: 4) {
                        Image(systemName: systemImage)
                            .font(.title2)
                        Text(title)
                            .font(.system(size: 11))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 4)
                    }
                    .foregroundStyle(.secondary)
                }
                .frame(width: WallpaperTile.tileSize.width, height: WallpaperTile.tileSize.height)

                Text(" ")
                    .font(.system(size: 11))
            }
        }
        .buttonStyle(.plain)
    }
}
