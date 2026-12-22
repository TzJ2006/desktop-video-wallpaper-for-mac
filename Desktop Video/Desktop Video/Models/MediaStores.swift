import AppKit
import Foundation

/// 壁纸库、历史记录与播放队列之间的协调：跨存储的引用判断、统一刷新、托管下载清理与加载状态。
@MainActor
enum MediaStores {
    /// 三个存储都已安全加载（文件不存在或解码成功，且旧数据迁移未失败）；否则禁止书签回收与托管下载清理。
    static var isLoadedSafely: Bool {
        LibraryStore.shared.isLoadedSafely && HistoryStore.shared.isLoadedSafely
            && QueueStore.shared.isLoadedSafely
            && LegacyStoreMigration.succeeded
    }

    /// 仍被壁纸库或历史引用的 URL（absoluteString）
    static func referencedURLStrings() -> Set<String> {
        var result = Set(LibraryStore.shared.items.map(\.urlString))
        for record in HistoryStore.shared.records { result.insert(record.urlString) }
        return result
    }

    /// 仍被壁纸库、历史记录、任意屏幕播放队列或当前屏幕渲染器引用的全部 URL。
    static func allReferencedURLStrings() -> Set<String> {
        var result = referencedURLStrings()
        for queue in QueueStore.shared.queues.values {
            for item in queue { result.insert(item) }
        }
        for session in SharedWallpaperWindowManager.shared.sessions.values {
            if let url = session.renderer?.url.absoluteString {
                result.insert(url)
            }
        }
        return result
    }

    /// 统计应用托管下载目录的占用与可回收大小。
    static func inspectManagedDownloads() -> DownloadStorageManager.StorageSummary {
        DownloadStorageManager.inspectAll(referencedURLStrings: allReferencedURLStrings())
    }

    /// 构建已下载文件的「规范化路径 → 友好标题」映射，优先来自内置精选与已保存订阅。
    static func downloadedTitleLookup() -> [String: String] {
        var lookup: [String: String] = [:]
        var sources: [WallpaperSource] = []
        if let curated = CuratedCatalog.offlineSnapshot {
            sources.append(curated)
        }
        let store = FileBackedStore<[WallpaperSource]>(name: "Subscriptions.json")
        if case .loaded(let saved) = store.load() {
            sources.append(contentsOf: saved)
        }
        for source in sources {
            for item in source.items where item.type != "web" {
                for variant in item.variants {
                    guard let file = CuratedCatalog.existingLocalFile(for: variant.url) else { continue }
                    let canonical = file.standardizedFileURL.resolvingSymlinksInPath().path
                    let title = variant.label.isEmpty ? item.title : "\(item.title) (\(variant.label))"
                    lookup[canonical] = title
                }
            }
        }
        dlog("media stores: built downloaded title lookup with \(lookup.count) entry(ies)")
        return lookup
    }

    /// 列出全部托管下载的媒体文件（订阅视频/图片 与 Wallhaven 图片）。
    static func listManagedDownloads() -> [DownloadStorageManager.DownloadedItem] {
        let libraryURLs = Set(LibraryStore.shared.items.map(\.urlString))
        var activeURLs = Set<String>()
        for session in SharedWallpaperWindowManager.shared.sessions.values {
            if let url = session.renderer?.url.absoluteString {
                activeURLs.insert(url)
            }
        }
        var otherURLs = Set<String>()
        for record in HistoryStore.shared.records { otherURLs.insert(record.urlString) }
        for queue in QueueStore.shared.queues.values {
            for item in queue { otherURLs.insert(item) }
        }
        return DownloadStorageManager.listDownloadedItems(
            libraryURLStrings: libraryURLs,
            activeURLStrings: activeURLs,
            otherReferencedURLStrings: otherURLs,
            titleLookup: downloadedTitleLookup()
        )
    }

    /// 删除单个托管下载文件：先从正在显示的屏幕、壁纸库（含播放队列）与历史中移除，再删除磁盘文件与缩略图缓存。
    @discardableResult
    static func deleteManagedDownload(at url: URL) -> Bool {
        guard url.isFileURL else { return false }
        let canonical = url.standardizedFileURL.resolvingSymlinksInPath().path
        let manager = SharedWallpaperWindowManager.shared
        var affectedURLs: [String] = [url.absoluteString]

        // 1. 清除正在显示该文件的屏幕
        for (sid, session) in manager.sessions {
            if let activeURL = session.renderer?.url,
               activeURL.isFileURL,
               activeURL.standardizedFileURL.resolvingSymlinksInPath().path == canonical,
               let screen = NSScreen.screen(forUUID: sid) {
                manager.clear(for: screen)
                affectedURLs.append(activeURL.absoluteString)
            }
        }

        // 2. 从壁纸库移除（会自动从所有播放队列移除）
        let libraryMatches = LibraryStore.shared.items.filter { item in
            guard let itemURL = item.url, itemURL.isFileURL else { return false }
            return itemURL.standardizedFileURL.resolvingSymlinksInPath().path == canonical
        }
        for item in libraryMatches {
            affectedURLs.append(item.urlString)
            LibraryStore.shared.remove(item)
        }

        // 3. 从历史记录移除
        let historyMatches = HistoryStore.shared.records.filter { record in
            guard let recURL = record.url, recURL.isFileURL else { return false }
            return recURL.standardizedFileURL.resolvingSymlinksInPath().path == canonical
        }
        for recURLString in Set(historyMatches.map(\.urlString)) {
            affectedURLs.append(recURLString)
            HistoryStore.shared.remove(urlString: recURLString, screenID: "")
        }

        // 4. 删除托管文件
        do {
            let freed = try DownloadStorageManager.deleteManagedFile(at: url)
            cleanUpIfUnreferenced(affectedURLs)
            dlog("media stores: deleted managed download \(url.lastPathComponent), freed \(freed)B")
            return true
        } catch {
            errorLog("media stores: failed deleting managed download \(url.lastPathComponent): \(error.localizedDescription)")
            return false
        }
    }

    /// 安全清理未被壁纸库、历史记录、播放队列及当前屏幕引用的托管下载文件（存储未安全加载时拒绝清理）。
    @discardableResult
    static func purgeUnusedManagedDownloads(clearResume: Bool = true) -> (removedCount: Int, freedBytes: Int64) {
        guard isLoadedSafely else {
            errorLog("media stores: refused purging managed downloads because stores are not loaded safely")
            return (0, 0)
        }
        let result = DownloadStorageManager.purgeAllUnreferenced(
            referencedURLStrings: allReferencedURLStrings(),
            clearResume: clearResume
        )
        dlog("media stores: purged \(result.removedCount) unused managed download(s), freed \(result.freedBytes)B")
        return result
    }

    /// 条目被移除后的清理：既不在壁纸库也不在历史中的 URL，删除其缩略图（内存 + 磁盘 + 网页快照）
    /// 并调度回收 per-URL 书签。隐私考虑：缩略图不应比条目活得更久。
    static func cleanUpIfUnreferenced(_ urlStrings: [String]) {
        guard !urlStrings.isEmpty else { return }
        let library = LibraryStore.shared
        let history = HistoryStore.shared
        var seen = Set<String>()
        let orphaned = urlStrings.filter {
            seen.insert($0).inserted && !library.contains(urlString: $0) && !history.contains(urlString: $0)
        }.compactMap(URL.init(string:))
        guard !orphaned.isEmpty else { return }
        ThumbnailGenerator.removeCached(for: orphaned)
        MediaAccess.schedulePurgeUnreferencedURLBookmarks()
        dlog("media stores: \(orphaned.count) unreferenced item(s); thumbnails deleted")
    }

    /// 同步写入各存储尚未落盘的修改（应用退出时）
    static func flushAll() {
        LibraryStore.shared.flush()
        HistoryStore.shared.flush()
        QueueStore.shared.flush()
    }
}
