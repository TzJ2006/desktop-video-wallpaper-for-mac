import Foundation
import AppKit
import UniformTypeIdentifiers

/// 媒体文件类型判断、文件夹枚举、安全作用域解析 / 可访问性检查与 per-URL 书签保存 / 回收的统一入口。
/// 供壁纸渲染（`resolve`）、画廊 / 壁纸库「选文件夹」导入、连播控制器与缩略图「需重新授权」检测复用。
enum MediaAccess {

    // MARK: - 类型判断

    /// 是否视频（优先用 UTType，回退到扩展名）
    static func isVideo(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if let t = UTType(filenameExtension: ext) {
            if t.conforms(to: .movie) || t.conforms(to: .video) { return true }
            if t.conforms(to: .image) { return false }
        }
        return ["mp4", "mov", "m4v", "mpg", "mpeg", "avi", "mkv", "webm"].contains(ext)
    }

    /// 是否图片（优先用 UTType，回退到扩展名）
    static func isImage(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if let t = UTType(filenameExtension: ext) {
            if t.conforms(to: .image) { return true }
            if t.conforms(to: .movie) || t.conforms(to: .video) { return false }
        }
        return ["jpg", "jpeg", "png", "heic", "heif", "gif", "bmp", "tiff", "webp"].contains(ext)
    }

    /// 是否为受支持的媒体文件
    static func isMediaFile(_ url: URL) -> Bool { isVideo(url) || isImage(url) }

    /// 两个 URL 是否指向同一媒体（文件 URL 按标准化路径比较）。
    static func isSameMedia(_ a: URL, _ b: URL) -> Bool {
        if a == b { return true }
        guard a.isFileURL, b.isFileURL else { return false }
        return a.standardizedFileURL.path == b.standardizedFileURL.path
    }

    // MARK: - 文件夹枚举

    /// URL 是否为文件夹（读不到资源值时按 URL 是否以 / 结尾判断）。可在后台线程调用。
    static func isDirectory(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? url.hasDirectoryPath
    }

    /// 递归枚举文件夹中的所有图片/视频（仅普通文件），按相对路径自然排序后取前 maxCount 个。
    /// 遍历条目总数以 maxVisited 为上限（含非媒体文件与目录），避免误选巨大目录时无限枚举。
    /// 需要调用方已持有该文件夹的访问权限（如刚通过 NSOpenPanel 选择或已存书签）。
    /// 可在后台线程调用。
    static func scanFolder(_ folder: URL, maxCount: Int = 1000, maxVisited: Int = 50_000) -> [URL] {
        let keys: [URLResourceKey] = [.isRegularFileKey]
        guard let enumerator = FileManager.default.enumerator(
            at: folder,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }

        let basePath = folder.standardizedFileURL.path
        var matches: [(relative: String, url: URL)] = []
        var visited = 0
        for case let fileURL as URL in enumerator {
            visited += 1
            if visited > maxVisited {
                dlog("scanFolder: stopped after \(maxVisited) entries in \(folder.lastPathComponent)")
                break
            }
            guard isMediaFile(fileURL),
                  (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true
            else { continue }
            let path = fileURL.standardizedFileURL.path
            let relative = path.hasPrefix(basePath) ? String(path.dropFirst(basePath.count)) : path
            matches.append((relative, fileURL))
        }
        // 按相对路径排序，同一子文件夹内的文件保持相邻
        matches.sort { $0.relative.localizedStandardCompare($1.relative) == .orderedAscending }
        return matches.prefix(maxCount).map(\.url)
    }

    // MARK: - 可访问性

    /// 激活 per-URL 安全作用域书签后判断本地文件是否可读；网络/远程 URL 视为始终可访问。
    /// 文件被移动、删除或权限丢失时返回 false（用于触发「需重新授权」提示）。
    /// 书签解析为过期（stale）且能开始访问时，重新创建并存回同一键（见 `refreshStaleURLBookmark`）。
    /// 解析可能涉及磁盘 / 网络卷，调用方应尽量在后台线程调用（本函数线程安全）。
    static func isAccessible(_ url: URL) -> Bool {
        guard url.isFileURL else { return true }
        let path = url.standardized.path
        if let data: Data = URLBookmarkFileStore.shared.data(forPath: path) {
            var stale = false
            if let resolved = try? URL(
                resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                relativeTo: nil, bookmarkDataIsStale: &stale) {
                let started = resolved.startAccessingSecurityScopedResource()
                defer { if started { resolved.stopAccessingSecurityScopedResource() } }
                if started && stale { refreshStaleURLBookmark(resolved: resolved, forPath: path) }
                if FileManager.default.isReadableFile(atPath: resolved.path) { return true }
            } else if let resolved = try? URL(
                resolvingBookmarkData: data, options: [.withoutUI],
                relativeTo: nil, bookmarkDataIsStale: &stale) {
                // 兼容旧版本存下的非安全作用域书签（新版本不再创建）
                if FileManager.default.isReadableFile(atPath: resolved.path) { return true }
            }
        }
        return FileManager.default.isReadableFile(atPath: url.path)
    }

    // MARK: - 统一解析入口

    /// `resolve(_:)` 的结果：可直接读取的 URL，以及（已启动时）持有的安全作用域。
    struct ResolvedAccess {
        /// 实际用于读取的 URL（书签可能跟踪到了移动后的新位置）
        let url: URL
        /// 已启动的安全作用域访问；调用方在不再读取文件时 `release()`（释放也会在对象销毁时自动进行）
        let scope: SecurityScopedAccess?
    }

    /// 打开媒体文件的唯一入口：按 per-URL 书签解析并启动安全作用域访问。
    /// 1. 安全作用域书签（不弹 UI）→ startAccessing 成功则返回作用域令牌；书签过期时就地刷新；
    /// 2. 旧版本留下的非安全作用域书签：只读解析出 URL（沙盒重启后它本身不再授予权限，不再新建这类书签）；
    /// 3. 没有书签：原样返回（如本次运行中经 NSOpenPanel 选择、自带权限的 URL）。
    /// 网络 / 远程 URL 原样返回、不带作用域。线程安全。
    static func resolve(_ url: URL) -> ResolvedAccess {
        guard url.isFileURL else { return ResolvedAccess(url: url, scope: nil) }
        let path = url.standardized.path
        guard let data: Data = URLBookmarkFileStore.shared.data(forPath: path) else {
            return ResolvedAccess(url: url, scope: nil)
        }
        var stale = false
        if let resolved = try? URL(
            resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
            relativeTo: nil, bookmarkDataIsStale: &stale) {
            guard resolved.startAccessingSecurityScopedResource() else {
                dlog("resolve: startAccessing failed for \(resolved.lastPathComponent)")
                return ResolvedAccess(url: resolved, scope: nil)
            }
            if stale { refreshStaleURLBookmark(resolved: resolved, forPath: path) }
            dlog("resolve: started security-scoped access for \(resolved.lastPathComponent)")
            return ResolvedAccess(url: resolved, scope: SecurityScopedAccess(url: resolved))
        }
        if let resolved = try? URL(
            resolvingBookmarkData: data, options: [.withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale) {
            dlog("resolve: legacy non-scoped bookmark for \(resolved.lastPathComponent) (read-only)")
            return ResolvedAccess(url: resolved, scope: nil)
        }
        return ResolvedAccess(url: url, scope: nil)
    }

    /// 在后台线程依次检查候选 URL，返回第一个可访问项的下标（都不可访问返回 nil）。
    /// 一轮内每个 URL 最多检查一次，不阻塞主线程。
    static func firstAccessibleIndex(in urls: [URL]) async -> Int? {
        await Task.detached(priority: .utility) {
            var checked: [URL: Bool] = [:]
            for (index, url) in urls.enumerated() {
                let ok = checked[url] ?? isAccessible(url)
                checked[url] = ok
                if ok { return index }
            }
            return nil
        }.value
    }

    // MARK: - 书签

    /// 为文件创建 per-URL 安全作用域书签数据；不写入存储。失败返回 nil 并记录错误。
    /// 不再回退到非安全作用域书签：沙盒应用重启后这类书签无法再授予访问权，
    /// 写入反而会覆盖原本可用的安全作用域书签。要求当前已有访问权限。可在后台线程调用。
    static func makeURLBookmark(for url: URL) -> Data? {
        guard url.isFileURL else { return nil }
        do {
            return try url.bookmarkData(
                options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        } catch {
            errorLog("makeURLBookmark: security-scoped bookmark failed for \(url.lastPathComponent): \(error.localizedDescription)")
            return nil
        }
    }

    /// 为文件创建并保存 per-URL 安全作用域书签（要求当前已有访问权限，
    /// 如来自 NSOpenPanel 选择的文件，或已授权文件夹的子文件）。可在后台线程调用。
    /// 创建失败时不写入任何内容，已有书签保持不变。
    @discardableResult
    static func saveURLBookmark(for url: URL) -> Bool {
        guard let data = makeURLBookmark(for: url) else { return false }
        URLBookmarkFileStore.shared.set(data, forPath: url.standardized.path)
        return true
    }

    /// 批量创建并一次性保存多个文件的 per-URL 书签（文件夹导入用），返回成功数量。
    /// 创建失败的文件不写入（不覆盖已有书签）。调用方需持有父文件夹的安全作用域；可在后台线程调用。
    @discardableResult
    static func saveURLBookmarks(for urls: [URL]) -> Int {
        var batch: [String: Data] = [:]
        for url in urls {
            if let data = makeURLBookmark(for: url) { batch[url.standardized.path] = data }
        }
        URLBookmarkFileStore.shared.setMany(batch)
        if batch.count < urls.count {
            errorLog("saveURLBookmarks: \(urls.count - batch.count) of \(urls.count) bookmarks could not be created")
        }
        return batch.count
    }

    /// per-URL 书签解析结果为过期（stale）时，用解析出的 URL 重新创建安全作用域书签并存回同一键。
    /// 调用方必须已对 `resolved` 成功调用 startAccessingSecurityScopedResource（且尚未 stop）。
    /// 创建失败时保留原书签，只记录日志。可在后台线程调用。
    static func refreshStaleURLBookmark(resolved: URL, forPath path: String) {
        do {
            let data = try resolved.bookmarkData(
                options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
            URLBookmarkFileStore.shared.set(data, forPath: path)
            dlog("refreshed stale url bookmark for \(resolved.lastPathComponent)")
        } catch {
            errorLog("refreshStaleURLBookmark failed for \(resolved.lastPathComponent): \(error.localizedDescription)")
        }
    }

    // MARK: - 书签回收

    private static var pendingPurge: DispatchWorkItem?

    /// 防抖（2 秒）回收不再被引用的 per-URL 书签。历史 / 壁纸库删除条目后调用。
    @MainActor
    static func schedulePurgeUnreferencedURLBookmarks(delay: TimeInterval = 2) {
        pendingPurge?.cancel()
        let work = DispatchWorkItem {
            MainActor.assumeIsolated { purgeUnreferencedURLBookmarks() }
        }
        pendingPurge = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// 可在任意线程调用的版本：切回主线程后防抖调度回收。
    static func schedulePurgeUnreferencedURLBookmarksFromAnyThread(delay: TimeInterval = 2) {
        if Thread.isMainThread {
            MainActor.assumeIsolated { schedulePurgeUnreferencedURLBookmarks(delay: delay) }
        } else {
            DispatchQueue.main.async {
                MainActor.assumeIsolated { schedulePurgeUnreferencedURLBookmarks(delay: delay) }
            }
        }
    }

    /// 删除既不在壁纸库 / 历史、也不是任一屏幕当前 / 上次内容的 per-URL 书签。
    /// 任一存储加载失败（或旧数据迁移失败）时跳过，避免误删全部书签。
    @MainActor
    static func purgeUnreferencedURLBookmarks() {
        guard MediaStores.isLoadedSafely, URLBookmarkFileStore.shared.isLoadedSafely else {
            dlog("url bookmark purge skipped: a store failed to load")
            return
        }
        var keep = Set<String>()
        for string in MediaStores.referencedURLStrings() {
            if let url = URL(string: string), url.isFileURL { keep.insert(url.standardized.path) }
        }
        for content in SharedWallpaperWindowManager.shared.screenContent.values where content.url.isFileURL {
            keep.insert(content.url.standardized.path)
        }
        keep.formUnion(ScreenConfigStore.allLastURLPaths())
        let removed = URLBookmarkFileStore.shared.removeAll(except: keep)
        dlog("url bookmark purge: kept \(keep.count), removed \(removed)")
    }
}

/// 一次已启动的安全作用域访问。`release()` 幂等；对象销毁时若尚未释放会自动释放，保证 start / stop 成对。
final class SecurityScopedAccess: @unchecked Sendable {
    let url: URL
    private let lock = NSLock()
    private var active = true

    init(url: URL) {
        self.url = url
    }

    /// 停止访问（只执行一次）。
    func release() {
        lock.lock()
        let wasActive = active
        active = false
        lock.unlock()
        guard wasActive else { return }
        url.stopAccessingSecurityScopedResource()
        dlog("stopped security-scoped access for \(url.lastPathComponent)")
    }

    deinit {
        release()
    }
}
