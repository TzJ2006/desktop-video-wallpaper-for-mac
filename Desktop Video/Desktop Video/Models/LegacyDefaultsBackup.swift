//
//  LegacyDefaultsBackup.swift
//  Desktop Video
//
//  旧版 UserDefaults 数据在迁移删除之前的一次性备份：
//  - 所有将被删除的旧键（`wallpaperHistory` / `wallpaperPlaylist` 及其 `.corrupt` 备份、
//    每屏扁平键 `bookmark-` / `lastURL-` / `volume-` 等，含书签数据）原样写入
//    `Application Support/<bundle id>/LegacyDefaultsBackup.plist`；
//  - 已有备份文件绝不覆盖：已有备份包含当前全部旧值时直接视为已备份，否则另写一个带时间戳的新文件；
//  - 无法完整解码的旧数据可经 `writeNewFile` 原样导出（同样从不覆盖）。
//  备份失败时调用方保留旧键不删除，下次启动重试。
//

import Foundation

enum LegacyDefaultsBackup {
  static let fileName = "LegacyDefaultsBackup.plist"

  /// 应用的 Application Support 目录（沙盒内为容器中的 `Application Support/<bundle id>`）
  static var appSupportDirectory: URL? {
    FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
      .appendingPathComponent(Bundle.main.bundleIdentifier ?? "DesktopVideo", isDirectory: true)
  }

  /// 迁移会删除的旧键：壁纸库 / 历史 / 播放列表（含旧版解码失败时的 `.corrupt` 备份）与每屏扁平键。
  static func legacyKeys(in defaults: UserDefaults) -> [String] {
    let storeKeys: Set<String> = [
      LegacyStoreMigration.historyKey, LegacyStoreMigration.playlistKey,
      LegacyStoreMigration.historyKey + ".corrupt", LegacyStoreMigration.playlistKey + ".corrupt",
    ]
    let screenPrefixes = LegacyScreenKeys.prefixes.map { $0 + "-" }
    return defaults.dictionaryRepresentation().keys.filter { key in
      storeKeys.contains(key) || screenPrefixes.contains { key.hasPrefix($0) }
    }.sorted()
  }

  /// 确保当前所有旧值都已备份（删除任何旧键之前调用）。没有旧键、已有备份包含全部当前旧值、
  /// 或成功写入新备份时返回 true；写入失败返回 false（调用方应保留旧键）。线程安全（只做文件 I/O）。
  @discardableResult
  static func ensureBackup(defaults: UserDefaults, directory: URL?) -> Bool {
    let keys = legacyKeys(in: defaults)
    guard !keys.isEmpty else { return true }
    var values: [String: Any] = [:]
    for key in keys {
      if let value = defaults.object(forKey: key) { values[key] = value }
    }
    guard let directory else {
      errorLog("legacy backup: no Application Support directory; old keys kept")
      return false
    }
    let primary = directory.appendingPathComponent(fileName)
    if let existing = readValues(at: primary) {
      let missing = values.filter { key, value in
        guard let saved = existing[key] as? NSObject, let current = value as? NSObject else { return true }
        return !saved.isEqual(current)
      }
      if missing.isEmpty {
        dlog("legacy backup: existing \(fileName) already holds all \(values.count) old value(s)")
        return true
      }
      dlog("legacy backup: \(missing.count) old value(s) not in existing backup; writing an additional file")
    }
    let plist: [String: Any] = ["createdAt": Date(), "values": values]
    let data: Data
    do {
      data = try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    } catch {
      errorLog("legacy backup: could not serialize old values: \(error.localizedDescription)")
      return false
    }
    guard let written = writeNewFile(data, preferredName: fileName, directory: directory) else { return false }
    dlog("legacy backup: wrote \(values.count) old value(s) to \(written.lastPathComponent)")
    return true
  }

  /// 读取备份文件中的旧值（文件不存在或无法解析时返回 nil）。
  static func readValues(at url: URL) -> [String: Any]? {
    guard let data = try? Data(contentsOf: url),
          let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    else { return nil }
    return plist["values"] as? [String: Any]
  }

  /// 在目录中写入一个新文件，从不覆盖已有文件：`preferredName` 已存在且内容相同时视为已写入；
  /// 内容不同则改用带时间戳（必要时再加序号）的新文件名。返回实际文件 URL，失败返回 nil。
  static func writeNewFile(_ data: Data, preferredName: String, directory: URL) -> URL? {
    let fm = FileManager.default
    do {
      try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      errorLog("legacy backup: could not create \(directory.lastPathComponent): \(error.localizedDescription)")
      return nil
    }
    let base = (preferredName as NSString).deletingPathExtension
    let ext = (preferredName as NSString).pathExtension
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.dateFormat = "yyyyMMdd-HHmmss"
    let stamp = formatter.string(from: Date())
    var candidates = [preferredName]
    for index in 0..<100 {
      let suffix = index == 0 ? stamp : "\(stamp)-\(index)"
      candidates.append(ext.isEmpty ? "\(base)-\(suffix)" : "\(base)-\(suffix).\(ext)")
    }
    for name in candidates {
      let url = directory.appendingPathComponent(name)
      if fm.fileExists(atPath: url.path) {
        if (try? Data(contentsOf: url)) == data { return url }
        continue
      }
      do {
        try data.write(to: url, options: .withoutOverwriting)
        return url
      } catch {
        // 并发情况下文件可能刚被创建：换下一个名字；其它错误直接失败
        if fm.fileExists(atPath: url.path) { continue }
        errorLog("legacy backup: write of \(name) failed: \(error.localizedDescription)")
        return nil
      }
    }
    errorLog("legacy backup: no free file name for \(preferredName)")
    return nil
  }
}
