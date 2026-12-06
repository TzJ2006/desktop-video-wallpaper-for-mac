import SwiftUI

struct HistoryItemRow: View {
    let entry: HistoryRecord
    /// 该条目在当前所选屏幕上最近一次被设为壁纸的时间（与列表排序依据一致）。
    let date: Date
    /// 单击应用（同壁纸画廊）；冷却由调用方负责。
    let onApply: () -> Void

    @State private var thumbnail: NSImage?
    @State private var needsReauth = false
    /// 卷挂载后重试的次数（作为加载任务 id 的一部分，变化即重新加载缩略图与可访问状态）
    @State private var reloadAttempt = 0
    @Environment(\.theme) private var theme

    init(entry: HistoryRecord, date: Date, onApply: @escaping () -> Void) {
        self.entry = entry
        self.date = date
        self.onApply = onApply
        // 同步预填内存缓存（纯内存查询，无文件 I/O），避免滚动回来时闪占位图
        _thumbnail = State(initialValue: entry.url.flatMap { ThumbnailGenerator.cachedImageIfAvailable(for: $0) })
    }

    var body: some View {
        HStack(spacing: 12) {
            // Thumbnail
            Group {
                if needsReauth {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title2)
                        .foregroundColor(.secondary)
                } else if let thumbnail {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: entry.isWeb ? "globe" : (entry.isVideo ? "film" : "photo"))
                        .font(.title2)
                        .foregroundColor(.secondary)
                }
            }
            .frame(width: 64, height: 48)
            .clipped()
            .cornerRadius(4)
            .background(
                RoundedRectangle(cornerRadius: 4)
                    .fill(Color.secondary.opacity(0.1))
            )

            // File info
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(entry.displayName)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)

                    if needsReauth {
                        Text(L("Re-authorize"))
                            .font(.system(size: 10, weight: .medium))
                            .foregroundColor(.secondary)
                    }

                    Text(typeLabel)
                        .font(.system(size: 10, weight: .medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(
                            RoundedRectangle(cornerRadius: 3)
                                .fill(theme.contentTypeBadgeBackground(isWeb: entry.isWeb, isVideo: entry.isVideo))
                        )
                        .foregroundColor(theme.contentTypeColor(isWeb: entry.isWeb, isVideo: entry.isVideo))
                }

                HStack(spacing: 8) {
                    // 按天显示日期 + 时间（不再逐秒刷新的相对时间）；显示的是该屏的使用时间
                    Text(date, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.system(size: 11))
                        .foregroundColor(.secondary)

                    if let url = entry.url {
                        Text(entry.isWeb ? url.absoluteString : url.deletingLastPathComponent().path)
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
            }

            Spacer()
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture { onApply() }
        .contextMenu {
            Button(role: .destructive) {
                // 与历史页一致：作用于当前选中的显示器（HistoryView 同样以 ScreenObserver 的选择过滤列表）
                let screenID = ScreenObserver.shared.selectedScreen?.dv_displayUUID ?? ""
                HistoryStore.shared.remove(urlString: entry.urlString, screenID: screenID)
            } label: {
                Text(verbatim: L("RemoveFromHistory"))
            }
        }
        // 无障碍：点按手势对 VoiceOver 不可达，补充按钮语义与默认动作
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onApply() }
        .task(id: "\(entry.urlString)#\(reloadAttempt)") {
            await loadThumbnail()
        }
        // 外接盘挂载后：只有当前没有缩略图（或显示为需重新授权）时才重新请求
        .onReceive(VolumeMountEvents.publisher) { _ in
            guard thumbnail == nil || needsReauth, !entry.isWeb, let url = entry.url else { return }
            ThumbnailGenerator.clearNegative(for: [url])
            reloadAttempt += 1
        }
    }

    private var typeLabel: String {
        L(entry.isWeb ? "Web" : (entry.isVideo ? "Video" : "Image"))
    }

    /// 后台加载缩略图与可访问性状态（只对可见行触发，外层为 LazyVStack）。
    /// 网页条目只取已缓存的网页快照，不发起网络请求。
    private func loadThumbnail() async {
        guard let url = entry.url else { return }
        let result = await ThumbnailGenerator.loadStatus(for: url, isVideo: entry.isVideo)
        if Task.isCancelled { return }
        if needsReauth != result.needsReauth { needsReauth = result.needsReauth }
        if let image = result.image, image !== thumbnail {
            thumbnail = image
        } else if result.image == nil, !entry.isWeb {
            thumbnail = nil
        }
    }
}
