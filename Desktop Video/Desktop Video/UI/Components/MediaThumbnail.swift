import SwiftUI
import AppKit

/// 小尺寸媒体缩略图（播放队列行与显示器概览行共用）。
/// 经 `ThumbnailGenerator.cached(for:isVideo:)` 取图，与画廊、历史记录、大预览共用同一缓存条目；
/// init 时先同步查内存缓存（无文件 I/O），视图重建时不闪占位图；外接盘挂载后重试此前失败的缩略图。
/// 网页只显示已缓存的快照，拿不到时为地球占位图标。
struct MediaThumbnail: View {
    let url: URL?
    let isVideo: Bool
    let isWeb: Bool
    let size: CGSize

    @State private var thumbnail: NSImage?
    /// 卷挂载后重试的次数（作为加载任务 id 的一部分，变化即重新加载）
    @State private var reloadAttempt = 0
    @Environment(\.theme) private var theme

    init(url: URL?, isVideo: Bool, isWeb: Bool = false, size: CGSize) {
        self.url = url
        self.isVideo = isVideo
        self.isWeb = isWeb
        self.size = size
        _thumbnail = State(initialValue: url.flatMap { ThumbnailGenerator.cachedImageIfAvailable(for: $0) })
    }

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.12)
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: placeholderSymbol)
                    .font(.system(size: min(size.height * 0.45, 22)))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(theme.tileBorder, lineWidth: 1)
        )
        .accessibilityHidden(true)
        .task(id: "\(url?.absoluteString ?? "")#\(reloadAttempt)") { await load() }
        .onReceive(VolumeMountEvents.publisher) { _ in
            guard thumbnail == nil, !isWeb, let url else { return }
            ThumbnailGenerator.clearNegative(for: [url])
            reloadAttempt += 1
        }
    }

    private var placeholderSymbol: String {
        guard url != nil else { return "rectangle.dashed" }
        return isWeb ? "globe" : (isVideo ? "film" : "photo")
    }

    private func load() async {
        guard let url else {
            thumbnail = nil
            return
        }
        let image = await ThumbnailGenerator.cached(for: url, isVideo: isVideo)
        if Task.isCancelled { return }
        if image !== thumbnail { thumbnail = image }
    }
}
