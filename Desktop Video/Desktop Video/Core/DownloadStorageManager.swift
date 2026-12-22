//
//  DownloadStorageManager.swift
//  Desktop Video
//
//  应用托管下载目录（Downloads/Wallhaven、Subscriptions、Packages、Resume）的占用统计、
//  自定义下载位置管理（安全作用域书签）与安全引用清理/单文件删除。
//  严格边界校验：永远不会统计或删除托管下载目录以外的用户本地文件。
//

import Foundation

enum DownloadStorageManager {
    private static let customFolderBookmarkKey = "customDownloadsFolderBookmark"
    private static let locationLock = NSLock()
    nonisolated(unsafe) private static var activeCustomRoot: URL?
    nonisolated(unsafe) private static var didResolveCustomRoot = false

    struct StorageSummary: Equatable, Sendable {
        var wallhavenBytes: Int64 = 0
        var subscriptionBytes: Int64 = 0
        var packageBytes: Int64 = 0
        var resumeBytes: Int64 = 0
        var totalBytes: Int64 = 0
        var fileCount: Int = 0
        var unreferencedBytes: Int64 = 0
        var unreferencedCount: Int = 0

        static let empty = StorageSummary()
    }

    struct DownloadedItem: Identifiable, Hashable, Sendable {
        enum Category: String, Sendable {
            case subscription
            case wallhaven
        }

        let id: String
        let url: URL
        let displayName: String
        let category: Category
        let mediaType: String
        let bytes: Int64
        let modifiedAt: Date?
        let isInLibrary: Bool
        let isActiveOnScreen: Bool
        let isInHistoryOrQueue: Bool

        var isReferenced: Bool { isInLibrary || isActiveOnScreen || isInHistoryOrQueue }
    }

    /// 应用默认托管下载目录（Application Support/<bundle id>/Downloads/）。
    static var defaultDownloadsRoot: URL? {
        FileBackedStore<LibraryStore.FileContents>.directory?
            .appendingPathComponent("Downloads", isDirectory: true)
    }

    /// 用户自定义的下载目录（通过安全作用域书签持久化并保持访问权限）。
    static var customDownloadsRoot: URL? {
        locationLock.lock()
        defer { locationLock.unlock() }
        if didResolveCustomRoot {
            if let existing = activeCustomRoot, FileManager.default.fileExists(atPath: existing.path) {
                return existing
            }
            return nil
        }
        didResolveCustomRoot = true
        guard let bookmark = UserDefaults.standard.data(forKey: customFolderBookmarkKey) else {
            return nil
        }
        var stale = false
        guard let resolved = try? URL(
            resolvingBookmarkData: bookmark,
            options: [.withSecurityScope, .withoutUI],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else {
            errorLog("DownloadStorageManager: failed to resolve custom downloads folder bookmark")
            return nil
        }
        guard resolved.startAccessingSecurityScopedResource() else {
            errorLog("DownloadStorageManager: failed to access custom downloads folder \(resolved.path)")
            return nil
        }
        if stale, let refreshed = try? resolved.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        ) {
            UserDefaults.standard.set(refreshed, forKey: customFolderBookmarkKey)
            dlog("DownloadStorageManager: refreshed stale custom downloads folder bookmark")
        }
        activeCustomRoot = resolved
        dlog("DownloadStorageManager: restored custom downloads root \(resolved.path)")
        return resolved
    }

    /// 自选目录只提供访问范围。仅接管本应用创建并标记的子目录。
    static func managedFolder(in parent: URL, create: Bool) throws -> URL {
        let fm = FileManager.default
        let folder = parent.appendingPathComponent("Desktop Video Downloads", isDirectory: true)
        let marker = folder.appendingPathComponent(".desktop-video-downloads")
        if create && !fm.fileExists(atPath: folder.path) {
            dlog("Creating dedicated download folder")
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
            try Data().write(to: marker, options: .withoutOverwriting)
        }
        guard try folder.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true,
              try marker.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]).isRegularFile == true,
              try marker.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink != true
        else { throw CocoaError(.fileWriteNoPermission) }
        return folder
    }

    /// 当前生效的下载根目录（优先用户自定义目录，否则默认目录）。
    static var downloadsRoot: URL? {
        if let parent = customDownloadsRoot,
           let managed = try? managedFolder(in: parent, create: false) { return managed }
        return defaultDownloadsRoot
    }

    /// 是否正在使用用户自定义下载位置。
    static var isUsingCustomLocation: Bool {
        guard let parent = customDownloadsRoot else { return false }
        return (try? managedFolder(in: parent, create: false)) != nil
    }

    /// 供界面展示的当前下载路径（主目录缩写为 ~）。
    static var displayPath: String {
        guard let path = downloadsRoot?.path else { return "" }
        return (path as NSString).abbreviatingWithTildeInPath
    }

    /// 全部受托管的下载根目录（去重后的当前目录与默认目录），用于兼容切换位置前下载的文件。
    static var allManagedRoots: [URL] {
        var seen = Set<String>()
        var result: [URL] = []
        for candidate in [downloadsRoot, defaultDownloadsRoot].compactMap({ $0 }) {
            let canonical = candidate.standardizedFileURL.resolvingSymlinksInPath().path
            if seen.insert(canonical).inserted {
                result.append(candidate)
            }
        }
        return result
    }

    /// 已安装的网页壁纸包始终保存在默认容器目录中，避免外置磁盘断开导致壁纸包不可用。
    static var packagesDirectory: URL? {
        defaultDownloadsRoot?.appendingPathComponent("Packages", isDirectory: true)
    }

    /// 设置自定义下载根目录（创建并持久化安全作用域书签）。
    static func setCustomDownloadsRoot(_ url: URL) throws {
        var isDirectory: ObjCBool = false
        guard url.isFileURL,
              FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        let bookmark = try url.bookmarkData(
            options: .withSecurityScope,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        let started = url.startAccessingSecurityScopedResource()
        do {
            _ = try managedFolder(in: url, create: true)
        } catch {
            if started { url.stopAccessingSecurityScopedResource() }
            throw error
        }
        locationLock.lock()
        let previous = activeCustomRoot
        activeCustomRoot = url
        didResolveCustomRoot = true
        locationLock.unlock()
        if let previous {
            previous.stopAccessingSecurityScopedResource()
        }
        UserDefaults.standard.set(bookmark, forKey: customFolderBookmarkKey)
        dlog("DownloadStorageManager: set custom downloads root to \(url.path) (scoped=\(started))")
    }

    /// 将下载位置恢复为应用默认目录。
    static func resetDownloadsRootToDefault() {
        locationLock.lock()
        let previous = activeCustomRoot
        activeCustomRoot = nil
        didResolveCustomRoot = true
        locationLock.unlock()
        previous?.stopAccessingSecurityScopedResource()
        UserDefaults.standard.removeObject(forKey: customFolderBookmarkKey)
        dlog("DownloadStorageManager: reset downloads root to default")
    }

    /// 严格判断 URL 是否位于应用托管的 Downloads/ 目录内部（解析符号链接防止逃逸）。
    static func isManagedDownload(_ url: URL, root: URL? = downloadsRoot) -> Bool {
        guard url.isFileURL, let root else { return false }
        let canonicalRoot = root.standardizedFileURL.resolvingSymlinksInPath().path
        let prefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : canonicalRoot + "/"
        let canonicalTarget = url.standardizedFileURL.resolvingSymlinksInPath().path
        return canonicalTarget.hasPrefix(prefix)
    }

    /// 格式化字节数为本地化可读字符串。
    static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    /// 统计单个托管下载目录的占用以及未被壁纸库 / 历史 / 队列 / 当前屏幕引用的可回收项。
    static func inspect(root: URL? = downloadsRoot, referencedURLStrings: Set<String>) -> StorageSummary {
        guard let root else { return .empty }
        return inspectAll(roots: [root], referencedURLStrings: referencedURLStrings)
    }

    /// 统计全部托管下载根目录的占用与可回收项（按规范化路径去重）。
    static func inspectAll(roots: [URL] = allManagedRoots, referencedURLStrings: Set<String>) -> StorageSummary {
        let fm = FileManager.default
        let referencedPaths = canonicalPaths(from: referencedURLStrings)
        let referencedPackageIDs = packageIDs(from: referencedURLStrings)

        var seenPaths = Set<String>()
        var seenPackages = Set<String>()
        var summary = StorageSummary()

        for root in roots where fm.fileExists(atPath: root.path) {
            for (folder, target) in [("Wallhaven", 0), ("Subscriptions", 1)] {
                let dir = root.appendingPathComponent(folder, isDirectory: true)
                guard let entries = try? fm.contentsOfDirectory(
                    at: dir,
                    includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }
                for file in entries {
                    guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                          values.isSymbolicLink != true, values.isRegularFile == true else { continue }
                    let canonical = file.standardizedFileURL.resolvingSymlinksInPath().path
                    guard seenPaths.insert(canonical).inserted else { continue }
                    let size = Int64(values.fileSize ?? 0)
                    if target == 0 { summary.wallhavenBytes += size } else { summary.subscriptionBytes += size }
                    summary.totalBytes += size
                    summary.fileCount += 1
                    if !referencedPaths.contains(canonical) {
                        summary.unreferencedBytes += size
                        summary.unreferencedCount += 1
                    }
                }
            }

            let packagesDir = root.appendingPathComponent("Packages", isDirectory: true)
            if let packageDirs = try? fm.contentsOfDirectory(
                at: packagesDir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) {
                for dir in packageDirs {
                    guard let values = try? dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                          values.isSymbolicLink != true, values.isDirectory == true else { continue }
                    let canonicalDir = dir.standardizedFileURL.resolvingSymlinksInPath().path
                    guard seenPackages.insert(canonicalDir).inserted else { continue }
                    let (bytes, count) = directorySize(dir)
                    summary.packageBytes += bytes
                    summary.totalBytes += bytes
                    summary.fileCount += count
                    if !referencedPackageIDs.contains(dir.lastPathComponent.lowercased()) {
                        summary.unreferencedBytes += bytes
                        summary.unreferencedCount += 1
                    }
                }
            }

            let resumeDir = root.appendingPathComponent("Resume", isDirectory: true)
            if let files = try? fm.contentsOfDirectory(
                at: resumeDir,
                includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
                options: [.skipsHiddenFiles]
            ) {
                for file in files {
                    guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                          values.isSymbolicLink != true, values.isRegularFile == true else { continue }
                    let canonical = file.standardizedFileURL.resolvingSymlinksInPath().path
                    guard seenPaths.insert(canonical).inserted else { continue }
                    let size = Int64(values.fileSize ?? 0)
                    summary.resumeBytes += size
                    summary.totalBytes += size
                    summary.fileCount += 1
                    summary.unreferencedBytes += size
                    summary.unreferencedCount += 1
                }
            }
        }

        dlog("storage inspect: total=\(summary.totalBytes)B files=\(summary.fileCount) unreferenced=\(summary.unreferencedBytes)B (\(summary.unreferencedCount))")
        return summary
    }

    /// 列出全部已下载的订阅媒体与 Wallhaven 图片（不包含网页包目录与断点续传缓存）。
    static func listDownloadedItems(
        roots: [URL] = allManagedRoots,
        libraryURLStrings: Set<String>,
        activeURLStrings: Set<String>,
        otherReferencedURLStrings: Set<String>,
        titleLookup: [String: String] = [:]
    ) -> [DownloadedItem] {
        let fm = FileManager.default
        let libraryPaths = canonicalPaths(from: libraryURLStrings)
        let activePaths = canonicalPaths(from: activeURLStrings)
        let otherPaths = canonicalPaths(from: otherReferencedURLStrings)
        let normalizedLookup = Dictionary(
            uniqueKeysWithValues: titleLookup.map { key, value in
                let canonical = URL(fileURLWithPath: key).standardizedFileURL.resolvingSymlinksInPath().path
                return (canonical, value)
            }
        )

        var seen = Set<String>()
        var items: [DownloadedItem] = []

        for root in roots where fm.fileExists(atPath: root.path) {
            let folders: [(String, DownloadedItem.Category)] = [
                ("Subscriptions", .subscription),
                ("Wallhaven", .wallhaven)
            ]
            for (folderName, category) in folders {
                let dir = root.appendingPathComponent(folderName, isDirectory: true)
                guard let entries = try? fm.contentsOfDirectory(
                    at: dir,
                    includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }

                for file in entries where isManagedDownload(file, root: root) {
                    guard let values = try? file.resourceValues(
                        forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]
                    ), values.isSymbolicLink != true, values.isRegularFile == true else { continue }
                    let canonical = file.standardizedFileURL.resolvingSymlinksInPath().path
                    guard seen.insert(canonical).inserted else { continue }

                    let isVideo = MediaAccess.isVideo(file)
                    let isImage = MediaAccess.isImage(file)
                    guard isVideo || isImage else { continue }

                    let displayName = normalizedLookup[canonical] ?? file.lastPathComponent
                    items.append(DownloadedItem(
                        id: canonical,
                        url: file,
                        displayName: displayName,
                        category: category,
                        mediaType: isVideo ? "video" : "image",
                        bytes: Int64(values.fileSize ?? 0),
                        modifiedAt: values.contentModificationDate,
                        isInLibrary: libraryPaths.contains(canonical),
                        isActiveOnScreen: activePaths.contains(canonical),
                        isInHistoryOrQueue: otherPaths.contains(canonical)
                    ))
                }
            }
        }

        items.sort {
            ($0.modifiedAt ?? .distantPast) > ($1.modifiedAt ?? .distantPast)
        }
        dlog("storage listDownloadedItems: found \(items.count) item(s) across \(roots.count) root(s)")
        return items
    }

    /// 删除单个托管下载文件（严格校验必须位于 allowedRoots 内）。
    @discardableResult
    static func deleteManagedFile(at url: URL, allowedRoots: [URL] = allManagedRoots) throws -> Int64 {
        guard allowedRoots.contains(where: { isManagedDownload(url, root: $0) }) else {
            errorLog("storage deleteManagedFile: refused deleting non-managed file \(url.path)")
            throw URLError(.noPermissionsToReadFile)
        }
        let fm = FileManager.default
        let canonical = url.standardizedFileURL.resolvingSymlinksInPath().path
        let target = URL(fileURLWithPath: canonical)
        guard fm.fileExists(atPath: target.path) else {
            throw CocoaError(.fileNoSuchFile)
        }
        let size = Int64((try? target.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        try fm.removeItem(at: target)
        dlog("storage deleteManagedFile: removed \(target.lastPathComponent), freed \(size)B")
        return size
    }

    /// 清理单个托管目录下未被任何存储引用的托管下载文件、壁纸包与断点续传缓存。永远不触及托管目录之外的文件。
    @discardableResult
    static func purgeUnreferenced(root: URL? = downloadsRoot,
                                  referencedURLStrings: Set<String>,
                                  clearResume: Bool = true) -> (removedCount: Int, freedBytes: Int64) {
        guard let root else { return (0, 0) }
        return purgeAllUnreferenced(roots: [root], referencedURLStrings: referencedURLStrings, clearResume: clearResume)
    }

    /// 清理全部托管目录下未被任何存储引用的文件、壁纸包与断点续传缓存。
    @discardableResult
    static func purgeAllUnreferenced(roots: [URL] = allManagedRoots,
                                     referencedURLStrings: Set<String>,
                                     clearResume: Bool = true) -> (removedCount: Int, freedBytes: Int64) {
        let fm = FileManager.default
        let referencedPaths = canonicalPaths(from: referencedURLStrings)
        let referencedPackageIDs = packageIDs(from: referencedURLStrings)

        var removedCount = 0
        var freedBytes: Int64 = 0

        for root in roots where fm.fileExists(atPath: root.path) {
            for folder in ["Wallhaven", "Subscriptions"] {
                let dir = root.appendingPathComponent(folder, isDirectory: true)
                guard let entries = try? fm.contentsOfDirectory(
                    at: dir,
                    includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
                    options: [.skipsHiddenFiles]
                ) else { continue }
                for file in entries where isManagedDownload(file, root: root) {
                    guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                          values.isSymbolicLink != true, values.isRegularFile == true else { continue }
                    let canonical = file.standardizedFileURL.resolvingSymlinksInPath().path
                    guard !referencedPaths.contains(canonical) else { continue }
                    let size = Int64(values.fileSize ?? 0)
                    do {
                        try fm.removeItem(at: file)
                        removedCount += 1
                        freedBytes += size
                    } catch {
                        errorLog("Failed removing unused download \(file.lastPathComponent): \(error.localizedDescription)")
                    }
                }
            }

            let packagesDir = root.appendingPathComponent("Packages", isDirectory: true)
            if let packageDirs = try? fm.contentsOfDirectory(
                at: packagesDir,
                includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
                options: [.skipsHiddenFiles]
            ) {
                for dir in packageDirs where isManagedDownload(dir, root: root) {
                    guard let values = try? dir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                          values.isSymbolicLink != true, values.isDirectory == true else { continue }
                    guard !referencedPackageIDs.contains(dir.lastPathComponent.lowercased()) else { continue }
                    let (bytes, _) = directorySize(dir)
                    do {
                        try fm.removeItem(at: dir)
                        removedCount += 1
                        freedBytes += bytes
                    } catch {
                        errorLog("Failed removing unused web package \(dir.lastPathComponent): \(error.localizedDescription)")
                    }
                }
            }

            if clearResume {
                let resumeResult = clearResumeCache(root: root)
                removedCount += resumeResult.removedCount
                freedBytes += resumeResult.freedBytes
            }
        }

        dlog("storage purge: removed \(removedCount) item(s), freed \(freedBytes)B")
        return (removedCount, freedBytes)
    }

    /// 仅清空未完成的断点续传临时文件。
    @discardableResult
    static func clearResumeCache(root: URL? = downloadsRoot) -> (removedCount: Int, freedBytes: Int64) {
        guard let root else { return (0, 0) }
        let fm = FileManager.default
        let resumeDir = root.appendingPathComponent("Resume", isDirectory: true)
        guard let files = try? fm.contentsOfDirectory(
            at: resumeDir,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return (0, 0) }

        var removedCount = 0
        var freedBytes: Int64 = 0
        for file in files where isManagedDownload(file, root: root) {
            guard file.pathExtension == "resume",
                  let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
                  values.isRegularFile == true, values.isSymbolicLink != true else { continue }
            let size = Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
            do {
                try fm.removeItem(at: file)
                removedCount += 1
                freedBytes += size
            } catch {
                errorLog("Failed removing resume cache file \(file.lastPathComponent): \(error.localizedDescription)")
            }
        }
        dlog("storage clearResumeCache: removed \(removedCount) item(s), freed \(freedBytes)B")
        return (removedCount, freedBytes)
    }

    static func directorySize(_ directory: URL) -> (bytes: Int64, fileCount: Int) {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey],
            options: []
        ) else { return (0, 0) }
        var total: Int64 = 0
        var count = 0
        for case let file as URL in enumerator {
            guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  values.isSymbolicLink != true, values.isRegularFile == true else { continue }
            total += Int64(values.fileSize ?? 0)
            count += 1
        }
        return (total, count)
    }

    private static func canonicalPaths(from urlStrings: Set<String>) -> Set<String> {
        Set(urlStrings.compactMap { str -> String? in
            guard let url = URL(string: str), url.isFileURL else { return nil }
            return url.standardizedFileURL.resolvingSymlinksInPath().path
        })
    }

    private static func packageIDs(from urlStrings: Set<String>) -> Set<String> {
        Set(urlStrings.compactMap { str -> String? in
            guard let url = URL(string: str),
                  url.scheme?.lowercased() == WebWallpaperPackage.scheme,
                  let host = url.host?.lowercased(), !host.isEmpty else { return nil }
            return host
        })
    }
}
