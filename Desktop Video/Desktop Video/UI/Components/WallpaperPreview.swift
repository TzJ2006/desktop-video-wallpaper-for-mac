import SwiftUI
import AppKit
import WebKit

/// Apple「墙纸」面板风格的当前壁纸大预览磁贴。
/// 视频取首帧、图片缩放；网页取正在运行的桌面壁纸 WKWebView 的一次性静态快照
/// （不再为预览另开一个实时 WKWebView 重复加载整页）。快照缓存在 ThumbnailGenerator（内存 + 磁盘，键为网址），
/// 画廊与历史记录也可复用；拿不到有效快照（页面未就绪 / 空白）时回退到「地球」占位图标。
/// 显示内容来自该屏的 `ScreenWallpaperState`：只有内容、重新授权或网页错误页状态变化时才重新加载。
/// 注：「需重新授权」提示只保留在历史记录界面（HistoryItemRow），墙纸界面不再叠加警告。
struct WallpaperPreview: View {
    @ObservedObject var state: ScreenWallpaperState

    @State private var thumbnail: NSImage?
    /// 已加载内容的标识（类型 + URL）。用于在加载任务因状态变化重启时跳过重复解码 / 快照。
    @State private var loadedID: String?
    /// 网页快照的尝试次数（按内容标识计），避免对始终空白的页面无限重试。
    @State private var webAttempts: (id: String, count: Int) = ("", 0)
    @Environment(\.theme) private var theme

    static let previewSize = CGSize(width: 240, height: 150)
    /// 网页快照最多尝试次数。
    private static let maxWebAttempts = 3
    /// 网页快照为空白时，下一次尝试前的等待时间（秒）。
    private static let webRetryDelay: TimeInterval = 3

    /// 视图重建（如切换侧边栏页面）会重置 @State，导致首帧显示占位图再异步重取 → 看起来「重新加载」。
    /// 这里在 init 时同步从内存缓存预填（纯内存查询，无文件 I/O）：命中则首帧即显示真图，
    /// 配合 reload() 的去重不再触发重解码 / 重新快照。
    init(state: ScreenWallpaperState) {
        self.state = state
        var initialThumb: NSImage?
        var initialLoaded: String?
        if state.hasContent, let url = state.contentURL,
           let cached = ThumbnailGenerator.cachedImageIfAvailable(for: url) {
            initialThumb = cached
            initialLoaded = state.contentID
        }
        _thumbnail = State(initialValue: initialThumb)
        _loadedID = State(initialValue: initialLoaded)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: theme.previewCornerRadius)
                .fill(theme.controlBackground)
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: placeholderSymbol)
                    .font(.system(size: 34))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: Self.previewSize.width, height: Self.previewSize.height)
        .clipShape(RoundedRectangle(cornerRadius: theme.previewCornerRadius))
        .overlay(
            RoundedRectangle(cornerRadius: theme.previewCornerRadius)
                .strokeBorder(theme.tileBorder, lineWidth: 1)
        )
        .task(id: taskID) { await reload() }
    }

    /// 任务标识：内容变化必然重启；内容未就绪时，重新授权完成或网页错误页消失也会触发重试。
    /// 播放状态 / 音量等其它状态变化不重启任务。
    private var taskID: String {
        "\(state.screenID)#\(state.contentID)#\(state.needsReauthorization)#\(state.isShowingWebErrorPage)"
    }

    private var placeholderSymbol: String {
        switch state.contentType {
        case .web:   return "globe"
        case .video: return "film"
        case .image: return "photo"
        case .none:  return "photo.on.rectangle.angled"
        }
    }

    private func reload() async {
        guard state.hasContent, let url = state.contentURL else {
            thumbnail = nil
            loadedID = nil
            webAttempts = ("", 0)
            return
        }
        // 内容标识未变且已成功加载：复用现有缩略图，避免反复闪占位图与重复解码视频帧。
        // loadedID 仅在内容真正就绪后才标记。
        let contentID = state.contentID
        if contentID == loadedID { return }
        switch state.contentType {
        case .web:
            await reloadWeb(url: url, contentID: contentID)
        case .image, .video:
            let isVideo = state.contentType == .video
            // 离开网页内容：重置快照尝试记录，切回网页时会重新清图并取快照
            webAttempts = ("", 0)
            // 先同步命中内存缓存：命中则直接替换显示，不清空、不异步，避免占位图闪烁与重新加载
            if let cached = ThumbnailGenerator.cachedImageIfAvailable(for: url) {
                thumbnail = cached
                loadedID = contentID
                return
            }
            // 未命中才清空旧图并异步生成。清空同时把 loadedID 置空，维持
            //「loadedID==contentID ⟺ 缩略图就绪」的不变式（切到失败内容后再切回仍能正确重解码）。
            thumbnail = nil
            loadedID = nil
            let image = await ThumbnailGenerator.cached(for: url, isVideo: isVideo)
            // 解码期间任务可能被取消重启；取消时不标记 loadedID，
            // 否则后续同内容任务会因「已加载」提前返回，把缩略图永久卡在占位图。
            if Task.isCancelled { return }
            thumbnail = image
            // 仅在成功取到缩略图时标记已加载；失败（nil，如文件暂不可访问）不标记，
            // 以便重新授权后（needsReauthorization 变化重启任务）能重试，而非永久卡占位图。
            if image != nil { loadedID = contentID }
        case .none:
            break
        }
    }

    /// 网页预览：先显示已缓存的快照（若有），再从正在运行的壁纸 WebView 取新快照替换。
    /// 快照为空白（页面尚未绘制）时稍候重试，同一内容最多尝试 `maxWebAttempts` 次。
    private func reloadWeb(url: URL, contentID: String) async {
        let sid = state.screenID
        if webAttempts.id != contentID {
            webAttempts = (contentID, 0)
            // 内容刚切换：先清掉上一个内容的图
            thumbnail = nil
        }
        // 尚无图时先用缓存快照（内存 → 磁盘，后台读取）填充
        if thumbnail == nil, let cached = await ThumbnailGenerator.cached(for: url, isVideo: false) {
            if Task.isCancelled { return }
            thumbnail = cached
        }
        while webAttempts.count < Self.maxWebAttempts {
            if webAttempts.count > 0 {
                try? await Task.sleep(nanoseconds: UInt64(Self.webRetryDelay * 1_000_000_000))
                if Task.isCancelled { return }
            }
            guard let web = SharedWallpaperWindowManager.shared.sessions[sid]?.web else { return }
            let webView = web.webView
            // 加载失败显示本地错误页（或页面不是受支持的网页）时不截图、不计入尝试：
            // 错误页不能当作该网站的缩略图；错误页消失后 isShowingWebErrorPage 变化会重启任务。
            guard Self.isSnapshottableWebPage(webView, sid: sid) else {
                dlog("preview web snapshot skipped (error page or unsupported page) for \(url.host ?? url.absoluteString)")
                return
            }
            let snapshot: NSImage?
            if webView.isHidden || web.isPaused {
                // 暂停的网页壁纸已被冻结（快照覆盖 + WebView 隐藏），直接取管理器保存的冻结画面
                snapshot = await WebSnapshotter.pausedSnapshot(forScreenID: sid, width: Self.previewSize.width * 2)
            } else {
                snapshot = await WebSnapshotter.snapshot(of: webView, width: Self.previewSize.width * 2)
            }
            // 被取消的尝试不计数，只统计真正完成的快照
            if Task.isCancelled { return }
            webAttempts.count += 1
            // 快照期间内容可能已切换，确认仍是同一网页再落地
            guard state.contentURL == url else { return }
            // 快照期间页面可能加载失败并换成错误页：此时丢弃结果，既不显示也不存为网站缩略图
            guard Self.isSnapshottableWebPage(webView, sid: sid) else {
                dlog("preview web snapshot discarded (error page appeared) for \(url.host ?? url.absoluteString)")
                return
            }
            if let snapshot {
                thumbnail = snapshot
                loadedID = contentID
                ThumbnailGenerator.storeWebSnapshot(snapshot, for: url)
                dlog("preview web snapshot ready: \(url.host ?? url.absoluteString)")
                return
            }
            dlog("preview web snapshot unavailable (attempt \(webAttempts.count)) for \(url.host ?? url.absoluteString)")
        }
        // 多次尝试仍拿不到有效快照：有缓存图就视为就绪，否则保持占位，不再重试
        if thumbnail != nil { loadedID = contentID }
    }

    /// 该屏网页是否可作为网站缩略图截取：未显示本地错误页，且当前页面为在线网页或离线壁纸包。
    private static func isSnapshottableWebPage(_ webView: WKWebView, sid: String) -> Bool {
        let manager = SharedWallpaperWindowManager.shared
        guard let web = manager.sessions[sid]?.web, web.webView === webView, !web.isShowingErrorPage else { return false }
        let scheme = webView.url?.scheme?.lowercased()
        return scheme == "http" || scheme == "https" || scheme == "dv-wallpaper"
    }
}

/// 网页壁纸一次性快照：等待页面加载完成（KVO 监听 isLoading，带超时），稍候渲染后调用
/// `WKWebView.takeSnapshot` 取一张静态图。桌面级窗口被遮挡 / 页面依赖 WebGL 时快照可能为空白，
/// 此时返回 nil，由调用方回退到占位图。
@MainActor
enum WebSnapshotter {
    /// 页面加载完成的最长等待时间（秒）。
    private static let loadTimeout: TimeInterval = 15
    /// 加载完成后再等待的渲染时间（秒），给脚本绘制首屏留出时间。
    private static let settleDelay: TimeInterval = 1.0

    /// 对给定 WebView 取一张宽度为 `width` 点的快照；空白或失败返回 nil。
    static func snapshot(of webView: WKWebView, width: CGFloat) async -> NSImage? {
        dlog("WebSnapshotter: snapshot requested (loading=\(webView.isLoading))")
        await waitUntilLoaded(webView)
        if Task.isCancelled { return nil }
        try? await Task.sleep(nanoseconds: UInt64(settleDelay * 1_000_000_000))
        if Task.isCancelled { return nil }

        let config = WKSnapshotConfiguration()
        config.snapshotWidth = NSNumber(value: Double(width))
        // 不等待下一次屏幕刷新：暂停 / 被遮挡的桌面窗口可能长时间不刷新，等待会让快照迟迟不返回
        config.afterScreenUpdates = false
        let image: NSImage? = await withCheckedContinuation { continuation in
            webView.takeSnapshot(with: config) { image, error in
                if let error {
                    dlog("WebSnapshotter: takeSnapshot failed: \(error.localizedDescription)")
                }
                continuation.resume(returning: image)
            }
        }
        guard let image, !isBlank(image) else { return nil }
        return image
    }

    /// 暂停（冻结）中的网页壁纸：经 `SharedWallpaperWindowManager.webSnapshot` 取冻结画面，
    /// 缩放到 `width` 点宽后返回；空白或失败返回 nil。
    static func pausedSnapshot(forScreenID sid: String, width: CGFloat) async -> NSImage? {
        dlog("WebSnapshotter: paused snapshot requested for screen \(sid)")
        let image: NSImage? = await withCheckedContinuation { continuation in
            SharedWallpaperWindowManager.shared.webSnapshot(forScreenID: sid) { image in
                continuation.resume(returning: image)
            }
        }
        guard let image, image.size.width > 0, image.size.height > 0, !isBlank(image) else { return nil }
        guard image.size.width > width else { return image }
        // 立即栅格化为小图，不保留对全尺寸冻结画面的引用
        let size = NSSize(width: width, height: (image.size.height * width / image.size.width).rounded())
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return image }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let scaled = NSImage(size: size)
        scaled.addRepresentation(rep)
        return scaled
    }

    /// 等待 `isLoading` 变为 false（KVO 事件驱动，非轮询），最多等待 `loadTimeout` 秒。
    private static func waitUntilLoaded(_ webView: WKWebView) async {
        guard webView.isLoading else { return }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { @MainActor in
                for await loading in webView.publisher(for: \.isLoading).values where !loading {
                    return
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(loadTimeout * 1_000_000_000))
            }
            await group.next()
            group.cancelAll()
        }
    }

    /// 粗略判断快照是否为空白：缩到 8×8 后所有像素几乎相同即视为空白（纯色页面也会回退占位，可接受）。
    private static func isBlank(_ image: NSImage) -> Bool {
        let side = 8
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: side * 4, bitsPerPixel: 32),
              let context = NSGraphicsContext(bitmapImageRep: rep) else { return false }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.bitmapData else { return false }
        let first = (data[0], data[1], data[2], data[3])
        for i in stride(from: 0, to: side * side * 4, by: 4) {
            if abs(Int(data[i]) - Int(first.0)) > 6
                || abs(Int(data[i + 1]) - Int(first.1)) > 6
                || abs(Int(data[i + 2]) - Int(first.2)) > 6
                || abs(Int(data[i + 3]) - Int(first.3)) > 6 {
                return false
            }
        }
        return true
    }
}
