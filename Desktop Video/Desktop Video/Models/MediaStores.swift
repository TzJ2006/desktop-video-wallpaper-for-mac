import Foundation

/// 壁纸库、历史记录与播放队列之间的协调：跨存储的引用判断、统一刷新与加载状态。
@MainActor
enum MediaStores {
    /// 三个存储都已安全加载（文件不存在或解码成功，且旧数据迁移未失败）；否则禁止书签回收。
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
