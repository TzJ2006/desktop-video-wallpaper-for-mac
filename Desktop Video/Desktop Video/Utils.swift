//
//  Utils.swift
//  desktop video
//
//  Created by 汤子嘉 on 5/11/25.
//

import AppKit
import Foundation
import CoreGraphics
import OSLog
import WebKit

// MARK: - WKWebView JS 辅助
extension WKWebView {
  /// 网页壁纸统一使用的 User-Agent（集中定义，壁纸与预览共用，避免多处硬编码漂移）。
  /// 保留 Chrome 标识以维持 YouTube 等站点的现有兼容行为。
  static let dv_wallpaperUserAgent =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

  /// 设置音量 / 静音：优先交给注入到所有 frame 的控制脚本（会转发给子 frame，并作用于之后新建的媒体），
  /// 页面尚未注入时回退为主框架 querySelectorAll。
  static func jsSetVolume(_ vol: Double, muted: Bool) -> String {
    let v = String(format: "%.4f", min(max(vol.isFinite ? vol : 1, 0), 1))
    return "(function(v,m){if(window.__dvWP){window.__dvWP.setVolume(v,m);}"
      + "else{document.querySelectorAll('video,audio').forEach(function(e){e.volume=v;e.muted=m;});}})(\(v),\(muted))"
  }

  /// 切换浏览模式：浏览时显示滚动条，壁纸模式下隐藏（仅主框架）。
  static func jsSetBrowse(_ browsing: Bool) -> String {
    "if(window.__dvWP){window.__dvWP.setBrowse(\(browsing));}"
  }

  /// 网页壁纸控制脚本（`.atDocumentStart`，注入所有 frame）。初始音量 / 静音 / 浏览状态直接写入脚本，
  /// 因此导航后新文档、新建 iframe 都从正确状态开始：
  /// - 对之后才创建 / 开始播放的媒体（含 `new Audio()`）在 play 时套用音量；静音时强制静音，非静音时不擅自取消页面自身的静音。
  /// - `setVolume` 经 postMessage 逐层转发给子 frame（跨域 iframe 同样生效）。
  /// - 主框架在非浏览模式下隐藏滚动条。
  static func dv_controllerScriptSource(volume: Double, muted: Bool, browsing: Bool) -> String {
    let v = String(format: "%.4f", min(max(volume.isFinite ? volume : 1, 0), 1))
    return """
    (function(){
      if (window.__dvWP) return;
      var state = { vol: \(v), muted: \(muted) };
      var browsing = \(browsing);
      function applyTo(e, force) {
        try {
          e.volume = state.vol;
          if (state.muted) { e.muted = true; } else if (force) { e.muted = false; }
        } catch (_) {}
      }
      function applyAll() {
        try { document.querySelectorAll('video,audio').forEach(function(e){ applyTo(e, true); }); } catch (_) {}
      }
      function forward(msg) {
        var f = window.frames;
        for (var i = 0; i < f.length; i++) { try { f[i].postMessage(msg, '*'); } catch (_) {} }
      }
      function setVolume(v, m) {
        state.vol = Math.min(Math.max(Number(v) || 0, 0), 1);
        state.muted = !!m;
        applyAll();
        forward({ __dvWP: 'vol', v: state.vol, m: state.muted });
      }
      document.addEventListener('play', function(ev){
        if (ev.target instanceof HTMLMediaElement) applyTo(ev.target, false);
      }, true);
      try {
        var origPlay = HTMLMediaElement.prototype.play;
        HTMLMediaElement.prototype.play = function(){ applyTo(this, false); return origPlay.apply(this, arguments); };
      } catch (_) {}
      window.addEventListener('message', function(ev){
        var d = ev.data;
        if (d && d.__dvWP === 'vol' && window !== window.top && ev.source === window.parent) {
          setVolume(d.v, d.m);
        }
      });
      var styleEl = null;
      function ensureStyle() {
        if (window !== window.top) return;
        if (browsing) {
          if (styleEl) { styleEl.remove(); styleEl = null; }
          return;
        }
        if (styleEl && styleEl.isConnected) return;
        var root = document.head || document.documentElement;
        if (!root) return;
        styleEl = document.createElement('style');
        styleEl.textContent = 'html{scrollbar-width:none!important}'
          + '::-webkit-scrollbar{display:none!important;width:0!important;height:0!important}';
        root.appendChild(styleEl);
      }
      function setBrowse(b) { browsing = !!b; ensureStyle(); }
      ensureStyle();
      document.addEventListener('DOMContentLoaded', ensureStyle);
      try {
        Object.defineProperty(window, '__dvWP', { value: { setVolume: setVolume, setBrowse: setBrowse } });
      } catch (_) {}
    })();
    """
  }
  func dv_evaluateJS(_ script: String) {
    evaluateJavaScript(script) { _, error in
      if let error = error { errorLog("JS eval failed: \(error.localizedDescription)") }
    }
  }
}

// MARK: - NSScreen 帮助函数
extension NSScreen {

    /// 屏幕本地化名称（部署目标为 macOS 14，系统 API 始终可用）
    var dv_localizedName: String {
        localizedName
    }

    /// 是否为内建显示器（笔记本屏幕）：显示器标签页据此选用笔记本 / 外接显示器图标
    var dv_isBuiltin: Bool {
        dv_displayID.map { CGDisplayIsBuiltin($0) != 0 } ?? false
    }

    /// 唯一 displayID（CGDirectDisplayID）
    var dv_displayID: CGDirectDisplayID? {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID
    }

    /// 稳定的屏幕标识，优先使用 CGDisplay 的 UUID。
    /// 结果按 displayID 缓存（命中时校验厂商 / 型号 / 序列号，屏幕参数变化时整体失效），
    /// 避免每次查询都调用 CGDisplayCreateUUIDFromDisplayID。
    var dv_displayUUID: String {
        if let id = dv_displayID {
            return DisplayUUIDCache.shared.uuid(for: id)
        }
        // 无 displayID（极少见）：沿用旧的「名称-分辨率」回退，保持已存储的键可用
        let res = "\(Int(frame.width))x\(Int(frame.height))"
        return "\(dv_localizedName)-\(res)"
    }

    static func screen(forUUID uuid: String) -> NSScreen? {
        NSScreen.screens.first { $0.dv_displayUUID == uuid }
    }
}

/// displayID → 屏幕 UUID 的线程安全缓存。
/// 命中时用厂商 / 型号 / 序列号校验，防止 displayID 被另一台显示器复用时返回旧 UUID；
/// 收到屏幕参数变化通知时清空（与其它观察者的先后顺序无关，校验兜底）。
private final class DisplayUUIDCache: @unchecked Sendable {
    static let shared = DisplayUUIDCache()

    private struct Entry {
        let vendor: UInt32
        let model: UInt32
        let serial: UInt32
        let uuid: String
    }

    private let lock = NSLock()
    private var entries: [CGDirectDisplayID: Entry] = [:]

    private init() {
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: nil
        ) { [weak self] _ in
            self?.invalidate()
        }
    }

    /// 清空缓存（屏幕连接 / 断开 / 参数变化时）。
    func invalidate() {
        lock.lock()
        entries.removeAll()
        lock.unlock()
    }

    /// 返回 displayID 对应的稳定 UUID 字符串。
    func uuid(for id: CGDirectDisplayID) -> String {
        let vendor = CGDisplayVendorNumber(id)
        let model = CGDisplayModelNumber(id)
        let serial = CGDisplaySerialNumber(id)
        lock.lock()
        if let cached = entries[id], cached.vendor == vendor, cached.model == model, cached.serial == serial {
            lock.unlock()
            return cached.uuid
        }
        lock.unlock()

        let uuid: String
        if let uuidRef = CGDisplayCreateUUIDFromDisplayID(id) {
            uuid = CFUUIDCreateString(nil, uuidRef.takeRetainedValue()) as String
        } else {
            // UUID 不可用时以硬件信息作回退：同型号显示器靠序列号区分，无序列号时再附加 displayID
            uuid = serial != 0
                ? "display-\(vendor)-\(model)-\(serial)"
                : "display-\(vendor)-\(model)-id\(id)"
            dlog("dv_displayUUID: CGDisplayCreateUUIDFromDisplayID failed for \(id), fallback=\(uuid)")
        }
        lock.lock()
        entries[id] = Entry(vendor: vendor, model: model, serial: serial, uuid: uuid)
        lock.unlock()
        return uuid
    }
}

// MARK: - Security‑Scoped Bookmark 持久化
/// per-URL 安全作用域书签的文件存储：`Application Support/<bundle>/URLBookmarks.plist`。
/// 取代旧的「每个文件一个 `urlBookmark-<path>` UserDefaults 键」——文件夹一次可产生上千个键，
/// 既让 UserDefaults 膨胀，又在每次写入时广播 didChangeNotification。
/// - 内存字典 + 锁，任意线程可读写（画廊在后台任务中创建书签，缩略图在后台读取）。
/// - 写入在串行后台队列上防抖 1 秒落盘；退出前同步刷新。
/// - 首次加载时把旧的 UserDefaults 键迁移进来，落盘成功后才删除旧键。
final class URLBookmarkFileStore: @unchecked Sendable {
    static let shared = URLBookmarkFileStore()

    private let lock = NSLock()
    private var bookmarks: [String: Data] = [:]
    /// 最近写入的路径及时间：回收时跳过，避免删除「书签已建、条目尚未入库」的进行中导入
    private var recentWrites: [String: Date] = [:]
    private let recentWriteGrace: TimeInterval = 120
    private var loaded = false
    /// 书签文件无法解码（已移到 .corrupt）：本次运行跳过书签回收
    private var loadFailed = false
    /// 损坏文件未能移走：本次运行不再写入，避免覆盖原文件
    private var writesDisabled = false
    private var saveScheduled = false
    /// 所有文件读写都在此串行队列上执行，保证落盘顺序
    private let ioQueue = DispatchQueue(label: "com.desktopvideo.urlbookmarks", qos: .utility)
    /// 旧版 UserDefaults 中 per-URL 书签键的前缀（`urlBookmark-<path>`）
    private let legacyKeyPrefix = "urlBookmark-"
    private let saveDelay: TimeInterval = 1.0
    /// 书签文件路径（沙盒内为容器的 Application Support）；目录在写入时按需创建
    private let fileURL: URL?
    /// 旧版 per-URL 书签键所在的 UserDefaults（首次加载时迁移）
    private let defaults: UserDefaults

    /// 退出前的同步刷新由 AppDelegate.applicationWillTerminate 统一调用 flush()
    private convenience init() {
        self.init(
            fileURL: LegacyDefaultsBackup.appSupportDirectory?.appendingPathComponent("URLBookmarks.plist"),
            defaults: .standard)
    }

    /// 指定文件与 UserDefaults（单元测试指向临时目录与隔离套件，避免读写真实数据）。
    init(fileURL: URL?, defaults: UserDefaults) {
        self.fileURL = fileURL
        self.defaults = defaults
    }

    /// 在后台队列预先加载（启动早期调用，避免首次访问时在主线程读文件）。
    func preload() {
        ioQueue.async { [self] in
            lock.lock()
            ensureLoadedLocked()
            lock.unlock()
        }
    }

    /// 书签文件已安全加载（不存在或解码成功）。为 false 时回收会跳过，避免在损坏后基于空字典误删。
    var isLoadedSafely: Bool {
        lock.lock()
        defer { lock.unlock() }
        ensureLoadedLocked()
        return !loadFailed
    }

    /// 读取某路径的书签
    func data(forPath path: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        ensureLoadedLocked()
        return bookmarks[path]
    }

    /// 保存（nil 表示删除）某路径的书签；内容未变时不触发落盘。
    func set(_ data: Data?, forPath path: String) {
        lock.lock()
        ensureLoadedLocked()
        guard bookmarks[path] != data else {
            lock.unlock()
            return
        }
        bookmarks[path] = data
        if data != nil { recentWrites[path] = Date() }
        scheduleSaveLocked()
        lock.unlock()
    }

    /// 批量保存书签（文件夹导入用），只触发一次落盘。
    func setMany(_ items: [String: Data]) {
        guard !items.isEmpty else { return }
        lock.lock()
        ensureLoadedLocked()
        bookmarks.merge(items) { _, new in new }
        let now = Date()
        for path in items.keys { recentWrites[path] = now }
        scheduleSaveLocked()
        lock.unlock()
        dlog("url bookmarks: stored \(items.count) bookmarks in one batch")
    }

    /// 删除不在 `keep` 中的书签（最近写入的除外），返回删除数量。
    @discardableResult
    func removeAll(except keep: Set<String>) -> Int {
        lock.lock()
        ensureLoadedLocked()
        let cutoff = Date().addingTimeInterval(-recentWriteGrace)
        recentWrites = recentWrites.filter { $0.value > cutoff }
        let stale = bookmarks.keys.filter { !keep.contains($0) && recentWrites[$0] == nil }
        for path in stale { bookmarks.removeValue(forKey: path) }
        if !stale.isEmpty { scheduleSaveLocked() }
        lock.unlock()
        return stale.count
    }

    /// 同步把内存内容写入文件（应用退出时调用）。
    func flush() {
        ioQueue.sync { [self] in
            lock.lock()
            let pending = saveScheduled
            saveScheduled = false
            let snapshot = bookmarks
            lock.unlock()
            if pending { _ = write(snapshot) }
        }
    }

    // MARK: 内部（调用方需持有 lock）

    private func ensureLoadedLocked() {
        guard !loaded else { return }
        loaded = true
        if let url = fileURL, FileManager.default.fileExists(atPath: url.path),
           (try? Data(contentsOf: url)) == nil {
            // 文件存在但读不出来（I/O / 权限错误）：不能当作空文件，否则下一次保存会覆盖全部书签
            loadFailed = true
            writesDisabled = true
            errorLog("URLBookmarks.plist exists but could not be read; writes disabled for this run")
        } else if let url = fileURL, let data = try? Data(contentsOf: url) {
            if let dict = try? PropertyListDecoder().decode([String: Data].self, from: data) {
                bookmarks = dict
            } else {
                // 先把损坏文件移到「URLBookmarks.plist.corrupt」，之后的写入才不会覆盖可能可恢复的数据
                loadFailed = true
                let backup = url.appendingPathExtension("corrupt")
                let fm = FileManager.default
                try? fm.removeItem(at: backup)
                if (try? fm.moveItem(at: url, to: backup)) != nil {
                    errorLog("URLBookmarks.plist could not be decoded; moved to \(backup.lastPathComponent), starting empty")
                } else {
                    writesDisabled = true
                    errorLog("URLBookmarks.plist could not be decoded and could not be moved aside; writes disabled for this run")
                }
            }
        }
        // 迁移旧版 UserDefaults 中的 urlBookmark-<path> 键
        let legacy = defaults.dictionaryRepresentation().filter { $0.key.hasPrefix(legacyKeyPrefix) }
        guard !legacy.isEmpty else { return }
        for (key, value) in legacy {
            guard let data = value as? Data else { continue }
            let path = String(key.dropFirst(legacyKeyPrefix.count))
            if bookmarks[path] == nil { bookmarks[path] = data }
        }
        if write(bookmarks) {
            for key in legacy.keys { defaults.removeObject(forKey: key) }
            dlog("url bookmarks: migrated \(legacy.count) keys from UserDefaults")
        } else {
            errorLog("url bookmarks: migration write failed; legacy UserDefaults keys kept")
        }
    }

    private func scheduleSaveLocked() {
        guard !saveScheduled else { return }
        saveScheduled = true
        ioQueue.asyncAfter(deadline: .now() + saveDelay) { [self] in
            lock.lock()
            guard saveScheduled else {
                lock.unlock()
                return
            }
            saveScheduled = false
            let snapshot = bookmarks
            lock.unlock()
            _ = write(snapshot)
        }
    }

    /// 以二进制 plist 原子写入；成功返回 true。
    private func write(_ snapshot: [String: Data]) -> Bool {
        guard let url = fileURL, !writesDisabled else { return false }
        do {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(snapshot).write(to: url, options: .atomic)
            return true
        } catch {
            errorLog("url bookmarks: write failed: \(error.localizedDescription)")
            return false
        }
    }
}

// MARK: - 日志辅助函数
/// 日志级别定义
enum DVLogLevel: String {
    case debug = "DEBUG"
    case info  = "INFO"
    case warn  = "WARN"
    case error = "ERROR"
}

/// 统一日志记录器
private let dvLogger = Logger(subsystem: "com.desktopvideo.wallpaper", category: "general")

/// 调试日志：消息为 @autoclosure，Release 构建中 debug / info 级别完全不求值、不写文件；
/// warn / error 级别在 Release 中仍写入日志文件。
@inline(__always)
func dlog(_ message: @autoclosure () -> String,
          level: DVLogLevel = .debug,
          function: String = #function) {
    #if DEBUG
    let text = message()
    // 1) 使用统一日志系统输出到控制台
    switch level {
    case .debug:
        dvLogger.debug("\(function): \(text)")
    case .info:
        dvLogger.info("\(function): \(text)")
    case .warn:
        dvLogger.warning("\(function): \(text)")
    case .error:
        dvLogger.error("\(function): \(text)")
    }
    // 2) 委托给 LogFile 单例写入文件
    LogFile.shared.write(level: level.rawValue, "\(function): \(text)")
    #else
    if level == .warn || level == .error {
        LogFile.shared.write(level: level.rawValue, "\(function): \(message())")
    }
    #endif
}

/// 错误日志辅助，会写入 ~/Library/Logs/desktop-video.log（所有构建）
/// 通过 LogFile.shared 统一写入，避免并发 FileHandle 写入丢失日志
func errorLog(_ message: String, function: String = #function) {
#if DEBUG
    print("[ERROR] \(function): \(message)")
#endif
    LogFile.shared.write(level: DVLogLevel.error.rawValue, "\(function): \(message)")
}

/// 日志文件写入器：所有文件操作（打开、写入、轮转）都在串行后台队列上执行，不占用主线程。
/// 文件超过 `maxBytes` 时轮转为 `desktop-video.log.1`（只保留一个旧文件）。
final class LogFile: @unchecked Sendable {
    static let shared = LogFile()

    /// 单个日志文件的大小上限（1 MB）
    private static let maxBytes: UInt64 = 1_048_576

    private let queue = DispatchQueue(label: "com.desktopvideo.logfile", qos: .utility)
    private let logURL: URL
    // 以下状态只在 queue 上访问
    private var fileHandle: FileHandle?
    private var currentSize: UInt64 = 0
    private var didOpen = false
    private let timestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        return formatter
    }()

    private init() {
        // 日志文件的绝对路径：~/Library/Logs/desktop-video.log（沙盒内位于容器中）
        logURL = FileManager.default
            .homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs")
            .appendingPathComponent("desktop-video.log")
    }

    /// 追加一行日志；时间戳在调用时取得，格式化与写入在后台队列完成。
    func write(level: String, _ message: String) {
        let date = Date()
        queue.async { [self] in
            openIfNeeded()
            let line = "[\(timestampFormatter.string(from: date))][\(level)] \(message)\n"
            append(Data(line.utf8))
        }
    }

    /// 同步等待队列中所有待写日志落盘（应用退出前调用，避免最后几行 errorLog 丢失）。
    static func flush() {
        shared.queue.sync { try? shared.fileHandle?.synchronize() }
    }

    // MARK: 内部（仅在 queue 上调用）

    private func openIfNeeded() {
        guard !didOpen else { return }
        didOpen = true
        let fm = FileManager.default
        // 确保 Logs 目录存在
        try? fm.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let size = (try? fm.attributesOfItem(atPath: logURL.path)[.size] as? NSNumber)?.uint64Value ?? 0
        if size > Self.maxBytes {
            rotate()
        } else {
            openHandle()
        }
    }

    private func openHandle() {
        let fm = FileManager.default
        if !fm.fileExists(atPath: logURL.path) {
            fm.createFile(atPath: logURL.path, contents: nil)
        }
        fileHandle = try? FileHandle(forWritingTo: logURL)
        currentSize = (try? fileHandle?.seekToEnd()) ?? 0
    }

    /// 关闭当前文件，改名为 .log.1（覆盖更旧的一份），再新建空文件继续写入。
    private func rotate() {
        try? fileHandle?.close()
        fileHandle = nil
        let fm = FileManager.default
        let oldURL = logURL.appendingPathExtension("1")
        try? fm.removeItem(at: oldURL)
        try? fm.moveItem(at: logURL, to: oldURL)
        openHandle()
    }

    private func append(_ data: Data) {
        guard let handle = fileHandle else { return }
        do {
            // 新 API 以 Swift 错误报告 I/O 失败（如磁盘已满），不会抛出 ObjC 异常导致崩溃
            try handle.write(contentsOf: data)
            currentSize += UInt64(data.count)
        } catch {
            return
        }
        if currentSize > Self.maxBytes { rotate() }
    }

    deinit {
        try? fileHandle?.close()
    }
}

extension NSObject {
    /// 断言当前线程为主线程，避免在后台释放 UI 对象
    func assertMainThread(_ msg: String = "") {
        precondition(Thread.isMainThread, msg.isEmpty ? "UI must be on main thread" : msg)
    }
}
