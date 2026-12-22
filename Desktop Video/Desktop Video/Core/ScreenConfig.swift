//
//  ScreenConfig.swift
//  Desktop Video
//
//  每块屏幕唯一的持久化值：上次内容（URL + 类型）、缩放模式与音量，
//  以一个 Codable 值存放在 UserDefaults 的单个键 `screenConfig-<屏幕 UUID>` 下。
//  取代旧版分散的扁平键（bookmark / lastURL / lastType / volume / scaleCustom / scaleFill /
//  zoomPercent / stretch / savedAt），首次读取时一次性迁移；删除旧键前先写入一次性备份（LegacyDefaultsBackup）。
//  文件访问权限只保存在 per-URL 书签（URLBookmarkFileStore）中，不再保存每屏副本。
//

import Foundation

/// 某屏保存的壁纸配置。
struct ScreenConfig: Codable, Equatable {
  /// 上次内容的类型
  enum ContentKind: String, Codable {
    case video
    case image
    case web
    case unknown
  }

  /// 上次内容的 URL（`absoluteString`）
  var lastURL: String?
  /// 上次内容的类型
  var lastType: ContentKind?
  /// 缩放模式；nil 表示从未保存过（按旧语义默认「填充」）
  var scale: WallpaperScaleMode?
  /// 该屏保存的音量（不受全局静音影响）
  var volume: Float?
  /// 该屏视频播放倍速（nil = 默认 1.0x）
  var playbackRate: Float?
  /// 最近一次使用的自定义百分比（切到适应 / 填充后仍保留，供 UI 恢复滑块位置）
  var lastCustomPercent: Double?
  /// 用户在连播开启时清除了该屏壁纸：重启后连播不再自动为它填充内容，
  /// 直到用户为它设置内容、按「下一个」或关闭连播。旧配置没有此字段（nil = 否）。
  var clearedByUser: Bool?

  // MARK: 每屏播放设置（nil = 继承 AppState 中旧的全局值，见 ScreenSettingsStore）

  /// 播放模式（`AppState.PlaybackMode` 的原始值）
  var playbackMode: Int?
  /// 是否开启自动连播
  var slideshowEnabled: Bool?
  /// 连播顺序：true = 随机
  var slideshowRandom: Bool?
  /// 播到队列末尾后是否循环
  var slideshowLoop: Bool?
  /// 图片停留时长（秒）
  var slideshowImageInterval: Double?
  /// 跟随的屏幕 UUID（该屏接入时本屏镜像其内容与设置）
  var followsScreenID: String?

  /// 上次内容的 URL（解析后）。
  var lastContentURL: URL? { lastURL.flatMap { URL(string: $0) } }

  /// 该屏是否处于「被用户清除、连播跳过」状态（有内容时不成立）。
  var isClearedByUser: Bool { clearedByUser == true && lastURL == nil }

  /// 是否保存了任何每屏播放设置（清除壁纸时这些字段必须保留）。
  var hasPlaybackSettings: Bool {
    playbackMode != nil || slideshowEnabled != nil || slideshowRandom != nil || slideshowLoop != nil
      || slideshowImageInterval != nil || followsScreenID != nil
  }

  /// 只保留每屏播放设置的副本（内容、缩放、音量与清除标记都去掉）。
  var playbackSettingsOnly: ScreenConfig {
    var config = ScreenConfig()
    config.playbackMode = playbackMode
    config.slideshowEnabled = slideshowEnabled
    config.slideshowRandom = slideshowRandom
    config.slideshowLoop = slideshowLoop
    config.slideshowImageInterval = slideshowImageInterval
    config.followsScreenID = followsScreenID
    return config
  }

  /// 用户清除壁纸后的配置：不保留内容、缩放与音量（与清除前「删除整份配置」一致），只记下清除标记，
  /// 并保留 `previous` 中的每屏播放设置（模式 / 连播 / 跟随不随壁纸清除）。
  static func clearedByUser(preserving previous: ScreenConfig?) -> ScreenConfig {
    var config = previous?.playbackSettingsOnly ?? ScreenConfig()
    config.clearedByUser = true
    return config
  }

  /// 清除壁纸（删除配置）后应保留的配置：有每屏播放设置时只保留这些设置，否则为 nil（整份删除）。
  static func afterRemoval(of previous: ScreenConfig?) -> ScreenConfig? {
    guard let previous, previous.hasPlaybackSettings else { return nil }
    return previous.playbackSettingsOnly
  }

  /// 记录新内容（设置内容即取消「已清除」标记）。
  mutating func setContent(url: URL, kind: ContentKind) {
    lastURL = url.absoluteString
    lastType = kind
    clearedByUser = nil
  }

  /// 合并一次内容保存：`url` 非 nil（书签已建好或非文件内容）时写入内容并取消「已清除」；
  /// 缩放 / 音量只在提供时写入。连播的延迟保存只传内容字段，写入时刻的最新缩放 / 音量保持不变。
  mutating func mergeSave(url: URL?, kind: ContentKind, scale: WallpaperScaleMode?, volume: Float?) {
    if let scale { setScale(scale) }
    if let volume { self.volume = volume }
    if let url { setContent(url: url, kind: kind) }
  }

  /// 记录缩放；自定义百分比同时记为「最近使用的百分比」。
  mutating func setScale(_ mode: WallpaperScaleMode) {
    scale = mode
    if case .custom(let percent) = mode { lastCustomPercent = WallpaperScaleMode.clamp(percent) }
  }
}

/// `ScreenConfig` 的读写入口（线程安全：内存缓存 + 锁，底层为 UserDefaults）。
enum ScreenConfigStore {
  private static let keyPrefix = "screenConfig-"
  private static let lock = NSLock()
  /// 已加载的配置缓存；值为 nil 表示「已确认没有配置」
  nonisolated(unsafe) private static var cache: [String: ScreenConfig?] = [:]

  private static func key(_ sid: String) -> String { keyPrefix + sid }

  /// 读取某屏配置；没有新格式配置但存在旧扁平键时先迁移。
  static func load(_ sid: String) -> ScreenConfig? {
    lock.lock()
    if let cached = cache[sid] {
      lock.unlock()
      return cached
    }
    lock.unlock()
    let config = decode(sid) ?? LegacyScreenKeys.migrate(screenID: sid)
    lock.lock()
    cache[sid] = .some(config)
    lock.unlock()
    return config
  }

  /// 写入某屏配置。
  static func save(_ config: ScreenConfig, for sid: String) {
    lock.lock()
    cache[sid] = .some(config)
    lock.unlock()
    do {
      let data = try JSONEncoder().encode(config)
      UserDefaults.standard.set(data, forKey: key(sid))
    } catch {
      errorLog("ScreenConfigStore: failed to encode config for \(sid): \(error.localizedDescription)")
    }
  }

  /// 读取 → 修改 → 写回（没有配置时从空配置开始）。
  static func update(_ sid: String, _ body: (inout ScreenConfig) -> Void) {
    var config = load(sid) ?? ScreenConfig()
    body(&config)
    save(config, for: sid)
  }

  /// 删除某屏配置（清除壁纸时调用），同时清理可能残留的旧扁平键（迁移时已备份）。
  /// 每屏播放设置（模式 / 连播 / 跟随）不随壁纸清除：有这些设置时只保留它们。
  static func remove(_ sid: String) {
    if let kept = ScreenConfig.afterRemoval(of: load(sid)) {
      save(kept, for: sid)
    } else {
      lock.lock()
      cache[sid] = .some(nil)
      lock.unlock()
      UserDefaults.standard.removeObject(forKey: key(sid))
    }
    if LegacyDefaultsBackup.ensureBackup(defaults: .standard, directory: LegacyDefaultsBackup.appSupportDirectory) {
      LegacyScreenKeys.removeAll(screenID: sid)
    }
  }

  /// 设置 / 取消某屏的「被用户清除」标记（连播据此跨启动跳过该屏）。设置时该屏不应有内容。
  static func setClearedByUser(_ cleared: Bool, for sid: String) {
    if cleared {
      save(.clearedByUser(preserving: load(sid)), for: sid)
      return
    }
    guard let config = load(sid), config.clearedByUser != nil else { return }
    var updated = config
    updated.clearedByUser = nil
    save(updated, for: sid)
  }

  /// 所有带「被用户清除」标记的屏幕（含已断开的）。
  static func clearedScreenIDs() -> Set<String> {
    Set(all().filter { $0.value.isClearedByUser }.keys)
  }

  /// 所有屏幕（含已断开的）保存的上次内容对应的标准化路径；用于 per-URL 书签回收时保留仍在使用的书签。
  static func allLastURLPaths() -> Set<String> {
    migrateAllLegacyScreens()
    var paths = Set<String>()
    for config in all().values {
      if let url = config.lastContentURL, url.isFileURL {
        paths.insert(url.standardized.path)
      }
    }
    return paths
  }

  /// 所有屏幕（含已断开的）保存的配置。
  static func all() -> [String: ScreenConfig] {
    var result: [String: ScreenConfig] = [:]
    for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(keyPrefix) {
      let sid = String(key.dropFirst(keyPrefix.count))
      if let config = load(sid) { result[sid] = config }
    }
    return result
  }

  /// 是否有任一屏幕保存过网页壁纸（启动时决定是否清理 WebKit 缓存）。
  static func hasPersistedWebWallpaper() -> Bool {
    migrateAllLegacyScreens()
    return all().values.contains { $0.lastType == .web }
  }

  /// 迁移所有仍留有旧扁平键的屏幕（含已断开的屏幕），可重复调用。
  static func migrateAllLegacyScreens() {
    for sid in LegacyScreenKeys.screenIDsWithLegacyKeys() {
      _ = load(sid)
    }
  }

  private static func decode(_ sid: String) -> ScreenConfig? {
    guard let data = UserDefaults.standard.data(forKey: key(sid)) else { return nil }
    do {
      return try JSONDecoder().decode(ScreenConfig.self, from: data)
    } catch {
      errorLog("ScreenConfigStore: failed to decode config for \(sid): \(error.localizedDescription)")
      return nil
    }
  }
}

// MARK: - 旧扁平键迁移

/// 旧版每屏扁平键（`<prefix>-<屏幕 UUID>`）的一次性迁移。
enum LegacyScreenKeys {
  static let prefixes = [
    "bookmark", "lastURL", "lastType", "volume", "scaleCustom", "scaleFill", "zoomPercent", "stretch", "savedAt",
  ]

  private static func key(_ prefix: String, _ sid: String) -> String { "\(prefix)-\(sid)" }

  /// UserDefaults 中仍有旧键的屏幕 UUID。
  static func screenIDsWithLegacyKeys() -> Set<String> {
    var ids = Set<String>()
    for key in UserDefaults.standard.dictionaryRepresentation().keys {
      for prefix in prefixes where key.hasPrefix(prefix + "-") {
        ids.insert(String(key.dropFirst(prefix.count + 1)))
      }
    }
    return ids
  }

  static func removeAll(screenID sid: String, defaults: UserDefaults = .standard) {
    for prefix in prefixes { defaults.removeObject(forKey: key(prefix, sid)) }
  }

  /// 把某屏旧键迁移为 `ScreenConfig` 并写入；所有旧值写入一次性备份后才删除旧键。没有任何旧键时返回 nil。
  /// - 缩放保持旧语义：`scaleFill`=true → 填充；有 `scaleCustom` → 自定义 / 适应；只有旧 `stretch` → 适应；
  ///   都没有 → nil（读取时默认填充）。
  /// - 旧的每屏书签解析到与 `lastURL` 不同的路径（文件已被移动）时，采用书签解析出的新位置。
  /// - 确保迁移出的文件 URL 有 per-URL 书签：没有时用旧的每屏书签数据补建（数据原样复制，不需要文件访问权）。
  /// - Parameters: `defaults` / `bookmarks` / `backupDirectory` 仅供单元测试传入隔离的套件、书签存储与临时目录。
  static func migrate(
    screenID sid: String, defaults: UserDefaults = .standard, bookmarks: URLBookmarkFileStore = .shared,
    backupDirectory: URL? = LegacyDefaultsBackup.appSupportDirectory
  ) -> ScreenConfig? {
    let hasAny = prefixes.contains { defaults.object(forKey: key($0, sid)) != nil }
    guard hasAny else { return nil }

    var config = ScreenConfig()
    config.scale = legacyScale(sid, defaults: defaults)
    config.lastCustomPercent = (defaults.object(forKey: key("zoomPercent", sid)) as? NSNumber)?.doubleValue
    config.volume = (defaults.object(forKey: key("volume", sid)) as? NSNumber)?.floatValue
    var lastURL = defaults.string(forKey: key("lastURL", sid)).flatMap { URL(string: $0) }
    let lastType = defaults.string(forKey: key("lastType", sid))
    let bookmarkData = defaults.data(forKey: key("bookmark", sid))

    // 旧的每屏书签：解析出其指向的文件（不启动访问、不弹 UI、不挂载卷）
    var bookmarkURL: URL?
    if let bookmarkData {
      var stale = false
      bookmarkURL = (try? URL(
        resolvingBookmarkData: bookmarkData, options: [.withSecurityScope, .withoutUI, .withoutMounting],
        relativeTo: nil, bookmarkDataIsStale: &stale))
        ?? (try? URL(
          resolvingBookmarkData: bookmarkData, options: [.withoutUI, .withoutMounting],
          relativeTo: nil, bookmarkDataIsStale: &stale))
    }
    if lastURL == nil {
      lastURL = bookmarkURL
    } else if let saved = lastURL, saved.isFileURL, let moved = bookmarkURL, moved.isFileURL,
              !sameFilePath(moved, saved) {
      // 文件已被移动：书签跟踪到了新位置，旧路径已无效
      dlog("legacy screen \(sid): bookmark resolves to moved file \(moved.lastPathComponent); using the new location")
      lastURL = moved
    }
    config.lastURL = lastURL?.absoluteString
    if let lastType, let kind = ScreenConfig.ContentKind(rawValue: lastType) {
      config.lastType = kind
    } else if let lastURL {
      config.lastType = !lastURL.isFileURL ? .web
        : MediaAccess.isVideo(lastURL) ? .video : MediaAccess.isImage(lastURL) ? .image : .unknown
    }

    // 补建 per-URL 书签：每屏书签指向同一文件（含上面改用的移动后位置，或已无法解析，如外置卷未挂载）时，
    // 以 lastURL 路径为键复制
    if let lastURL, lastURL.isFileURL, let bookmarkData {
      let path = lastURL.standardized.path
      let pointsToSameFile = bookmarkURL.map { sameFilePath($0, lastURL) } ?? true
      if bookmarks.data(forPath: path) == nil && pointsToSameFile {
        bookmarks.set(bookmarkData, forPath: path)
        dlog("migrated per-screen bookmark of \(sid) to per-URL bookmark for \(lastURL.lastPathComponent)")
      }
    }

    // 先写新值，再备份旧值，最后才删旧键：中途退出或备份失败都不会丢数据
    guard let data = try? JSONEncoder().encode(config) else {
      errorLog("LegacyScreenKeys: failed to encode migrated config for \(sid); keeping legacy keys")
      return config
    }
    defaults.set(data, forKey: "screenConfig-\(sid)")
    if LegacyDefaultsBackup.ensureBackup(defaults: defaults, directory: backupDirectory) {
      // 上面复制的书签是防抖写入的：删旧键前先落盘，此刻崩溃也不会丢访问权限
      bookmarks.flush()
      removeAll(screenID: sid, defaults: defaults)
      dlog("migrated legacy screen keys for \(sid): url=\(lastURL?.lastPathComponent ?? "nil") type=\(config.lastType?.rawValue ?? "nil") scale=\(String(describing: config.scale))")
    } else {
      errorLog("LegacyScreenKeys: backup of old values failed for \(sid); legacy keys kept")
    }
    return config
  }

  /// 两个文件 URL 是否为同一路径（标准化并解析符号链接，如 /var 与 /private/var）。
  private static func sameFilePath(_ a: URL, _ b: URL) -> Bool {
    a.standardizedFileURL.resolvingSymlinksInPath().path == b.standardizedFileURL.resolvingSymlinksInPath().path
  }

  /// 旧版缩放键 → 缩放模式（保持既有语义）。
  /// `defaults` 仅供单元测试传入隔离的 UserDefaults 套件。
  static func legacyScale(_ sid: String, defaults: UserDefaults = .standard) -> WallpaperScaleMode? {
    if (defaults.object(forKey: key("scaleFill", sid)) as? Bool) == true { return .fill }
    guard let isCustom = defaults.object(forKey: key("scaleCustom", sid)) as? Bool else {
      return defaults.object(forKey: key("stretch", sid)) != nil ? .fitToScreen : nil
    }
    guard isCustom else { return .fitToScreen }
    let raw = (defaults.object(forKey: key("zoomPercent", sid)) as? NSNumber)?.doubleValue
      ?? WallpaperScaleMode.defaultPercent
    return .custom(percent: WallpaperScaleMode.clamp(raw))
  }
}
