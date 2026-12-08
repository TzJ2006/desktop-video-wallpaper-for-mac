import Foundation

/// 单个 Codable 值的 JSON 文件持久化：`Application Support/<bundle id>/<name>`。
/// - 只在 `load()` 时读一次文件；之后由所属存储持有内存副本。
/// - `scheduleSave` 防抖（主线程合并多次修改），编码与原子写入在串行后台队列执行；
/// - `flush()` 同步写入尚未落盘的修改（应用退出时调用），并等待进行中的后台写入完成；
/// - 文件无法解码时，先把原文件移到「<name>.corrupt」再允许任何写入；移走失败则本次运行禁止写入，
///   保证损坏但可能可手工恢复的数据不会被空数据覆盖。
/// 所有公开方法都在主线程调用（所属存储为 @MainActor）。
/// `T` 要求 `Sendable`：防抖到期时在主线程取得的快照值会交给后台队列编码，跨线程传递必须安全。
@MainActor
final class FileBackedStore<T: Codable & Sendable> {
    /// 加载结果
    enum LoadResult {
        /// 文件不存在（首次运行 / 尚未迁移）
        case missing
        /// 解码成功
        case loaded(T)
        /// 文件存在但无法读取或解码（已尝试移到 .corrupt）
        case corrupt
    }

    /// 存储所在目录（沙盒内为容器的 Application Support/<bundle id>），与 URLBookmarks.plist 同目录
    nonisolated static var directory: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "DesktopVideo", isDirectory: true)
    }

    let name: String
    let fileURL: URL?

    /// 本次运行中文件是否已安全加载（不存在或解码成功）。为 false 时调用方应跳过依赖完整数据的清理（如书签回收）。
    private(set) var isLoadedSafely = true
    /// 损坏文件未能移走：本次运行不再写入，避免覆盖原数据
    private var writesDisabled = false

    private var pendingSave: DispatchWorkItem?
    /// 防抖期结束时取快照的闭包（由最近一次 scheduleSave 提供）
    private var pendingSnapshot: (() -> T)?
    private let saveDelay: TimeInterval
    private let ioQueue: DispatchQueue

    convenience init(name: String, saveDelay: TimeInterval = 1.0) {
        self.init(name: name, directory: Self.directory, saveDelay: saveDelay)
    }

    /// 指定存储目录（单元测试指向临时目录，避免读写真实数据）。
    init(name: String, directory: URL?, saveDelay: TimeInterval = 1.0) {
        self.name = name
        self.saveDelay = saveDelay
        self.fileURL = directory?.appendingPathComponent(name)
        self.ioQueue = DispatchQueue(label: "com.desktopvideo.store.\(name)", qos: .utility)
    }

    /// 文件当前是否存在（迁移判断用）
    var fileExists: Bool {
        guard let fileURL else { return false }
        return FileManager.default.fileExists(atPath: fileURL.path)
    }

    /// 读取并解码文件。损坏时把原文件移到「<name>.corrupt」（已有同名备份则替换为最新的一份）。
    func load() -> LoadResult {
        guard let fileURL else { return .missing }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            // 上次运行把损坏文件移到了「.corrupt」：数据可能还能手动恢复，继续视为未安全加载，
            // 不让书签清理删掉其中条目的访问权限
            if FileManager.default.fileExists(atPath: fileURL.appendingPathExtension("corrupt").path) {
                isLoadedSafely = false
            }
            return .missing
        }
        do {
            let data = try Data(contentsOf: fileURL)
            return .loaded(try JSONDecoder().decode(T.self, from: data))
        } catch {
            isLoadedSafely = false
            moveCorruptFileAside(fileURL, error: error)
            return .corrupt
        }
    }

    /// 防抖保存：`snapshot` 在防抖到期时于主线程求值（取最新内存状态），随后在后台队列编码并原子写入。
    func scheduleSave(_ snapshot: @escaping () -> T) {
        guard !writesDisabled else { return }
        pendingSnapshot = snapshot
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.writePending(synchronously: false) }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + saveDelay, execute: work)
    }

    /// 立即同步写入尚未落盘的修改；没有待写入时等待进行中的后台写入完成。
    func flush() {
        if let work = pendingSave, !work.isCancelled {
            work.cancel()
            writePending(synchronously: true)
            dlog("\(name) flushed pending save")
        } else {
            ioQueue.sync {}
        }
    }

    /// 同步写入给定值（迁移用），返回是否成功。会取消待执行的防抖写入以免旧快照覆盖。
    @discardableResult
    func writeNow(_ value: T) -> Bool {
        guard !writesDisabled else { return false }
        pendingSave?.cancel()
        pendingSave = nil
        pendingSnapshot = nil
        guard let data = encode(value) else { return false }
        return ioQueue.sync { Self.write(data, to: fileURL, name: name) }
    }

    // MARK: - 内部

    private func writePending(synchronously: Bool) {
        pendingSave = nil
        guard let snapshot = pendingSnapshot else { return }
        pendingSnapshot = nil
        let value = snapshot()
        let url = fileURL
        let name = name
        // 编码也放到后台：上千条记录的编码不应占用主线程。
        // 闭包只捕获 Sendable 的值（快照值、URL、名称），显式标为 @Sendable 交给后台队列
        let job: @Sendable () -> Void = {
            guard let data = try? JSONEncoder().encode(value) else {
                errorLog("\(name): encode failed")
                return
            }
            _ = Self.write(data, to: url, name: name)
        }
        if synchronously { ioQueue.sync(execute: job) } else { ioQueue.async(execute: job) }
    }

    private func encode(_ value: T) -> Data? {
        do {
            return try JSONEncoder().encode(value)
        } catch {
            errorLog("\(name): encode failed: \(error.localizedDescription)")
            return nil
        }
    }

    /// 原子写入（目录按需创建）。可在后台队列调用。
    nonisolated private static func write(_ data: Data, to url: URL?, name: String) -> Bool {
        guard let url else { return false }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
            return true
        } catch {
            errorLog("\(name): write failed: \(error.localizedDescription)")
            return false
        }
    }

    /// 把无法解码的文件移到「<name>.corrupt」；失败则禁止本次运行的写入。
    private func moveCorruptFileAside(_ url: URL, error: Error) {
        let backup = url.appendingPathExtension("corrupt")
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: backup.path) { try fm.removeItem(at: backup) }
            try fm.moveItem(at: url, to: backup)
            errorLog("\(name) could not be decoded (\(error.localizedDescription)); moved to \(backup.lastPathComponent)")
        } catch let moveError {
            writesDisabled = true
            errorLog("\(name) could not be decoded and could not be moved aside (\(moveError.localizedDescription)); writes disabled for this run")
        }
    }
}
