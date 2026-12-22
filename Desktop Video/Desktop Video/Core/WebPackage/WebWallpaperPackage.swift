//
//  WebWallpaperPackage.swift
//  Desktop Video
//
//  离线 HTML5 / WebGL 壁纸包模型与严格路径安全解析器。
//  所有资源仅通过 `dv-wallpaper://<package-id>/<path>` 提供，禁止路径穿越、符号链接逃逸与跨包读取。
//

import Foundation

enum WebWallpaperPackageError: LocalizedError, Equatable {
    case directoryNotFound(URL)
    case invalidPackageID(String)
    case entryNotFound(String)
    case pathEscapesPackage(String)

    var errorDescription: String? {
        switch self {
        case .directoryNotFound(let url):
            return "Wallpaper package directory not found: \(url.path)"
        case .invalidPackageID(let id):
            return "Invalid wallpaper package ID: \(id)"
        case .entryNotFound(let entry):
            return "Wallpaper package entry file not found: \(entry)"
        case .pathEscapesPackage(let path):
            return "Wallpaper package path escapes root directory: \(path)"
        }
    }
}

struct WebWallpaperPackage: Equatable, Sendable {
    static let scheme = "dv-wallpaper"

    let id: String
    let rootDirectory: URL
    let entryRelativePath: String
    let info: LivelyInfo?
    let propertiesDocument: LivelyPropertiesDocument?

    /// 入口 URL：`dv-wallpaper://<id>/<entryRelativePath>`。
    var entryURL: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        components.host = id
        let cleanEntry = entryRelativePath.hasPrefix("/") ? String(entryRelativePath.dropFirst()) : entryRelativePath
        components.path = "/" + cleanEntry
        return components.url ?? URL(string: "\(Self.scheme)://\(id)/index.html")!
    }

    /// 从本地目录加载壁纸包，验证目录存在且入口文件严格位于包根目录内。
    static func load(from directory: URL, id: String? = nil) throws -> WebWallpaperPackage {
        let canonicalRoot = directory.standardizedFileURL.resolvingSymlinksInPath()
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: canonicalRoot.path, isDirectory: &isDir), isDir.boolValue else {
            throw WebWallpaperPackageError.directoryNotFound(directory)
        }

        let packageID = sanitizePackageID(id ?? canonicalRoot.lastPathComponent)
        guard !packageID.isEmpty else {
            throw WebWallpaperPackageError.invalidPackageID(id ?? canonicalRoot.lastPathComponent)
        }

        // 元数据在入口验证前读取，同样禁止符号链接逃逸。
        for name in ["LivelyInfo.json", "LivelyProperties.json"] {
            let file = canonicalRoot.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: file.path) {
                let attributes = try file.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .fileSizeKey])
                guard attributes.isSymbolicLink != true, attributes.isRegularFile == true,
                      let size = attributes.fileSize, size <= 2_097_152 else {
                    throw WebWallpaperPackageError.pathEscapesPackage(name)
                }
            }
        }
        let infoURL = canonicalRoot.appendingPathComponent("LivelyInfo.json")
        var info: LivelyInfo?
        if FileManager.default.fileExists(atPath: infoURL.path) {
            do {
                let data = try Data(contentsOf: infoURL)
                info = try JSONDecoder().decode(LivelyInfo.self, from: data)
            } catch {
                errorLog("web package '\(packageID)': failed to decode LivelyInfo.json: \(error.localizedDescription)")
            }
        }

        let propsURL = canonicalRoot.appendingPathComponent("LivelyProperties.json")
        var propertiesDoc: LivelyPropertiesDocument?
        if FileManager.default.fileExists(atPath: propsURL.path) {
            do {
                let data = try Data(contentsOf: propsURL)
                propertiesDoc = try LivelyPropertiesDocument.parse(data: data)
            } catch {
                errorLog("web package '\(packageID)': failed to parse LivelyProperties.json: \(error.localizedDescription)")
            }
        }

        let rawEntry = info?.fileName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = (rawEntry?.isEmpty == false) ? rawEntry! : "index.html"

        let candidate = WebWallpaperPackage(
            id: packageID,
            rootDirectory: canonicalRoot,
            entryRelativePath: entry,
            info: info,
            propertiesDocument: propertiesDoc
        )
        guard let resolvedEntry = try? candidate.validateRelativePath(entry) else {
            if Self.containsTraversalToken(entry) {
                throw WebWallpaperPackageError.pathEscapesPackage(entry)
            }
            let joined = canonicalRoot.appendingPathComponent(entry).standardizedFileURL.resolvingSymlinksInPath()
            let prefix = canonicalRoot.path.hasSuffix("/") ? canonicalRoot.path : canonicalRoot.path + "/"
            if !joined.path.hasPrefix(prefix) {
                throw WebWallpaperPackageError.pathEscapesPackage(entry)
            }
            throw WebWallpaperPackageError.entryNotFound(entry)
        }

        dlog("web package loaded: id=\(packageID) entry=\(resolvedEntry.lastPathComponent) props=\(propertiesDoc?.properties.count ?? 0)")
        return candidate
    }

    /// 校验自定义协议请求 URL，仅允许同包内真实存在的普通可读文件。
    func resolveSafeFileURL(for requestURL: URL) -> URL? {
        guard requestURL.scheme?.lowercased() == Self.scheme else { return nil }
        guard requestURL.host?.lowercased() == id.lowercased() else { return nil }

        let absolute = requestURL.absoluteString
        if Self.containsTraversalToken(absolute) {
            dlog("web package '\(id)': rejected traversal URL \(absolute)")
            return nil
        }

        if requestURL.pathComponents.contains("..") {
            dlog("web package '\(id)': rejected '..' component in \(requestURL.path)")
            return nil
        }

        var relative = requestURL.path
        while relative.hasPrefix("/") {
            relative.removeFirst()
        }
        if relative.isEmpty {
            relative = entryRelativePath
        }
        return try? validateRelativePath(relative)
    }

    // MARK: - 内部路径校验

    private func validateRelativePath(_ relative: String) throws -> URL {
        if Self.containsTraversalToken(relative) {
            throw WebWallpaperPackageError.pathEscapesPackage(relative)
        }
        if relative.hasPrefix("/") || relative.contains("\\") {
            throw WebWallpaperPackageError.pathEscapesPackage(relative)
        }

        let joined = rootDirectory.appendingPathComponent(relative)
        let canonical = joined.standardizedFileURL.resolvingSymlinksInPath()
        let rootPrefix = rootDirectory.path.hasSuffix("/") ? rootDirectory.path : rootDirectory.path + "/"

        guard canonical.path.hasPrefix(rootPrefix) else {
            throw WebWallpaperPackageError.pathEscapesPackage(relative)
        }

        let values = try? canonical.resourceValues(forKeys: [.isRegularFileKey])
        guard values?.isRegularFile == true,
              FileManager.default.isReadableFile(atPath: canonical.path) else {
            throw WebWallpaperPackageError.entryNotFound(relative)
        }
        return canonical
    }

    private static func containsTraversalToken(_ text: String) -> Bool {
        if text.contains("\0") { return true }
        let lower = text.lowercased()
        if lower.contains("%2e%2e") || lower.contains("%00") || lower.contains("%5c") {
            return true
        }
        let segments = text.split(whereSeparator: { $0 == "/" || $0 == "\\" })
        return segments.contains("..")
    }

    /// 规范化包 ID 为小写 `[a-z0-9-]`。
    static func sanitizePackageID(_ raw: String) -> String {
        let lower = raw.lowercased()
        var result = ""
        var lastWasDash = false
        for scalar in lower.unicodeScalars {
            let isAllowed = (scalar.value >= 97 && scalar.value <= 122) || (scalar.value >= 48 && scalar.value <= 57)
            if isAllowed {
                result.unicodeScalars.append(scalar)
                lastWasDash = false
            } else if !lastWasDash && !result.isEmpty {
                result.append("-")
                lastWasDash = true
            }
        }
        while result.hasSuffix("-") {
            result.removeLast()
        }
        return result
    }
}
