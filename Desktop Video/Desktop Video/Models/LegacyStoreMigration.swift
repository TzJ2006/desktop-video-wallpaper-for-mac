import Foundation
import AppKit

/// 一次性把旧版 UserDefaults 中的壁纸库 / 历史 / 播放列表迁移到 Library.json 与 History.json。
///
/// 旧数据：
/// - "wallpaperHistory"：`[LegacyWallpaperHistoryEntry]`，壁纸库与历史混在一个数组里，以 inLibrary / played 区分；
/// - "wallpaperPlaylist"：`[LegacyPlaylistItem]`，单文件或文件夹（含枚举到的子文件）；
/// - "wallpaperHistory.corrupt" / "wallpaperPlaylist.corrupt"：旧版解码失败时备份的原始数据。
///
/// 映射：
/// - inLibrary 的条目 → 壁纸库条目（保留 addedAt / lastUsedAt）；
/// - played 的条目 → 每个 playedScreens（屏幕 → 时间）一条历史记录；没有屏幕归属的旧条目归到当前主显示器
///   （无显示器时 screenID 为空，在所有屏幕上显示）；每屏保留最近 100 条；
/// - 播放列表中不在库里的文件、文件夹的每个子文件 → 壁纸库条目。
///   壁纸库上限 1000：已有库条目优先，其后按播放列表顺序加入放得下的，其余跳过并记录日志。
///
/// 已存在的新文件绝不覆盖（例如上次只写成功了一个）。两份文件都就位、无法（完整）解码的旧数据已原样导出为文件、
/// 且所有旧值已写入一次性备份（`LegacyDefaultsBackup`）后，才删除旧的 UserDefaults 键；
/// 任一步失败则保留旧键，下次启动重试，本次运行禁止书签回收。
@MainActor
enum LegacyStoreMigration {
    nonisolated static let historyKey = "wallpaperHistory"
    nonisolated static let playlistKey = "wallpaperPlaylist"
    private static let backupKeys = [historyKey + ".corrupt", playlistKey + ".corrupt"]

    private static var didRun = false
    /// 迁移未失败（无需迁移也算成功）。失败时本次运行禁止 per-URL 书签回收，避免删掉仍需的书签。
    private(set) static var succeeded = true

    /// 由 LibraryStore / HistoryStore 的 init 在加载文件前调用；只执行一次。
    static func runIfNeeded() {
        guard !didRun else { return }
        didRun = true
        if !run(defaults: .standard, directory: LegacyDefaultsBackup.appSupportDirectory) {
            succeeded = false
        }
    }

    /// 执行迁移（单元测试传入隔离的 UserDefaults 套件与临时目录）。返回是否成功（无需迁移也算成功）。
    @discardableResult
    static func run(defaults: UserDefaults, directory: URL?) -> Bool {
        let historyData = defaults.data(forKey: historyKey)
        let playlistData = defaults.data(forKey: playlistKey)
        let presentBackups = backupKeys.filter { defaults.object(forKey: $0) != nil }
        guard historyData != nil || playlistData != nil || !presentBackups.isEmpty else { return true }
        dlog("legacy migration start (history=\(historyData?.count ?? 0)B playlist=\(playlistData?.count ?? 0)B)")

        var ok = true
        // 1. 解码（逐项容错：单个坏条目不影响其余）；整体无法解码则原样导出为文件
        // 部分条目无法解码时，原始数据同样原样导出（导出后才可能删除旧键）
        var entries: [LegacyWallpaperHistoryEntry] = []
        if let historyData {
            if let decoded = decodeLossy(LegacyWallpaperHistoryEntry.self, from: historyData) {
                entries = decoded.values
                if decoded.dropped > 0 {
                    ok = exportRaw(historyData, fileName: historyKey + ".legacy-partial", directory: directory) && ok
                }
            } else {
                ok = exportRaw(historyData, fileName: historyKey + ".legacy-corrupt", directory: directory) && ok
            }
        }
        var playlist: [LegacyPlaylistItem] = []
        if let playlistData {
            if let decoded = decodeLossy(LegacyPlaylistItem.self, from: playlistData) {
                playlist = decoded.values
                if decoded.dropped > 0 {
                    ok = exportRaw(playlistData, fileName: playlistKey + ".legacy-partial", directory: directory) && ok
                }
            } else {
                ok = exportRaw(playlistData, fileName: playlistKey + ".legacy-corrupt", directory: directory) && ok
            }
        }
        for key in presentBackups {
            if let data = defaults.data(forKey: key) {
                ok = exportRaw(data, fileName: key, directory: directory) && ok
            }
        }

        // 2. 映射并写入新文件（已存在的不覆盖）
        let libraryFile = FileBackedStore<LibraryStore.FileContents>(name: "Library.json", directory: directory)
        let historyFile = FileBackedStore<HistoryStore.FileContents>(name: "History.json", directory: directory)
        if !libraryFile.fileExists {
            let library = buildLibrary(entries: entries, playlist: playlist)
            ok = libraryFile.writeNow(LibraryStore.FileContents(items: library)) && ok
            dlog("legacy migration wrote \(library.count) library item(s)")
        }
        if !historyFile.fileExists {
            let history = buildHistory(entries: entries)
            ok = historyFile.writeNow(HistoryStore.FileContents(records: history)) && ok
            dlog("legacy migration wrote \(history.count) history record(s)")
        }

        // 3. 删除前把所有旧值写入一次性备份（从不覆盖已有备份）
        ok = LegacyDefaultsBackup.ensureBackup(defaults: defaults, directory: directory) && ok

        // 4. 全部成功后才删除旧键
        guard ok else {
            errorLog("legacy migration incomplete; old UserDefaults keys kept for a retry on next launch")
            return false
        }
        for key in [historyKey, playlistKey] + backupKeys { defaults.removeObject(forKey: key) }
        dlog("legacy migration finished; old UserDefaults keys removed")
        return true
    }

    // MARK: - 映射

    private static let maxLibrary = 1000
    private static let maxHistoryPerScreen = 100

    private static func buildLibrary(entries: [LegacyWallpaperHistoryEntry], playlist: [LegacyPlaylistItem]) -> [LibraryItem] {
        var library: [LibraryItem] = []
        var keys = Set<String>()
        // 已有库条目全部保留（优先于播放列表）
        for entry in entries where entry.inLibrary && keys.insert(entry.urlString).inserted {
            library.append(LibraryItem(
                urlString: entry.urlString, contentType: entry.contentType,
                addedAt: entry.addedAt, lastUsedAt: entry.lastUsedAt))
        }
        // 只在历史中的条目的使用时间：播放列表项转入库时沿用
        var lastUsed: [String: Date] = [:]
        for entry in entries { if let date = entry.lastUsedAt { lastUsed[entry.urlString] = date } }

        let now = Date()
        var added = 0
        var skipped = 0
        func addFromPlaylist(_ urlString: String, contentType: String) {
            guard !keys.contains(urlString) else { return }
            guard library.count < maxLibrary else { skipped += 1; return }
            keys.insert(urlString)
            // 依次递减 1 毫秒：「最近添加」排序下保持播放列表原有顺序
            library.append(LibraryItem(
                urlString: urlString, contentType: contentType,
                addedAt: now.addingTimeInterval(-Double(added) * 0.001),
                lastUsedAt: lastUsed[urlString]))
            added += 1
        }
        for item in playlist {
            if item.isFolder {
                for child in item.childURLStrings {
                    let type = URL(string: child).map { MediaAccess.isVideo($0) } == true ? "video" : "image"
                    addFromPlaylist(child, contentType: type)
                }
            } else {
                addFromPlaylist(item.urlString, contentType: item.contentType == "video" ? "video" : "image")
            }
        }
        if added > 0 || skipped > 0 {
            dlog("legacy migration: \(added) playlist item(s) added to library")
        }
        if skipped > 0 {
            errorLog("legacy migration: library cap \(maxLibrary) reached; \(skipped) playlist item(s) not added")
        }
        return library
    }

    private static func buildHistory(entries: [LegacyWallpaperHistoryEntry]) -> [HistoryRecord] {
        // 没有屏幕归属的旧历史归到当前主显示器（与旧版 migrateLegacyPlayedScreens 相同）
        let fallbackScreen = (NSScreen.main ?? NSScreen.screens.first)?.dv_displayUUID ?? ""
        var records: [HistoryRecord] = []
        for entry in entries where entry.played {
            if entry.playedScreens.isEmpty {
                records.append(HistoryRecord(
                    urlString: entry.urlString, contentType: entry.contentType,
                    screenID: fallbackScreen, date: entry.lastUsedAt ?? entry.timestamp))
            } else {
                for (screenID, date) in entry.playedScreens {
                    records.append(HistoryRecord(
                        urlString: entry.urlString, contentType: entry.contentType,
                        screenID: screenID, date: date))
                }
            }
        }
        records.sort { $0.date > $1.date }
        // 每屏同一 URL 只留一条（URL 在旧数组中唯一，这里只是防御），每屏最多 100 条
        var perScreen: [String: Int] = [:]
        var seen = Set<String>()
        return records.filter { record in
            guard seen.insert(record.id).inserted else { return false }
            let count = perScreen[record.screenID, default: 0]
            guard count < maxHistoryPerScreen else { return false }
            perScreen[record.screenID] = count + 1
            return true
        }
    }

    // MARK: - 工具

    /// 逐项容错解码 JSON 数组；顶层不是数组时返回 nil。`dropped` 为无法解码而丢弃的条目数。
    private static func decodeLossy<T: Decodable>(_ type: T.Type, from data: Data) -> (values: [T], dropped: Int)? {
        guard let wrapped = try? JSONDecoder().decode([LossyDecodable<T>].self, from: data) else { return nil }
        let values = wrapped.compactMap(\.value)
        if values.count < wrapped.count {
            errorLog("legacy migration: \(wrapped.count - values.count) of \(wrapped.count) \(T.self) item(s) could not be decoded; raw data will be exported")
        }
        return (values, wrapped.count - values.count)
    }

    /// 把无法（完整）迁移的原始数据原样写成存储目录下的文件，便于排查与手动恢复（从不覆盖已有文件）。
    private static func exportRaw(_ data: Data, fileName: String, directory: URL?) -> Bool {
        guard let directory,
              let url = LegacyDefaultsBackup.writeNewFile(data, preferredName: fileName, directory: directory) else {
            errorLog("legacy migration: export of \(fileName) failed")
            return false
        }
        errorLog("legacy migration: exported raw data (\(data.count) bytes) to \(url.lastPathComponent)")
        return true
    }
}

/// 解码失败时为 nil 的包装（数组逐项容错）
private struct LossyDecodable<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws {
        value = try? T(from: decoder)
    }
}

/// 旧版 "wallpaperHistory" 数组中的条目（只用于迁移解码）。缺失字段的默认值与旧版解码一致。
private struct LegacyWallpaperHistoryEntry: Decodable {
    let urlString: String
    let contentType: String
    let timestamp: Date
    let played: Bool
    let inLibrary: Bool
    let addedAt: Date
    let lastUsedAt: Date?
    let playedScreens: [String: Date]

    private enum CodingKeys: String, CodingKey {
        case urlString, contentType, timestamp, played, inLibrary, addedAt, lastUsedAt, playedScreens
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        urlString = try c.decode(String.self, forKey: .urlString)
        contentType = try c.decodeIfPresent(String.self, forKey: .contentType) ?? "image"
        timestamp = try c.decodeIfPresent(Date.self, forKey: .timestamp) ?? Date()
        played = try c.decodeIfPresent(Bool.self, forKey: .played) ?? true
        inLibrary = try c.decodeIfPresent(Bool.self, forKey: .inLibrary) ?? !played
        addedAt = try c.decodeIfPresent(Date.self, forKey: .addedAt) ?? timestamp
        lastUsedAt = try c.decodeIfPresent(Date.self, forKey: .lastUsedAt) ?? (played ? timestamp : nil)
        playedScreens = try c.decodeIfPresent([String: Date].self, forKey: .playedScreens) ?? [:]
    }
}

/// 旧版 "wallpaperPlaylist" 数组中的条目（只用于迁移解码）。只有 urlString 必需，其余按 URL 推导。
private struct LegacyPlaylistItem: Decodable {
    let urlString: String
    let isFolder: Bool
    let contentType: String
    let childURLStrings: [String]

    private enum CodingKeys: String, CodingKey {
        case urlString, isFolder, contentType, childURLStrings
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        urlString = try c.decode(String.self, forKey: .urlString)
        let url = URL(string: urlString)
        childURLStrings = try c.decodeIfPresent([String].self, forKey: .childURLStrings) ?? []
        isFolder = try c.decodeIfPresent(Bool.self, forKey: .isFolder) ?? url?.hasDirectoryPath ?? false
        let fallbackType = isFolder ? "folder" : (url.map { MediaAccess.isVideo($0) } == true ? "video" : "image")
        contentType = try c.decodeIfPresent(String.self, forKey: .contentType) ?? fallbackType
    }
}
