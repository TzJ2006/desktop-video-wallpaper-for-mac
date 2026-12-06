import AppKit

/// 每屏播放队列（与壁纸库分离）：`屏幕 UUID → 有序的 URL 字符串`，同一队列内不重复。
/// 持久化在 `Application Support/<bundle id>/Queues.json`（FileBackedStore，防抖后台原子写入）。
/// - 队列项引用壁纸库条目：只有库中的视频 / 图片可以入队（网页永不入队）；条目离开壁纸库时从所有队列移除。
/// - 自动连播与手动「下一个」都播放屏幕的队列（跟随接入的屏幕时为其根屏幕的队列，见 `effectiveQueue`）。
/// - 每次修改通知连播控制器（`SlideshowController.queueDidChange`），由它保持当前项并只改变之后的播放。
/// 逻辑不依赖单例：库成员查询、跟随解析与存储目录都可注入，便于单元测试。
@MainActor
final class QueueStore: ObservableObject {
    static let shared = QueueStore()

    /// 持久化文件结构（带版本号，便于以后演进）
    struct FileContents: Codable, Sendable {
        var version: Int = 1
        var queues: [String: [String]]
    }

    /// 一次性「从旧的全局连播填充队列」是否已执行的 UserDefaults 键
    static let seedDoneKey = "queueSeedDone"

    /// 屏幕 UUID → 有序的 URL 字符串（壁纸库条目的 urlString）
    @Published private(set) var queues: [String: [String]] = [:]

    private let file: FileBackedStore<FileContents>
    /// urlString → 壁纸库条目的 contentType（不在库中为 nil）
    private let libraryContentType: (String) -> String?
    /// 屏幕 → 解析后的根跟随对象（接入时）
    private let activeLeader: (String) -> String?
    /// 某屏队列改变后的回调；隔离实例为 nil
    private let onChange: ((String) -> Void)?

    /// 文件已安全加载（不存在或解码成功）；否则本次运行禁止书签回收。
    var isLoadedSafely: Bool { file.isLoadedSafely }

    private init() {
        file = FileBackedStore<FileContents>(name: "Queues.json")
        libraryContentType = { LibraryStore.shared.contentType(forURLString: $0) }
        activeLeader = { ScreenSettingsStore.shared.activeLeaderID(forScreenID: $0) }
        onChange = { SlideshowController.shared.queueDidChange(forScreenID: $0) }
        load()
        dlog("queues loaded for \(queues.count) screen(s)")
    }

    /// 单元测试用的隔离实例：Queues.json 位于 `directory`，不联动其它单例。
    init(
        isolatedIn directory: URL, saveDelay: TimeInterval = 1.0,
        libraryContentType: @escaping (String) -> String?,
        activeLeader: @escaping (String) -> String? = { _ in nil }
    ) {
        file = FileBackedStore<FileContents>(name: "Queues.json", directory: directory, saveDelay: saveDelay)
        self.libraryContentType = libraryContentType
        self.activeLeader = activeLeader
        onChange = nil
        load()
    }

    private func load() {
        guard case .loaded(let contents) = file.load() else { return }
        // 读取时去重、去掉空队列（手工编辑 / 旧版本写入的数据也保持不变量）
        var cleaned: [String: [String]] = [:]
        for (sid, list) in contents.queues {
            let unique = Self.deduplicated(list)
            if !unique.isEmpty { cleaned[sid] = unique }
        }
        queues = cleaned
    }

    // MARK: - 查询

    /// 本屏自己保存的队列。
    func queue(forScreenID sid: String) -> [String] {
        queues[sid] ?? []
    }

    /// 生效的队列：跟随接入的屏幕时为根屏幕的队列。
    func effectiveQueue(forScreenID sid: String) -> [String] {
        queue(forScreenID: activeLeader(sid) ?? sid)
    }

    /// 生效队列中可播放的项（按壁纸库解析，不在库中 / 网页 / URL 无效的项被丢弃）。
    func media(forScreenID sid: String) -> [(url: URL, isVideo: Bool)] {
        effectiveQueue(forScreenID: sid).compactMap { key in
            guard let type = libraryContentType(key), type != "web", let url = URL(string: key) else { return nil }
            return (url, type == "video")
        }
    }

    /// 该 URL 是否可以入队（在壁纸库中且不是网页）。
    func isQueueable(_ urlString: String) -> Bool {
        guard let type = libraryContentType(urlString) else { return false }
        return type != "web"
    }

    // MARK: - 修改（作用于本屏自己保存的队列）

    /// 追加到队尾；跳过已在队列中 / 不在库中 / 网页的项。返回实际加入的数量。
    @discardableResult
    func append(_ urlStrings: [String], toScreenID sid: String) -> Int {
        var list = queue(forScreenID: sid)
        var present = Set(list)
        var added = 0
        for key in urlStrings where isQueueable(key) && present.insert(key).inserted {
            list.append(key)
            added += 1
        }
        guard added > 0 else { return 0 }
        commit(list, forScreenID: sid)
        dlog("queue \(sid): appended \(added) item(s)")
        return added
    }

    /// 在 `index`（插入前队列中的位置，越界时夹到两端）插入新项，保持给定顺序；
    /// 跳过已在队列中 / 不在库中 / 网页的项（已在队列中的项用 `move` 调整位置）。返回实际插入的数量。
    @discardableResult
    func insert(_ urlStrings: [String], at index: Int, inScreenID sid: String) -> Int {
        var list = queue(forScreenID: sid)
        var present = Set(list)
        let fresh = urlStrings.filter { isQueueable($0) && present.insert($0).inserted }
        guard !fresh.isEmpty else { return 0 }
        list.insert(contentsOf: fresh, at: min(max(index, 0), list.count))
        commit(list, forScreenID: sid)
        dlog("queue \(sid): inserted \(fresh.count) item(s) at \(index)")
        return fresh.count
    }

    /// 拖放到队列中的某个位置（`index` 为放下前队列中的位置，即放在原第 `index` 项之前）：
    /// 已在队列中的项移动过去，新项插入，多项保持给定顺序。返回是否接受了任一项。
    @discardableResult
    func place(_ urlStrings: [String], at index: Int, inScreenID sid: String) -> Bool {
        var target = min(max(index, 0), queue(forScreenID: sid).count)
        var accepted = false
        for key in urlStrings {
            if let from = queue(forScreenID: sid).firstIndex(of: key) {
                move(fromOffsets: IndexSet(integer: from), toOffset: target, inScreenID: sid)
                // 移动后它位于 target（从前面移来时为 target - 1），下一项放在它之后
                target = (from < target ? target - 1 : target) + 1
                accepted = true
            } else if insert([key], at: target, inScreenID: sid) > 0 {
                target += 1
                accepted = true
            }
        }
        return accepted
    }

    /// 把某项放到当前项之后（已在队列中则移动，否则加入）。当前项为 nil 或不在队列中时放到队首；
    /// 与当前项相同时不做任何修改。
    func insertNext(_ urlString: String, after currentURLString: String?, inScreenID sid: String) {
        guard isQueueable(urlString), urlString != currentURLString else { return }
        var list = queue(forScreenID: sid)
        list.removeAll { $0 == urlString }
        let index = currentURLString.flatMap { list.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
        list.insert(urlString, at: index)
        commit(list, forScreenID: sid)
        dlog("queue \(sid): \(urlString) queued at \(index)")
    }

    /// 移动（与 SwiftUI `onMove` 的语义一致：`toOffset` 是移动前数组中的目标位置）。
    func move(fromOffsets offsets: IndexSet, toOffset destination: Int, inScreenID sid: String) {
        let list = queue(forScreenID: sid)
        let moved = Self.moving(list, fromOffsets: offsets, toOffset: destination)
        guard moved != list else { return }
        commit(moved, forScreenID: sid)
    }

    func remove(_ urlStrings: [String], fromScreenID sid: String) {
        let drop = Set(urlStrings)
        let list = queue(forScreenID: sid)
        let kept = list.filter { !drop.contains($0) }
        guard kept.count != list.count else { return }
        commit(kept, forScreenID: sid)
    }

    func clear(screenID sid: String) {
        guard !queue(forScreenID: sid).isEmpty else { return }
        commit([], forScreenID: sid)
        dlog("queue \(sid): cleared")
    }

    /// 条目离开壁纸库：从所有队列移除。
    func removeEverywhere(urlString: String) {
        for (sid, list) in queues where list.contains(urlString) {
            commit(list.filter { $0 != urlString }, forScreenID: sid)
        }
    }

    /// 立即同步写入（退出时）
    func flush() { file.flush() }

    // MARK: - 一次性填充

    /// 首次运行新版本时执行一次：旧的全局连播（`slideshowEnabled`）开着时，为给定屏幕（保存过配置的与已接入的）
    /// 中队列为空的屏幕填入 `media()`（旧的来源过滤 + 画廊排序），使正在进行的连播不会悄悄停下；否则队列保持为空。
    /// 返回本次是否填充了队列。
    @discardableResult
    func seedFromLegacySlideshowIfNeeded(
        defaults: UserDefaults, screenIDs: [String], media: () -> [String]
    ) -> Bool {
        guard !defaults.bool(forKey: Self.seedDoneKey) else { return false }
        defaults.set(true, forKey: Self.seedDoneKey)
        guard defaults.object(forKey: "slideshowEnabled") as? Bool == true else {
            dlog("queue seeding: legacy slideshow off; queues start empty")
            return false
        }
        let items = Self.deduplicated(media().filter(isQueueable))
        guard !items.isEmpty else { return false }
        var seeded = 0
        for sid in Self.deduplicated(screenIDs) where queue(forScreenID: sid).isEmpty {
            queues[sid] = items
            seeded += 1
        }
        guard seeded > 0 else { return false }
        scheduleSave()
        dlog("queue seeding: \(seeded) screen(s) seeded with \(items.count) item(s) from the legacy slideshow")
        return true
    }

    /// 单例的一次性填充：保存过配置的屏幕（含已断开的）与已接入的屏幕，列表为旧版连播列表。
    /// 在启动恢复之前调用；不通知连播控制器（恢复完成后由 `SlideshowController.apply()` 逐屏启动）。
    func seedFromLegacySlideshowIfNeeded() {
        let ids = Array(ScreenConfigStore.all().keys) + NSScreen.screens.map(\.dv_displayUUID)
        seedFromLegacySlideshowIfNeeded(defaults: .standard, screenIDs: ids) {
            LibraryStore.shared.slideshowMedia().map(\.url.absoluteString)
        }
    }

    // MARK: - 内部

    private func commit(_ list: [String], forScreenID sid: String) {
        if list.isEmpty { queues.removeValue(forKey: sid) } else { queues[sid] = list }
        scheduleSave()
        onChange?(sid)
    }

    private func scheduleSave() {
        file.scheduleSave { [unowned self] in FileContents(queues: self.queues) }
    }

    nonisolated static func deduplicated(_ list: [String]) -> [String] {
        var seen = Set<String>()
        return list.filter { seen.insert($0).inserted }
    }

    /// 纯函数：把 `offsets` 处的元素（保持相对顺序）移到 `destination`（移动前数组中的位置）之前。
    nonisolated static func moving<T>(_ list: [T], fromOffsets offsets: IndexSet, toOffset destination: Int) -> [T] {
        let valid = offsets.filter { $0 >= 0 && $0 < list.count }
        guard !valid.isEmpty else { return list }
        let picked = valid.map { list[$0] }
        var rest: [T] = []
        for (i, element) in list.enumerated() where !offsets.contains(i) { rest.append(element) }
        let insertAt = min(max(destination - valid.filter { $0 < destination }.count, 0), rest.count)
        rest.insert(contentsOf: picked, at: insertAt)
        return rest
    }
}
