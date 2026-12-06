import Foundation

/// 壁纸库：用户收藏的视频 / 图片 / 网页，画廊的数据源，也是自动连播的来源。
/// 持久化在 `Application Support/<bundle id>/Library.json`（FileBackedStore，防抖后台原子写入）。
/// - 上限 maxItems 只在添加时检查：放不下的新条目被跳过并返回跳过数，绝不为腾位置删除已有条目。
/// - 条目被移除且历史中也不再引用该 URL 时，删除其缩略图并调度 per-URL 书签回收（见 MediaStores）。
/// - 条目被移除时同时从所有屏幕的播放队列中移除（QueueStore；连播随之更新）。
@MainActor
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    /// 持久化文件结构（带版本号，便于以后演进）
    struct FileContents: Codable {
        var version: Int = 1
        var items: [LibraryItem]
    }

    /// 条目，新加入的在前（插入顺序）
    @Published private(set) var items: [LibraryItem] = []

    /// 壁纸库条目上限，与 MediaAccess.scanFolder 的枚举上限一致
    let maxItems = 1000

    private let file: FileBackedStore<FileContents>
    /// 隔离实例（单元测试）注入的历史存储；非 nil 时不与连播 / 缩略图 / 书签回收等单例联动
    private let isolatedHistory: HistoryStore?
    private var history: HistoryStore { isolatedHistory ?? HistoryStore.shared }
    /// urlString → 下标，加速查重（随 items 重建）
    private var indexByURL: [String: Int] = [:]

    /// 文件已安全加载（不存在或解码成功）；否则本次运行禁止书签回收，避免误删。
    var isLoadedSafely: Bool { file.isLoadedSafely }

    private init() {
        file = FileBackedStore<FileContents>(name: "Library.json")
        isolatedHistory = nil
        URLBookmarkFileStore.shared.preload()
        // 首次启动新版本：把旧 UserDefaults 数据迁移成文件（幂等，只执行一次）
        LegacyStoreMigration.runIfNeeded()
        if case .loaded(let contents) = file.load() {
            items = contents.items
        }
        rebuildIndex()
        dlog("library loaded \(items.count) item(s)")
        // 启动稍后回收一次不再被引用的 per-URL 书签（清理旧版本遗留的孤儿书签）
        MediaAccess.schedulePurgeUnreferencedURLBookmarksFromAnyThread(delay: 30)
    }

    /// 单元测试用的隔离实例：Library.json 位于 `directory`，「最近使用」查询 `history`，
    /// 不执行旧数据迁移，也不联动其它单例。
    init(isolatedIn directory: URL, history: HistoryStore, saveDelay: TimeInterval = 1.0) {
        file = FileBackedStore<FileContents>(name: "Library.json", directory: directory, saveDelay: saveDelay)
        isolatedHistory = history
        if case .loaded(let contents) = file.load() {
            items = contents.items
        }
        rebuildIndex()
    }

    // MARK: - 查询

    var count: Int { items.count }

    func contains(urlString: String) -> Bool { indexByURL[urlString] != nil }

    /// 库中该 URL 条目的类型（"video" / "image" / "web"）；不在库中为 nil。
    func contentType(forURLString urlString: String) -> String? {
        indexByURL[urlString].map { items[$0].contentType }
    }

    /// 按画廊排序方式排序后的条目
    func items(sortedBy order: AppState.LibrarySortOrder) -> [LibraryItem] {
        Self.sort(items, by: order)
    }

    /// 旧版自动连播的媒体序列：按画廊当前排序、按来源设置过滤，网页永不参与。
    /// 现在连播播放每屏的队列（QueueStore），这里只用于首次运行时从旧的全局连播一次性填充队列。
    func slideshowMedia(
        source: AppState.SlideshowSource = AppState.shared.slideshowSource,
        order: AppState.LibrarySortOrder = AppState.shared.librarySortOrder
    ) -> [(url: URL, isVideo: Bool)] {
        Self.sort(items.filter { source.includes($0) }, by: order).compactMap { item in
            item.url.map { ($0, item.isVideo) }
        }
    }

    // MARK: - 添加

    /// 确保 URL 在壁纸库中（单文件添加 / 网页入口）。已在库中或添加成功返回 true；库已满返回 false（已有条目不受影响）。
    @discardableResult
    func add(url: URL, contentType: String) -> Bool {
        let key = url.absoluteString
        if indexByURL[key] != nil { return true }
        guard items.count < maxItems else {
            errorLog("library cap \(maxItems) reached: \(url.lastPathComponent) not added")
            return false
        }
        items.insert(LibraryItem(
            url: url, contentType: contentType,
            lastUsedAt: history.lastUsed(urlString: key)), at: 0)
        rebuildIndex()
        didChangeMembership()
        return true
    }

    /// 批量加入（文件夹 / 多选导入）。已在库中的保持原状；只在历史中的 URL 同样作为新条目加入（保留其使用时间）。
    /// 已满时保留全部已有条目，只按顺序加入放得下的；返回因上限未加入的数量（0 表示全部加入）。
    @discardableResult
    func addMany(_ newItems: [(url: URL, contentType: String)]) -> Int {
        guard !newItems.isEmpty else { return 0 }
        let now = Date()
        var seen = Set<String>()
        var candidates: [LibraryItem] = []
        for (url, contentType) in newItems {
            let key = url.absoluteString
            guard indexByURL[key] == nil, seen.insert(key).inserted else { continue }
            candidates.append(LibraryItem(
                url: url, contentType: contentType, addedAt: now,
                lastUsedAt: history.lastUsed(urlString: key)))
        }
        guard !candidates.isEmpty else { return 0 }
        let room = max(0, maxItems - items.count)
        let skipped = max(0, candidates.count - room)
        if skipped > 0 {
            candidates = Array(candidates.prefix(room))
            errorLog("library cap \(maxItems) reached: skipped \(skipped) item(s), existing entries kept")
            // 被跳过文件的书签已由调用方创建；等「最近写入」保护期过后再回收
            if isolatedHistory == nil { MediaAccess.schedulePurgeUnreferencedURLBookmarks(delay: 130) }
        }
        guard !candidates.isEmpty else { return skipped }
        // 与旧实现一致：后添加的在前
        items.insert(contentsOf: candidates.reversed(), at: 0)
        rebuildIndex()
        didChangeMembership()
        dlog("library addMany added \(candidates.count), skipped \(skipped)")
        return skipped
    }

    /// 批量导入前的预筛：返回应导入的 URL（已在库中的 + 放得下的新条目）及因库满跳过的数量。
    /// 调用方只为返回的 URL 创建书签，避免为放不下的文件白建书签。
    func selectImportable(_ urls: [URL]) -> (accepted: [URL], skipped: Int) {
        var known = Set<String>()
        var room = max(0, maxItems - items.count)
        var accepted: [URL] = []
        var skipped = 0
        for url in urls {
            let key = url.absoluteString
            guard known.insert(key).inserted else { continue }
            if indexByURL[key] != nil {
                // 已在库中：addMany 不会改动它，但刷新其书签无害
                accepted.append(url)
            } else if room > 0 {
                room -= 1
                accepted.append(url)
            } else {
                skipped += 1
            }
        }
        return (accepted, skipped)
    }

    // MARK: - 移除 / 更新

    /// 从壁纸库移除。历史中不再引用该 URL 时一并删除缩略图并回收书签。
    func remove(_ item: LibraryItem) {
        guard let index = indexByURL[item.urlString] else { return }
        let removed = items.remove(at: index)
        rebuildIndex()
        didChangeMembership()
        if isolatedHistory == nil {
            QueueStore.shared.removeEverywhere(urlString: removed.urlString)
            MediaStores.cleanUpIfUnreferenced([removed.urlString])
        }
        dlog("library removed \(removed.fileName)")
    }

    /// 记录一次使用（历史 record 时调用）：只更新「最近使用」时间，不影响连播成员。
    func markUsed(urlString: String, at date: Date) {
        guard let index = indexByURL[urlString] else { return }
        items[index].lastUsedAt = date
        scheduleSave()
    }

    /// 立即同步写入（退出时）
    func flush() { file.flush() }

    // MARK: - 内部

    private func rebuildIndex() {
        indexByURL.removeAll(keepingCapacity: true)
        for (i, item) in items.enumerated() where indexByURL[item.urlString] == nil {
            indexByURL[item.urlString] = i
        }
    }

    private func scheduleSave() {
        file.scheduleSave { [unowned self] in FileContents(items: self.items) }
    }

    /// 成员变化：保存（连播只播放队列；移除的条目已在 remove 中从队列移除）
    private func didChangeMembership() {
        scheduleSave()
    }

    static func sort(_ items: [LibraryItem], by order: AppState.LibrarySortOrder) -> [LibraryItem] {
        switch order {
        case .nameAsc:
            return items.sorted {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        case .nameDesc:
            return items.sorted {
                $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedDescending
            }
        case .recentAdd:
            return items.sorted { $0.addedAt > $1.addedAt }
        case .recentUse:
            return items.sorted {
                ($0.lastUsedAt ?? .distantPast) > ($1.lastUsedAt ?? .distantPast)
            }
        }
    }
}
