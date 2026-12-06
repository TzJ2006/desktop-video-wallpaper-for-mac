import Foundation

/// 历史记录：每块屏幕最近设为壁纸的内容（与壁纸库分离）。每屏同一 URL 只保留最近一条，每屏最多 maxPerScreen 条。
/// 持久化在 `Application Support/<bundle id>/History.json`（FileBackedStore，防抖后台原子写入）。
/// URL 不再被任何历史记录与壁纸库引用时，删除其缩略图并调度 per-URL 书签回收（见 MediaStores）。
@MainActor
final class HistoryStore: ObservableObject {
    static let shared = HistoryStore()

    struct FileContents: Codable {
        var version: Int = 1
        var records: [HistoryRecord]
    }

    /// 全部记录，按时间新→旧
    @Published private(set) var records: [HistoryRecord] = []

    /// 每块屏幕保留的历史条数
    let maxPerScreen = 100

    private let file: FileBackedStore<FileContents>
    /// 隔离实例（单元测试）：文件在指定目录，不与壁纸库单例 / 缩略图 / 书签回收联动
    private let isIsolated: Bool

    var isLoadedSafely: Bool { file.isLoadedSafely }

    private init() {
        file = FileBackedStore<FileContents>(name: "History.json")
        isIsolated = false
        LegacyStoreMigration.runIfNeeded()
        if case .loaded(let contents) = file.load() {
            records = contents.records.sorted { $0.date > $1.date }
        }
        dlog("history loaded \(records.count) record(s)")
    }

    /// 单元测试用的隔离实例：History.json 位于 `directory`，不执行旧数据迁移，也不联动其它单例。
    init(isolatedIn directory: URL, saveDelay: TimeInterval = 1.0) {
        file = FileBackedStore<FileContents>(name: "History.json", directory: directory, saveDelay: saveDelay)
        isIsolated = true
        if case .loaded(let contents) = file.load() {
            records = contents.records.sorted { $0.date > $1.date }
        }
    }

    // MARK: - 查询

    /// 指定屏幕的历史（新→旧，按 URL 去重）。无法归属屏幕的旧记录（screenID 为空）在所有屏幕上显示；
    /// screenID 为空（尚无有效屏幕选择）时显示全部屏幕的历史。
    func records(for screenID: String) -> [HistoryRecord] {
        var seen = Set<String>()
        return records.filter {
            (screenID.isEmpty || $0.screenID == screenID || $0.screenID.isEmpty)
                && seen.insert($0.urlString).inserted
        }
    }

    /// 该 URL 在任一屏幕上最近一次被设为壁纸的时间
    func lastUsed(urlString: String) -> Date? {
        records.first { $0.urlString == urlString }?.date
    }

    /// 历史中是否仍有该 URL
    func contains(urlString: String) -> Bool {
        records.contains { $0.urlString == urlString }
    }

    // MARK: - 修改

    /// 记录一次「设为壁纸」。该屏最近一条已是同一 URL（启动恢复 / 唤醒重载等重复记录）时不做任何修改与写入。
    func record(url: URL, contentType: String, screenID: String) {
        let key = url.absoluteString
        if let latest = records.first(where: { $0.screenID == screenID }), latest.urlString == key {
            return
        }
        let now = Date()
        records.removeAll { $0.screenID == screenID && $0.urlString == key }
        records.insert(HistoryRecord(urlString: key, contentType: contentType, screenID: screenID, date: now), at: 0)
        let trimmed = trim(screenID: screenID)
        if !isIsolated { LibraryStore.shared.markUsed(urlString: key, at: now) }
        scheduleSave()
        if !trimmed.isEmpty { cleanUpIfUnreferenced(trimmed) }
    }

    /// 从指定屏幕的历史中移除某 URL（历史行右键菜单）。screenID 为空时从所有屏幕移除。
    /// 旧的无屏幕归属记录随任意屏幕的移除一并去掉（它们在每块屏幕上都显示）。
    func remove(urlString: String, screenID: String) {
        let before = records.count
        records.removeAll {
            $0.urlString == urlString && (screenID.isEmpty || $0.screenID == screenID || $0.screenID.isEmpty)
        }
        guard records.count != before else { return }
        scheduleSave()
        cleanUpIfUnreferenced([urlString])
        dlog("history removed \(urlString) from screen \(screenID)")
    }

    /// 清空指定屏幕的历史（含无屏幕归属的旧记录）；screenID 为空时清空全部。
    func clear(screenID: String) {
        let removed = records.filter { screenID.isEmpty || $0.screenID == screenID || $0.screenID.isEmpty }
        guard !removed.isEmpty else { return }
        records.removeAll { screenID.isEmpty || $0.screenID == screenID || $0.screenID.isEmpty }
        scheduleSave()
        cleanUpIfUnreferenced(removed.map(\.urlString))
        dlog("history cleared \(removed.count) record(s) for screen \(screenID)")
    }

    /// 立即同步写入（退出时）
    func flush() { file.flush() }

    // MARK: - 内部

    /// 该屏超出 maxPerScreen 的旧记录删除，返回被删除记录的 URL
    private func trim(screenID: String) -> [String] {
        // records 已按时间新→旧：该屏第 maxPerScreen 条之后的都是溢出
        let overflow = records.indices.filter { records[$0].screenID == screenID }.dropFirst(maxPerScreen)
        guard !overflow.isEmpty else { return [] }
        let removed = overflow.map { records[$0].urlString }
        let drop = Set(overflow)
        records = records.indices.filter { !drop.contains($0) }.map { records[$0] }
        if !removed.isEmpty { dlog("history trimmed \(removed.count) record(s) on screen \(screenID)") }
        return removed
    }

    private func scheduleSave() {
        file.scheduleSave { [unowned self] in FileContents(records: self.records) }
    }

    private func cleanUpIfUnreferenced(_ urlStrings: [String]) {
        guard !isIsolated else { return }
        MediaStores.cleanUpIfUnreferenced(urlStrings)
    }
}
