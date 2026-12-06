import XCTest
@testable import Desktop_Video

/// ScreenConfig 的保存合并规则、「被用户清除」规则，以及旧数据迁移（备份 / 移动后的文件 / 部分无法解码）。
/// 全部使用隔离的 UserDefaults 套件、临时目录与隔离的书签存储，绝不触碰真实偏好设置或 Application Support。
final class ScreenConfigRulesTests: XCTestCase {
    private let url = URL(fileURLWithPath: "/tmp/dv-tests/next.mp4")

    /// 连播延迟保存只合并内容字段：切换后 3 秒内用户改的缩放 / 音量不被旧值覆盖。
    func testDeferredSaveMergesOnlyContentFields() {
        var latest = ScreenConfig()
        latest.lastURL = "file:///tmp/dv-tests/previous.png"
        latest.lastType = .image
        latest.scale = .custom(percent: 150)
        latest.lastCustomPercent = 150
        latest.volume = 0.3

        latest.mergeSave(url: url, kind: .video, scale: nil, volume: nil)

        XCTAssertEqual(latest.lastContentURL, url)
        XCTAssertEqual(latest.lastType, .video)
        XCTAssertEqual(latest.scale, .custom(percent: 150), "scale changed by the user must survive")
        XCTAssertEqual(latest.lastCustomPercent, 150)
        XCTAssertEqual(latest.volume, 0.3, "volume changed by the user must survive")
    }

    func testImmediateSaveWritesScaleAndVolume() {
        var config = ScreenConfig()
        config.volume = 0.3
        config.mergeSave(url: url, kind: .video, scale: .custom(percent: 220), volume: 0.8)
        XCTAssertEqual(config.scale, .custom(percent: 220))
        XCTAssertEqual(config.lastCustomPercent, 220)
        XCTAssertEqual(config.volume, 0.8)
        XCTAssertEqual(config.lastContentURL, url)
    }

    /// 书签创建失败（url 传 nil）时保留原有内容。
    func testSaveWithoutBookmarkKeepsPreviousContent() {
        var config = ScreenConfig()
        config.lastURL = "file:///tmp/dv-tests/previous.png"
        config.lastType = .image
        config.mergeSave(url: nil, kind: .video, scale: .fill, volume: nil)
        XCTAssertEqual(config.lastURL, "file:///tmp/dv-tests/previous.png")
        XCTAssertEqual(config.lastType, .image)
        XCTAssertEqual(config.scale, .fill)
    }

    func testClearedByUserRule() throws {
        let cleared = ScreenConfig.clearedByUser(preserving: nil)
        XCTAssertTrue(cleared.isClearedByUser)
        XCTAssertNil(cleared.lastURL)
        XCTAssertNil(cleared.volume)
        XCTAssertNil(cleared.scale)

        // 跨启动：编码 / 解码后仍保持
        let decoded = try JSONDecoder().decode(ScreenConfig.self, from: JSONEncoder().encode(cleared))
        XCTAssertTrue(decoded.isClearedByUser)

        // 设置内容即取消标记
        var withContent = decoded
        withContent.mergeSave(url: url, kind: .video, scale: nil, volume: nil)
        XCTAssertFalse(withContent.isClearedByUser)
        XCTAssertNil(withContent.clearedByUser)

        // 有内容时即使字段残留也不视为已清除
        var inconsistent = ScreenConfig()
        inconsistent.lastURL = url.absoluteString
        inconsistent.clearedByUser = true
        XCTAssertFalse(inconsistent.isClearedByUser)

        // 从未有过内容的屏幕（旧配置没有该字段）不算被清除：首次开启连播时照常参与
        let old = try JSONDecoder().decode(ScreenConfig.self, from: Data(#"{"volume":0.5}"#.utf8))
        XCTAssertFalse(old.isClearedByUser)
        XCTAssertFalse(ScreenConfig().isClearedByUser)
    }
}

final class LegacyMigrationBackupTests: XCTestCase {
    private func makeBookmarkStore(in dir: URL, defaults: UserDefaults) -> URLBookmarkFileStore {
        URLBookmarkFileStore(fileURL: dir.appendingPathComponent("URLBookmarks.plist"), defaults: defaults)
    }

    /// 迁移在删除旧键之前写出包含全部旧值（含书签数据与壁纸库 / 历史原始数据）的备份。
    func testScreenMigrationWritesBackupBeforeRemovingKeys() throws {
        let dir = try makeTemporaryDirectory()
        let defaults = makeIsolatedDefaults()
        let bookmarks = makeBookmarkStore(in: dir, defaults: defaults)
        let sid = "SCREEN-1"
        let bookmarkBlob = Data([0xDE, 0xAD, 0xBE, 0xEF])
        let historyBlob = Data("[]".utf8)
        defaults.set("https://example.com/", forKey: "lastURL-\(sid)")
        defaults.set("web", forKey: "lastType-\(sid)")
        defaults.set(0.4, forKey: "volume-\(sid)")
        defaults.set(bookmarkBlob, forKey: "bookmark-\(sid)")
        defaults.set(true, forKey: "scaleFill-\(sid)")
        defaults.set(historyBlob, forKey: LegacyStoreMigration.historyKey)

        let config = try XCTUnwrap(LegacyScreenKeys.migrate(
            screenID: sid, defaults: defaults, bookmarks: bookmarks, backupDirectory: dir))
        bookmarks.flush()

        XCTAssertEqual(config.lastURL, "https://example.com/")
        XCTAssertEqual(config.lastType, .web)
        XCTAssertEqual(config.scale, .fill)
        XCTAssertNotNil(defaults.data(forKey: "screenConfig-\(sid)"))
        for prefix in LegacyScreenKeys.prefixes {
            XCTAssertNil(defaults.object(forKey: "\(prefix)-\(sid)"), "\(prefix) removed after backup")
        }

        let backup = try XCTUnwrap(LegacyDefaultsBackup.readValues(at: dir.appendingPathComponent(LegacyDefaultsBackup.fileName)))
        XCTAssertEqual(backup["lastURL-\(sid)"] as? String, "https://example.com/")
        XCTAssertEqual(backup["lastType-\(sid)"] as? String, "web")
        XCTAssertEqual((backup["volume-\(sid)"] as? NSNumber)?.doubleValue, 0.4)
        XCTAssertEqual(backup["bookmark-\(sid)"] as? Data, bookmarkBlob)
        XCTAssertEqual(backup["scaleFill-\(sid)"] as? Bool, true)
        XCTAssertEqual(backup[LegacyStoreMigration.historyKey] as? Data, historyBlob,
                       "keys of the other migration are captured in the same one-time backup")
    }

    /// 已有备份从不覆盖：内容不同时另写新文件；已全部包含时不再写。
    func testExistingBackupIsNeverOverwritten() throws {
        let dir = try makeTemporaryDirectory()
        let defaults = makeIsolatedDefaults()
        let primary = dir.appendingPathComponent(LegacyDefaultsBackup.fileName)

        defaults.set("first", forKey: "lastURL-A")
        XCTAssertTrue(LegacyDefaultsBackup.ensureBackup(defaults: defaults, directory: dir))
        let original = try Data(contentsOf: primary)

        // 已包含全部旧值：不写新文件
        XCTAssertTrue(LegacyDefaultsBackup.ensureBackup(defaults: defaults, directory: dir))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: dir.path).count, 1)

        // 出现新的旧值：原文件不动，另写一个带时间戳的文件
        defaults.set("second", forKey: "lastURL-B")
        XCTAssertTrue(LegacyDefaultsBackup.ensureBackup(defaults: defaults, directory: dir))
        XCTAssertEqual(try Data(contentsOf: primary), original, "existing backup must not be overwritten")
        let files = try FileManager.default.contentsOfDirectory(atPath: dir.path)
            .filter { $0.hasPrefix("LegacyDefaultsBackup") }
        XCTAssertEqual(files.count, 2)
        let extra = try XCTUnwrap(files.first { $0 != LegacyDefaultsBackup.fileName })
        let values = try XCTUnwrap(LegacyDefaultsBackup.readValues(at: dir.appendingPathComponent(extra)))
        XCTAssertEqual(values["lastURL-A"] as? String, "first")
        XCTAssertEqual(values["lastURL-B"] as? String, "second")
    }

    /// 备份写不出来（目录只读）时保留旧键，下次重试。
    func testBackupFailureKeepsLegacyKeys() throws {
        let dir = try makeTemporaryDirectory()
        let defaults = makeIsolatedDefaults()
        let bookmarks = makeBookmarkStore(in: dir.appendingPathComponent("bookmarks"), defaults: defaults)
        let readOnly = dir.appendingPathComponent("ro", isDirectory: true)
        try FileManager.default.createDirectory(at: readOnly, withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: readOnly.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: readOnly.path) }

        defaults.set("https://example.com/", forKey: "lastURL-S")
        XCTAssertNotNil(LegacyScreenKeys.migrate(
            screenID: "S", defaults: defaults, bookmarks: bookmarks, backupDirectory: readOnly))
        XCTAssertEqual(defaults.string(forKey: "lastURL-S"), "https://example.com/", "legacy key kept")
        XCTAssertNotNil(defaults.data(forKey: "screenConfig-S"), "new config still written")
    }

    /// 旧的每屏书签解析到移动后的新位置：迁移后的配置使用新位置，per-URL 书签存在新路径下。
    func testMovedFileUsesResolvedLocationAndStoresBookmarkThere() throws {
        let dir = try makeTemporaryDirectory()
        let defaults = makeIsolatedDefaults()
        let bookmarks = makeBookmarkStore(in: dir, defaults: defaults)
        let original = dir.appendingPathComponent("clip.mp4")
        try Data("not really a video".utf8).write(to: original)
        let bookmarkData = try original.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        let moved = dir.appendingPathComponent("moved", isDirectory: true).appendingPathComponent("clip.mp4")
        try FileManager.default.createDirectory(at: moved.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: original, to: moved)

        let sid = "SCREEN-MOVED"
        defaults.set(original.absoluteString, forKey: "lastURL-\(sid)")
        defaults.set("video", forKey: "lastType-\(sid)")
        defaults.set(bookmarkData, forKey: "bookmark-\(sid)")

        let config = try XCTUnwrap(LegacyScreenKeys.migrate(
            screenID: sid, defaults: defaults, bookmarks: bookmarks, backupDirectory: dir))
        bookmarks.flush()

        let migratedURL = try XCTUnwrap(config.lastContentURL)
        XCTAssertEqual(migratedURL.resolvingSymlinksInPath().path, moved.resolvingSymlinksInPath().path)
        XCTAssertEqual(config.lastType, .video)
        XCTAssertEqual(bookmarks.data(forPath: migratedURL.standardized.path), bookmarkData)
        XCTAssertNil(bookmarks.data(forPath: original.standardized.path), "no bookmark under the stale path")
    }

    /// 未移动的文件：书签以 lastURL 路径为键补建。
    func testUnmovedFileKeepsLastURL() throws {
        let dir = try makeTemporaryDirectory()
        let defaults = makeIsolatedDefaults()
        let bookmarks = makeBookmarkStore(in: dir, defaults: defaults)
        let file = dir.appendingPathComponent("still.png")
        try Data("png".utf8).write(to: file)
        let bookmarkData = try file.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
        defaults.set(file.absoluteString, forKey: "lastURL-S")
        defaults.set(bookmarkData, forKey: "bookmark-S")

        let config = try XCTUnwrap(LegacyScreenKeys.migrate(
            screenID: "S", defaults: defaults, bookmarks: bookmarks, backupDirectory: dir))
        bookmarks.flush()
        XCTAssertEqual(config.lastURL, file.absoluteString)
        XCTAssertEqual(bookmarks.data(forPath: file.standardized.path), bookmarkData)
    }

    /// 壁纸库 / 历史迁移：部分条目无法解码时原样导出原始数据，并在删除旧键前写入备份。
    @MainActor
    func testStoreMigrationExportsPartiallyUndecodableDataAndBacksUp() throws {
        let dir = try makeTemporaryDirectory()
        let defaults = makeIsolatedDefaults()
        let raw = Data(#"""
        [{"urlString":"file:///tmp/dv-tests/a.mp4","contentType":"video","played":true,"timestamp":0},
         {"notAnEntry":1}]
        """#.utf8)
        defaults.set(raw, forKey: LegacyStoreMigration.historyKey)

        XCTAssertTrue(LegacyStoreMigration.run(defaults: defaults, directory: dir))

        XCTAssertNil(defaults.object(forKey: LegacyStoreMigration.historyKey), "old key removed after success")
        XCTAssertEqual(
            try Data(contentsOf: dir.appendingPathComponent(LegacyStoreMigration.historyKey + ".legacy-partial")), raw,
            "raw blob exported as is when some entries could not be decoded")
        let backup = try XCTUnwrap(LegacyDefaultsBackup.readValues(at: dir.appendingPathComponent(LegacyDefaultsBackup.fileName)))
        XCTAssertEqual(backup[LegacyStoreMigration.historyKey] as? Data, raw)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("History.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("Library.json").path))
    }
}
