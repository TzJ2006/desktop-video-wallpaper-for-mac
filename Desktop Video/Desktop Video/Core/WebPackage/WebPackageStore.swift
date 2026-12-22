//
//  WebPackageStore.swift
//  Desktop Video
//
//  已导入的社区 Lively / HTML5 离线壁纸包注册表与按屏参数持久化。
//  持久化在 `Application Support/<bundle id>/WebPackages.json`。
//

import Foundation

struct InstalledWebPackage: Codable, Identifiable, Equatable, Sendable {
    let id: String
    var title: String
    var author: String?
    var desc: String?
    var license: String?
    var contact: String?
    var entryRelativePath: String
    var thumbnailRelativePath: String?
    var allowInlineScripts: Bool
    var hasInlineScripts: Bool
    var importedAt: Date
    var sizeBytes: Int64

    var url: URL {
        var components = URLComponents()
        components.scheme = WebWallpaperPackage.scheme
        components.host = id
        let clean = entryRelativePath.hasPrefix("/") ? String(entryRelativePath.dropFirst()) : entryRelativePath
        components.path = "/" + clean
        return components.url ?? URL(string: "\(WebWallpaperPackage.scheme)://\(id)/index.html")!
    }
}

@MainActor
final class WebPackageStore: ObservableObject {
    static let shared = WebPackageStore()

    @Published private(set) var packages: [InstalledWebPackage] = []

    private let file: FileBackedStore<[InstalledWebPackage]>
    private let packagesRoot: URL?

    private init() {
        file = FileBackedStore<[InstalledWebPackage]>(name: "WebPackages.json")
        packagesRoot = DownloadStorageManager.packagesDirectory
        if case .loaded(let saved) = file.load() {
            packages = saved
        }
        dlog("WebPackageStore loaded \(packages.count) installed package(s)")
    }

    /// 单元测试用的隔离实例。
    init(isolatedIn directory: URL, packagesRoot: URL) {
        file = FileBackedStore<[InstalledWebPackage]>(name: "WebPackages.json", directory: directory, saveDelay: 0.2)
        self.packagesRoot = packagesRoot
        if case .loaded(let saved) = file.load() {
            packages = saved
        }
    }

    func url(for package: InstalledWebPackage) -> URL {
        package.url
    }

    func directory(forID id: String) -> URL? {
        guard let root = packagesRoot else { return nil }
        let safeID = WebWallpaperPackage.sanitizePackageID(id)
        guard !safeID.isEmpty else { return nil }
        return root.appendingPathComponent(safeID, isDirectory: true)
    }

    func installedPackage(forID id: String) -> InstalledWebPackage? {
        let lower = id.lowercased()
        return packages.first { $0.id.lowercased() == lower }
    }

    func installedPackage(forURL url: URL) -> InstalledWebPackage? {
        guard url.scheme?.lowercased() == WebWallpaperPackage.scheme,
              let host = url.host?.lowercased() else { return nil }
        return installedPackage(forID: host)
    }

    func package(forURL url: URL) -> WebWallpaperPackage? {
        guard let item = installedPackage(forURL: url),
              let dir = directory(forID: item.id) else { return nil }
        return try? WebWallpaperPackage.load(from: dir, id: item.id)
    }

    func thumbnailURL(for item: InstalledWebPackage) -> URL? {
        guard let rel = item.thumbnailRelativePath,
              let dir = directory(forID: item.id) else { return nil }
        let candidate = dir.appendingPathComponent(rel).standardizedFileURL.resolvingSymlinksInPath()
        let prefix = dir.standardizedFileURL.resolvingSymlinksInPath().path + "/"
        guard candidate.path.hasPrefix(prefix), FileManager.default.fileExists(atPath: candidate.path) else {
            return nil
        }
        return candidate
    }

    @discardableResult
    func add(_ item: InstalledWebPackage) -> Bool {
        var updated = packages.filter { $0.id != item.id }
        updated.insert(item, at: 0)
        guard file.writeNow(updated) else {
            errorLog("WebPackageStore failed saving package '\(item.id)'")
            return false
        }
        packages = updated
        dlog("WebPackageStore registered package '\(item.id)'")
        return true
    }

    @discardableResult
    func setAllowInlineScripts(_ allowed: Bool, forID id: String) -> Bool {
        guard let index = packages.firstIndex(where: { $0.id == id }) else { return false }
        var updated = packages
        updated[index].allowInlineScripts = allowed
        guard file.writeNow(updated) else { return false }
        packages = updated
        dlog("WebPackageStore set allowInlineScripts=\(allowed) for '\(id)'")
        return true
    }

    @discardableResult
    func remove(id: String) -> Bool {
        guard let item = packages.first(where: { $0.id == id }) else { return false }
        let updated = packages.filter { $0.id != id }
        guard file.writeNow(updated) else { return false }
        packages = updated
        if let dir = directory(forID: item.id),
           let root = packagesRoot,
           DownloadStorageManager.isManagedDownload(dir, root: root.deletingLastPathComponent()) {
            try? FileManager.default.removeItem(at: dir)
            dlog("WebPackageStore deleted package directory '\(item.id)'")
        }
        return true
    }

    // MARK: - 按屏 Lively 参数持久化

    func loadDocument(for package: WebWallpaperPackage, screenID: String) -> LivelyPropertiesDocument {
        var document = package.propertiesDocument ?? LivelyPropertiesDocument()
        let key = "pkg.\(package.id).\(screenID)"
        guard let saved = UserDefaults.standard.dictionary(forKey: key) else { return document }
        for (index, property) in document.properties.enumerated() {
            guard let raw = saved[property.key] else { continue }
            switch property.kind {
            case .slider(let low, let high, _):
                if let n = (raw as? NSNumber)?.doubleValue {
                    document.properties[index].value = .number(min(high, max(low, n)))
                }
            case .color:
                if let s = raw as? String, let hex = LivelyColorHex.normalize(s) {
                    document.properties[index].value = .string(hex)
                }
            case .checkbox:
                if let b = raw as? Bool {
                    document.properties[index].value = .bool(b)
                }
            case .dropdown(let items):
                if let i = (raw as? NSNumber)?.intValue, !items.isEmpty {
                    document.properties[index].value = .index(min(max(i, 0), items.count - 1))
                }
            case .label:
                break
            }
        }
        return document
    }

    func saveDocument(_ document: LivelyPropertiesDocument, forID id: String, screenID: String) {
        var payload: [String: Any] = [:]
        for property in document.properties {
            if case .label = property.kind { continue }
            payload[property.key] = property.value.jsonObject
        }
        UserDefaults.standard.set(payload, forKey: "pkg.\(id).\(screenID)")
        dlog("Saved \(payload.count) property value(s) for package '\(id)' on screen \(screenID)")
    }
}
