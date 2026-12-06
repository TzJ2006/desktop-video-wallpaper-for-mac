import AppKit
import AVFoundation
import ImageIO
import CryptoKit

enum ThumbnailGenerator {
    /// 统一的缩略图解码 / 缓存尺寸（点）。历史行（64×48）、画廊磁贴（132×84）、大预览（240×150）
    /// 共用同一张缩略图，显示时各自用 .resizable() 缩放，避免同一文件因显示尺寸不同被重复解码与缓存。
    /// 取各界面最大需求（大预览 240×150 @2x = 480×300）为上限，缩小显示画质足够。
    static let canonicalSize = NSSize(width: 480, height: 300)

    /// 生成缩略图，并在书签作用域有效期间顺带读取源文件的修改时间（秒，读不到为 nil）。
    /// 修改时间随缩略图一起写入缓存，供之后校验文件是否被原地替换。
    static func generate(for url: URL, isVideo: Bool) async -> (image: NSImage?, mtime: Int?) {
        if isVideo {
            return await generateVideoThumbnail(url: url)
        } else {
            return generateImageThumbnail(url: url)
        }
    }

    /// 尝试激活 per-URL 安全作用域书签，返回 (可用URL, 需要释放的URL?)。
    /// 与 `MediaAccess.isAccessible` 保持一致的双分支解析：先按安全作用域解析并 startAccessing；
    /// 失败时回退到非安全作用域解析（仅兼容旧版本存下的非作用域书签数据，新版本不再创建这类书签）。
    /// 两者都失败才退回原始 URL。书签过期（stale）且已能访问时，重新创建并存回同一键。
    private static func activateBookmark(for url: URL) -> (URL, URL?) {
        guard url.isFileURL else { return (url, nil) }
        let path = url.standardized.path
        guard let bookmarkData: Data = URLBookmarkFileStore.shared.data(forPath: path) else {
            dlog("thumbnail: no urlBookmark for \(url.lastPathComponent), reading url directly")
            return (url, nil)
        }
        var stale = false
        // 安全作用域书签：解析后需 startAccessing 才能在沙盒内读取，成功则返回需释放的 URL
        if let resolved = try? URL(
            resolvingBookmarkData: bookmarkData,
            options: [.withSecurityScope, .withoutUI],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) {
            if resolved.startAccessingSecurityScopedResource() {
                if stale { MediaAccess.refreshStaleURLBookmark(resolved: resolved, forPath: path) }
                return (resolved, resolved)
            }
            dlog("thumbnail: startAccessingSecurityScopedResource failed for \(resolved.lastPathComponent)")
        }
        // 回退：旧版非安全作用域书签（同沙盒权限内仍可复用）
        if let resolved = try? URL(
            resolvingBookmarkData: bookmarkData,
            options: [.withoutUI],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) {
            return (resolved, nil)
        }
        dlog("thumbnail: failed to resolve urlBookmark for \(url.lastPathComponent), reading url directly")
        return (url, nil)
    }

    private static func generateVideoThumbnail(url: URL) async -> (image: NSImage?, mtime: Int?) {
        let (accessURL, scopedURL) = activateBookmark(for: url)
        defer { scopedURL?.stopAccessingSecurityScopedResource() }
        // 作用域有效时读取修改时间（解码前读，确保与本次渲染的内容对应）
        let mtime = statModificationTime(accessURL)

        let asset = AVAsset(url: accessURL)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        // 统一解码到 canonicalSize（已是 Retina 像素上限），各界面共用并在显示时缩放
        generator.maximumSize = CGSize(width: canonicalSize.width, height: canonicalSize.height)

        let time = CMTime(seconds: 1, preferredTimescale: 600)
        do {
            let cgImage = try await generator.image(at: time).image
            // NSImage 逻辑尺寸用 CGImage 实际像素尺寸，保留真实宽高比，
            // 让各界面 .aspectRatio(.fill) 正确裁剪而非拉伸变形
            let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
            return (nsImage, mtime)
        } catch {
            dlog("thumbnail: video frame extraction failed for \(accessURL.lastPathComponent): \(error.localizedDescription)")
            return (nil, mtime)
        }
    }

    private static func generateImageThumbnail(url: URL) -> (image: NSImage?, mtime: Int?) {
        let (accessURL, scopedURL) = activateBookmark(for: url)
        defer { scopedURL?.stopAccessingSecurityScopedResource() }
        let mtime = statModificationTime(accessURL)

        // Use ImageIO to generate a thumbnail off-main-thread to avoid AppKit drawing QoS inversions
        guard let src = CGImageSourceCreateWithURL(accessURL as CFURL, nil) else {
            dlog("thumbnail: CGImageSource create failed for \(accessURL.lastPathComponent)")
            return (nil, mtime)
        }
        let maxPixelSize = Int(max(canonicalSize.width, canonicalSize.height))
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
        ]
        guard let cgThumb = CGImageSourceCreateThumbnailAtIndex(src, 0, options as CFDictionary) else {
            dlog("thumbnail: CGImageSourceCreateThumbnailAtIndex failed for \(accessURL.lastPathComponent)")
            return (nil, mtime)
        }
        // NSImage 逻辑尺寸用实际像素尺寸，保留真实宽高比
        let nsImage = NSImage(cgImage: cgThumb, size: NSSize(width: cgThumb.width, height: cgThumb.height))
        return (nsImage, mtime)
    }

    /// 直接读取文件修改时间（秒）。没有访问权限（沙盒内无作用域）时读取会失败，返回 nil。
    fileprivate static func statModificationTime(_ url: URL) -> Int? {
        guard url.isFileURL,
              let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return nil }
        return Int(date.timeIntervalSince1970)
    }

    /// 尽力读取文件修改时间：先直接读；失败时临时激活 per-URL 书签作用域再读（显式校验用，较慢，只在后台调用）。
    /// 仍读不到返回 nil，调用方应视为「无法判断 → 缓存仍有效」。
    fileprivate static func readableModificationTime(_ url: URL) -> Int? {
        if let mtime = statModificationTime(url) { return mtime }
        let (accessURL, scopedURL) = activateBookmark(for: url)
        defer { scopedURL?.stopAccessingSecurityScopedResource() }
        return statModificationTime(accessURL)
    }
}

// MARK: - 缓存（内存 + 磁盘 + 负缓存 + 在途去重）
//
// 缓存键只用 URL（absoluteString），不再把修改时间拼进键：重启后 URL 没有安全作用域，
// 直接 stat 会失败，若键依赖修改时间就永远命中不了上次的磁盘缓存，并不断产生孤儿文件。
// 渲染时（书签作用域有效）读到的修改时间与缩略图一起保存（内存表 + 磁盘旁车文件），
// 只在能真正读到当前修改时间时才校验；读不到一律视为缓存仍有效。
extension ThumbnailGenerator {
    /// 缩略图内存缓存：键为 URL 字符串。命中即瞬时返回、不重新解码。
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 200
        c.totalCostLimit = 96 * 1024 * 1024  // ~96MB 字节上限，防止大尺寸预览图撑爆内存
        return c
    }()

    /// 单张缩略图的内存成本估算（统一尺寸像素字节数，宽×高×4），配合 totalCostLimit 限制总内存。
    private static var memoryCost: Int { Int(canonicalSize.width * canonicalSize.height * 4) }

    /// 缓存键：URL 字符串（与修改时间无关，跨重启稳定）。
    private static func cacheKey(for url: URL) -> NSString { url.absoluteString as NSString }

    // MARK: 内存缓存对应的渲染时修改时间

    /// URL 字符串 → 内存中那张缩略图渲染时的源文件修改时间（无记录 = 未知，视为有效）。
    private static let mtimeLock = NSLock()
    private static var memoryMTimes: [String: Int] = [:]

    private static func memoryMTime(for key: NSString) -> Int? {
        mtimeLock.lock(); defer { mtimeLock.unlock() }
        return memoryMTimes[key as String]
    }
    private static func setMemoryMTime(_ mtime: Int?, for key: NSString) {
        mtimeLock.lock(); defer { mtimeLock.unlock() }
        memoryMTimes[key as String] = mtime
    }

    /// 写入内存缓存并记录其修改时间。
    private static func storeInMemory(_ image: NSImage, key: NSString, mtime: Int?) {
        cache.setObject(image, forKey: key, cost: memoryCost)
        setMemoryMTime(mtime, for: key)
    }

    /// 某 URL 的缓存已过期（文件被原地替换）：移除内存与磁盘缓存，随后重新渲染。
    private static func invalidate(_ url: URL, key: NSString) {
        cache.removeObject(forKey: key)
        setMemoryMTime(nil, for: key)
        guard let base = diskBaseURL(for: url) else { return }
        diskQueue.async {
            for ext in ["jpg", "png", metaExtension] {
                try? FileManager.default.removeItem(at: base.appendingPathExtension(ext))
            }
        }
        dlog("thumbnail: source modified, invalidated cache for \(url.lastPathComponent)")
    }

    // MARK: 磁盘缓存（B）：扛 NSCache 驱逐 + 跨重启复用

    /// 磁盘缓存目录（沙盒内 Caches，可被系统在磁盘紧张时回收，无需额外授权）。
    private static let diskCacheDirectory: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return nil }
        let dir = caches.appendingPathComponent("Thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// 磁盘读写/清理用串行队列（避免阻塞主线程与并发写冲突）。
    private static let diskQueue = DispatchQueue(label: "com.desktopvideo.thumbnail.disk", qos: .utility)

    /// 当前磁盘命名的前缀。不以此开头的文件都是旧版命名（含修改时间的键），启动清理时删除。
    private static let diskNamePrefix = "v2-"
    /// 旁车文件扩展名：内容为渲染时源文件修改时间（十进制秒）；不存在表示未知。
    private static let metaExtension = "mtime"

    /// 启动后清理一次磁盘缓存（只跑一次，由首次 cached() 触发）。
    private static let pruneOnce: Void = {
        diskQueue.async { pruneDiskCacheIfNeeded() }
    }()

    /// 字符串的 SHA256 十六进制摘要（用作文件名，避免路径中的非法字符）。
    private static func hexDigest(_ string: String) -> String {
        SHA256.hash(data: Data(string.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// 某 URL 的磁盘文件基础名（无扩展名）：`v2-<SHA256(URL)>`。图片为 .jpg / .png，旁车为 .mtime。
    private static func diskBaseName(for url: URL) -> String {
        diskNamePrefix + hexDigest(url.absoluteString)
    }

    private static func diskBaseURL(for url: URL) -> URL? {
        diskCacheDirectory?.appendingPathComponent(diskBaseName(for: url))
    }

    /// 从磁盘读取缩略图及其渲染时的修改时间。不透明图存 JPEG、带透明通道的存 PNG（见 `writeToDisk`）。
    /// 使用 `kCGImageSourceShouldCacheImmediately` 在后台线程立即解码，避免首次绘制时在主线程解码。
    private static func diskCachedImage(for url: URL) -> (image: NSImage, mtime: Int?)? {
        guard let base = diskBaseURL(for: url) else { return nil }
        let decodeOptions = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        for ext in ["jpg", "png"] {
            let fileURL = base.appendingPathExtension(ext)
            guard FileManager.default.fileExists(atPath: fileURL.path),
                  let src = CGImageSourceCreateWithURL(fileURL as CFURL, nil),
                  let cg = CGImageSourceCreateImageAtIndex(src, 0, decodeOptions) else { continue }
            let image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            return (image, readDiskMTime(base: base))
        }
        return nil
    }

    private static func readDiskMTime(base: URL) -> Int? {
        guard let data = try? Data(contentsOf: base.appendingPathExtension(metaExtension)),
              let text = String(data: data, encoding: .utf8) else { return nil }
        return Int(text.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// 只更新旁车中的修改时间（磁盘图无记录、本次读到了真实修改时间时补写）。
    private static func writeDiskMTime(_ mtime: Int, for url: URL) {
        guard let base = diskBaseURL(for: url) else { return }
        diskQueue.async {
            try? Data(String(mtime).utf8).write(to: base.appendingPathExtension(metaExtension), options: .atomic)
        }
    }

    /// 把缩略图异步编码写入磁盘（编码在后台队列，避免阻塞），并写入 / 删除修改时间旁车。
    /// 不透明图用 JPEG（体积约为 PNG 的 1/5，解码更快），带透明通道的保留 PNG。
    /// 写入一种格式后删除另一种格式，避免读取时先命中旧格式的过期图片。
    private static func writeToDisk(_ image: NSImage, for url: URL, mtime: Int?) {
        guard let base = diskBaseURL(for: url),
              let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        diskQueue.async {
            let opaque: Bool
            switch cg.alphaInfo {
            case .none, .noneSkipFirst, .noneSkipLast: opaque = true
            default: opaque = false
            }
            let rep = NSBitmapImageRep(cgImage: cg)
            let data = opaque
                ? rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
                : rep.representation(using: .png, properties: [:])
            guard let data else { return }
            let fm = FileManager.default
            do {
                try data.write(to: base.appendingPathExtension(opaque ? "jpg" : "png"), options: .atomic)
                try? fm.removeItem(at: base.appendingPathExtension(opaque ? "png" : "jpg"))
                let metaURL = base.appendingPathExtension(metaExtension)
                if let mtime {
                    try? Data(String(mtime).utf8).write(to: metaURL, options: .atomic)
                } else {
                    try? fm.removeItem(at: metaURL)
                }
            } catch {
                dlog("thumbnail: disk write failed for \(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
    }

    /// 清理磁盘缓存：
    /// 1. 删除所有旧版命名的文件（不以 `v2-` 开头：整键 SHA256 或 `<SHA256(URL)>-<键摘要>`，
    ///    后者的键含修改时间，重启后永远命中不了，是孤儿文件的来源）。新命名之后不再产生这类文件，只需清理一次；
    /// 2. 删除没有对应图片的旁车文件；
    /// 3. 总大小超过上限时按写入时间从旧到新删除图片（连同旁车）直至降到上限以下。
    private static func pruneDiskCacheIfNeeded() {
        guard let dir = diskCacheDirectory else { return }
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return }
        var legacyRemoved = 0
        var images: [(url: URL, size: Int, date: Date)] = []
        var metas: [URL] = []
        for f in files {
            guard f.lastPathComponent.hasPrefix(diskNamePrefix) else {
                if (try? fm.removeItem(at: f)) != nil { legacyRemoved += 1 }
                continue
            }
            if f.pathExtension == metaExtension {
                metas.append(f)
                continue
            }
            guard let v = try? f.resourceValues(forKeys: Set(keys)),
                  let size = v.fileSize, let date = v.contentModificationDate else { continue }
            images.append((f, size, date))
        }
        if legacyRemoved > 0 { dlog("thumbnail: removed \(legacyRemoved) legacy-named disk thumbnails") }
        let imageBases = Set(images.map { $0.url.deletingPathExtension().lastPathComponent })
        for meta in metas where !imageBases.contains(meta.deletingPathExtension().lastPathComponent) {
            try? fm.removeItem(at: meta)
        }
        let cap = 128 * 1024 * 1024  // ~128MB 磁盘缓存上限
        var total = images.reduce(0) { $0 + $1.size }
        guard total > cap else { return }
        images.sort { $0.date < $1.date }  // 最旧的先删
        for e in images {
            if total <= cap { break }
            try? fm.removeItem(at: e.url)
            try? fm.removeItem(at: e.url.deletingPathExtension().appendingPathExtension(metaExtension))
            total -= e.size
        }
    }

    /// 删除指定 URL 的所有缩略图（内存 + 磁盘，含网页快照与修改时间旁车）及负缓存。
    /// 条目从历史 / 壁纸库中删除后调用，保证缩略图不会比条目活得更久。磁盘删除在后台队列执行。
    static func removeCached(for urls: [URL]) {
        guard !urls.isEmpty else { return }
        var bases = Set<String>()
        for url in urls {
            let key = cacheKey(for: url)
            cache.removeObject(forKey: key)
            setMemoryMTime(nil, for: key)
            bases.insert(diskBaseName(for: url))
        }
        clearNegative(for: urls)
        guard let dir = diskCacheDirectory else { return }
        diskQueue.async {
            let fm = FileManager.default
            guard let names = try? fm.contentsOfDirectory(atPath: dir.path) else { return }
            var removed = 0
            for name in names where bases.contains((name as NSString).deletingPathExtension) {
                if (try? fm.removeItem(at: dir.appendingPathComponent(name))) != nil { removed += 1 }
            }
            dlog("thumbnail: removed \(removed) disk thumbnail file(s) for \(urls.count) url(s)")
        }
    }

    // MARK: 负缓存（C）：跳过已知不可访问/解码失败的文件，避免反复 isAccessible + 解码

    /// 负缓存原因：不可访问（外接盘未挂载 / 权限丢失，可能很快恢复）与解码失败（文件本身有问题）。
    private enum NegativeReason { case inaccessible, decodeFailed }
    /// 不可访问的负缓存有效期较短，避免外接盘挂载后长时间不显示缩略图
    private static let inaccessibleTTL: TimeInterval = 20
    /// 解码失败的负缓存有效期
    private static let decodeFailedTTL: TimeInterval = 60

    /// 负缓存按 URL 字符串记录（与修改时间无关，清理时无需 stat 文件），到期自动失效。
    private static let negativeLock = NSLock()
    private static var negativeCache: [String: (reason: NegativeReason, expires: Date)] = [:]

    /// 常驻观察者（应用生命周期内只注册一次）：
    /// - WallpaperContentDidChange：仅为「当前正被设为壁纸」的 URL 清除负缓存（重新授权后会 showVideo/showImage 该 URL）；
    /// - 卷挂载 / 应用激活：清空全部负缓存（外接盘插回、在系统设置中恢复权限后可立即重试）。
    private static let negativeCacheObservers: [NSObjectProtocol] = {
        let center = NotificationCenter.default
        let contentObserver = center.addObserver(
            forName: .wallpaperContentDidChange,
            object: nil, queue: .main) { _ in
            Task { @MainActor in
                let urls = SharedWallpaperWindowManager.shared.screenContent.values.map { $0.url }
                clearNegative(for: urls)
            }
        }
        let mountObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didMountNotification, object: nil, queue: nil) { _ in
            clearAllNegative()
        }
        let activeObserver = center.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in
            clearAllNegative()
        }
        return [contentObserver, mountObserver, activeObserver]
    }()

    /// 是否命中未过期的负缓存。`ignoringInaccessible` 为 true 时（调用方已确认可访问）只认解码失败。
    private static func isNegative(_ url: URL, ignoringInaccessible: Bool) -> Bool {
        negativeLock.lock(); defer { negativeLock.unlock() }
        let key = url.absoluteString
        guard let entry = negativeCache[key] else { return false }
        if entry.expires <= Date() {
            negativeCache[key] = nil
            return false
        }
        return !(ignoringInaccessible && entry.reason == .inaccessible)
    }
    private static func markNegative(_ url: URL, reason: NegativeReason) {
        let ttl = reason == .inaccessible ? inaccessibleTTL : decodeFailedTTL
        negativeLock.lock(); defer { negativeLock.unlock() }
        negativeCache[url.absoluteString] = (reason, Date().addingTimeInterval(ttl))
    }

    /// 清除指定 URL 的负缓存（重新授权成功后调用，让缩略图可立即重试）。
    static func clearNegative(for urls: [URL]) {
        negativeLock.lock(); defer { negativeLock.unlock() }
        guard !negativeCache.isEmpty else { return }
        for url in urls { negativeCache.removeValue(forKey: url.absoluteString) }
    }

    /// 清空全部负缓存（卷挂载 / 应用激活时）。
    private static func clearAllNegative() {
        negativeLock.lock(); defer { negativeLock.unlock() }
        guard !negativeCache.isEmpty else { return }
        dlog("thumbnail: cleared \(negativeCache.count) negative cache entries")
        negativeCache.removeAll()
    }

    // MARK: 在途去重 + 并发上限

    /// 同一缓存键正在生成的任务：重复请求直接等待同一任务，不再二次解码。
    /// 共享任务为非结构化任务，单个调用方被取消不会取消它（其他调用方仍在等待）。
    private static let inflightLock = NSLock()
    private static var inflight: [NSString: Task<NSImage?, Never>] = [:]

    /// 解码并发上限：冷缓存时（如首次打开历史页）避免同时启动数十个 AVFoundation / ImageIO 解码。
    private static let decodeLimiter = DecodeLimiter(limit: 3)

    /// 返回该键的在途任务；没有则新建一个（解码 → 写入内存与磁盘缓存 → 失败记负缓存）。
    private static func sharedGenerationTask(key: NSString, url: URL, isVideo: Bool) -> Task<NSImage?, Never> {
        inflightLock.lock(); defer { inflightLock.unlock() }
        if let existing = inflight[key] { return existing }
        let task = Task.detached(priority: .utility) { () -> NSImage? in
            await decodeLimiter.acquire()
            let result = await generate(for: url, isVideo: isVideo)
            await decodeLimiter.release()
            if let image = result.image {
                storeInMemory(image, key: key, mtime: result.mtime)
                writeToDisk(image, for: url, mtime: result.mtime)
            } else {
                markNegative(url, reason: .decodeFailed)
            }
            removeInflight(key)
            return result.image
        }
        inflight[key] = task
        dlog("thumbnail: start generation for \(url.lastPathComponent)")
        return task
    }

    /// 生成结束后移出在途表（同步函数，供异步任务内安全加锁）。
    private static func removeInflight(_ key: NSString) {
        inflightLock.lock(); defer { inflightLock.unlock() }
        inflight[key] = nil
    }

    // MARK: 公开入口

    /// 同步返回已在内存缓存中的缩略图（命中返回，未命中返回 nil，不触发生成/磁盘读/文件 stat）。
    /// 供视图重建（如切换侧边栏页面）时同步预填，使首帧即显示，避免异步重取导致的占位图闪烁/重新加载。
    /// 文件被原地替换时这里可能返回旧图；调用方随后的 `cached()` 会在后台校验修改时间并给出新图。
    static func cachedImageIfAvailable(for url: URL) -> NSImage? {
        cache.object(forKey: cacheKey(for: url))
    }

    /// 带缓存的缩略图获取。命中顺序：内存 → 磁盘 → 解码生成（同一文件并发请求只解码一次）。
    /// 不可访问或解码失败记入负缓存，避免每次切页都重复昂贵调用。
    /// 网页 URL 只返回已缓存的快照（见 `storeWebSnapshot`），绝不在此发起网络请求。
    static func cached(for url: URL, isVideo: Bool) async -> NSImage? {
        await cached(for: url, isVideo: isVideo, assumeAccessible: false)
    }

    private static func cached(for url: URL, isVideo: Bool, assumeAccessible: Bool) async -> NSImage? {
        _ = negativeCacheObservers  // 确保已注册清负缓存的观察者（重新授权 / 卷挂载 / 应用激活）
        _ = pruneOnce               // 启动后清理一次磁盘缓存
        let key = cacheKey(for: url)
        // 1. 内存缓存：只做廉价的直接 stat 校验（不解析书签）；读不到修改时间视为有效
        if let hit = cache.object(forKey: key) {
            guard url.isFileURL, let stored = memoryMTime(for: key),
                  let current = statModificationTime(url), current != stored else { return hit }
            invalidate(url, key: key)
        } else if let disk = diskCachedImage(for: url) {
            // 2. 磁盘缓存（扛驱逐 / 跨重启）：每个 URL 每次运行最多走一次，可承担激活书签作用域读修改时间的成本
            let current = url.isFileURL ? readableModificationTime(url) : nil
            if let stored = disk.mtime, let current, current != stored {
                invalidate(url, key: key)
            } else {
                // 磁盘图无修改时间记录（旧网页快照或当时读不到）而现在能读到：补写，便于以后校验
                if disk.mtime == nil, let current { writeDiskMTime(current, for: url) }
                storeInMemory(disk.image, key: key, mtime: disk.mtime ?? current)
                return disk.image
            }
        }
        // 网页：只有快照缓存，没有可解码的本地文件
        guard url.isFileURL else { return nil }
        // 3. 负缓存：已知不可访问/失败（未过期）则直接跳过，不再触碰 isAccessible / AVFoundation / ImageIO。
        //    调用方已确认可访问（assumeAccessible）时忽略「不可访问」记录，只认「解码失败」。
        if isNegative(url, ignoringInaccessible: assumeAccessible) { return nil }
        // 4. 可访问性预检：不可读则记负缓存返回（避免画廊对无权限文件反复敲 AVFoundation 刷错误日志）
        if !assumeAccessible, !MediaAccess.isAccessible(url) {
            markNegative(url, reason: .inaccessible)
            return nil
        }
        // 5. 解码生成（在途去重 + 并发上限）
        return await sharedGenerationTask(key: key, url: url, isVideo: isVideo).value
    }

    /// 带「需重新授权」状态的缩略图加载（在后台执行，不阻塞主线程）。
    /// 本地文件不可访问（被移动/删除/权限丢失）时返回 needsReauth=true，供界面叠加灰色警告。
    /// 可访问性只检查一次，随后的缓存查询不再重复解析书签。
    static func loadStatus(for url: URL, isVideo: Bool)
        async -> (image: NSImage?, needsReauth: Bool) {
        guard url.isFileURL else { return (await cached(for: url, isVideo: isVideo), false) }
        guard MediaAccess.isAccessible(url) else { return (nil, true) }
        let image = await cached(for: url, isVideo: isVideo, assumeAccessible: true)
        return (image, false)
    }

    /// 缓存网页壁纸的静态快照（内存 + 磁盘，键为网址，无修改时间）。预览、画廊与历史记录均可复用，
    /// 替代此前为预览单独运行的第二个实时 WKWebView。
    static func storeWebSnapshot(_ image: NSImage, for url: URL) {
        let key = cacheKey(for: url)
        storeInMemory(image, key: key, mtime: nil)
        writeToDisk(image, for: url, mtime: nil)
        dlog("thumbnail: stored web snapshot for \(url.host ?? url.absoluteString)")
    }
}

/// 简单的异步信号量：限制同时进行的缩略图解码数量。
private actor DecodeLimiter {
    private let limit: Int
    private var running = 0
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(limit: Int) { self.limit = limit }

    /// 获取一个名额；已满时挂起，直到有任务释放。
    func acquire() async {
        if running < limit {
            running += 1
            return
        }
        await withCheckedContinuation { waiters.append($0) }
    }

    /// 释放名额：有等待者则直接把名额交给它（running 不变），否则计数减一。
    func release() {
        if waiters.isEmpty {
            running -= 1
        } else {
            waiters.removeFirst().resume()
        }
    }
}
