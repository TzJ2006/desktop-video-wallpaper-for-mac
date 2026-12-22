//
//  WebPackageImporter.swift
//  Desktop Video
//
//  纯 Swift、无子进程、App Sandbox 安全的 Lively `.zip` / `.lively` / 本地目录壁纸包导入器。
//  使用系统 Compression 框架解压（支持 Stored 与 Deflate），严格拦截 Zip-Slip、符号链接、
//  危险可执行文件、加密条目与 Zip-Bomb，并自动检测入口 HTML 是否包含内联 `<script>`。
//

import Compression
import Foundation

enum WebPackageImportError: LocalizedError, Equatable {
    case unsupportedFormat
    case corruptArchive(String)
    case encryptedArchive
    case unsafeEntryPath(String)
    case forbiddenFileType(String)
    case symlinkNotAllowed(String)
    case limitExceeded(String)
    case invalidPackage(String)
    case destinationUnavailable

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:          return "Unsupported wallpaper package format"
        case .corruptArchive(let reason): return "Corrupt archive: \(reason)"
        case .encryptedArchive:           return "Encrypted archives are not supported"
        case .unsafeEntryPath(let path):  return "Unsafe archive entry path: \(path)"
        case .forbiddenFileType(let ext): return "Forbidden executable or script file type: .\(ext)"
        case .symlinkNotAllowed(let p):   return "Symbolic links are not allowed: \(p)"
        case .limitExceeded(let reason):  return "Package exceeds safety limit: \(reason)"
        case .invalidPackage(let reason): return "Invalid wallpaper package: \(reason)"
        case .destinationUnavailable:     return "Managed package directory is unavailable"
        }
    }
}

enum WebPackageImporter {
    static let maxEntries = 500
    static let maxFileBytes = 25 * 1024 * 1024
    static let maxTotalBytes = 100 * 1024 * 1024
    static let maxArchiveBytes = 100 * 1024 * 1024

    static let forbiddenExtensions: Set<String> = [
        "exe", "dll", "bat", "cmd", "app", "sh", "dylib", "so",
        "dmg", "pkg", "command", "scr", "vbs", "msi", "ps1", "jar", "bin"
    ]

    struct ImportResult: Equatable, Sendable {
        let installed: InstalledWebPackage
        let destinationDirectory: URL
    }

    /// 导入 `.zip`、`.lively` 或本地目录到受托管的 `Downloads/Packages/<id>/`。
    static func importPackage(from sourceURL: URL,
                              destinationRoot: URL? = DownloadStorageManager.packagesDirectory) throws -> ImportResult {
        guard let destinationRoot else { throw WebPackageImportError.destinationUnavailable }
        let fm = FileManager.default
        let stagingParent = fm.temporaryDirectory.appendingPathComponent("dv-pkg-import-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: stagingParent, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stagingParent) }

        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: sourceURL.path, isDirectory: &isDir) else {
            throw WebPackageImportError.corruptArchive("source not found")
        }

        let candidateRoot: URL
        if isDir.boolValue {
            dlog("Importing web wallpaper package from folder: \(sourceURL.lastPathComponent)")
            candidateRoot = stagingParent.appendingPathComponent("folder", isDirectory: true)
            try copySafeFolder(from: sourceURL, to: candidateRoot)
        } else {
            let ext = sourceURL.pathExtension.lowercased()
            guard ["zip", "lively"].contains(ext) else {
                throw WebPackageImportError.unsupportedFormat
            }
            let fileSize = (try? sourceURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard fileSize > 0, fileSize <= maxArchiveBytes else {
                throw WebPackageImportError.limitExceeded("archive size \(fileSize) bytes")
            }
            dlog("Importing web wallpaper package archive: \(sourceURL.lastPathComponent) (\(fileSize) bytes)")
            let archiveData = try Data(contentsOf: sourceURL)
            let extracted = stagingParent.appendingPathComponent("extracted", isDirectory: true)
            try extractSafeZip(data: archiveData, to: extracted)
            candidateRoot = unwrapSingleTopLevelFolder(in: extracted)
        }

        // 先用临时 ID 验证目录结构与 LivelyInfo / LivelyProperties 元数据
        let tempPkg: WebWallpaperPackage
        do {
            tempPkg = try WebWallpaperPackage.load(from: candidateRoot, id: "import-check")
        } catch {
            throw WebPackageImportError.invalidPackage(error.localizedDescription)
        }

        let rawName = tempPkg.info?.title?.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = (rawName?.isEmpty == false) ? rawName! : sourceURL.deletingPathExtension().lastPathComponent
        let baseID = WebWallpaperPackage.sanitizePackageID(title).isEmpty
            ? "pkg"
            : String(WebWallpaperPackage.sanitizePackageID(title).prefix(32))
        let suffix = String(UUID().uuidString.lowercased().prefix(6))
        let finalID = "\(baseID)-\(suffix)"

        // 重新以最终 ID 校验
        let finalPkg = try WebWallpaperPackage.load(from: candidateRoot, id: finalID)

        // 检测入口 HTML 是否包含内联 `<script>` 标签
        let entryFile = candidateRoot.appendingPathComponent(finalPkg.entryRelativePath)
        let hasInline = detectInlineScript(in: entryFile)

        // 校验缩略图路径是否安全位于包内
        var safeThumbPath: String?
        if let thumb = finalPkg.info?.thumbnail?.trimmingCharacters(in: .whitespacesAndNewlines),
           !thumb.isEmpty,
           validateRelativePath(thumb) != nil {
            let thumbFile = candidateRoot.appendingPathComponent(thumb).standardizedFileURL.resolvingSymlinksInPath()
            let rootPrefix = candidateRoot.standardizedFileURL.resolvingSymlinksInPath().path + "/"
            if thumbFile.path.hasPrefix(rootPrefix), fm.fileExists(atPath: thumbFile.path) {
                safeThumbPath = thumb
            }
        }

        let (totalBytes, _) = DownloadStorageManager.directorySize(candidateRoot)
        try fm.createDirectory(at: destinationRoot, withIntermediateDirectories: true)
        let finalDirectory = destinationRoot.appendingPathComponent(finalID, isDirectory: true)
        if fm.fileExists(atPath: finalDirectory.path) {
            try fm.removeItem(at: finalDirectory)
        }
        try fm.moveItem(at: candidateRoot, to: finalDirectory)

        let installed = InstalledWebPackage(
            id: finalID,
            title: title,
            author: finalPkg.info?.author?.trimmingCharacters(in: .whitespacesAndNewlines),
            desc: finalPkg.info?.desc?.trimmingCharacters(in: .whitespacesAndNewlines),
            license: finalPkg.info?.license?.trimmingCharacters(in: .whitespacesAndNewlines),
            contact: finalPkg.info?.contact?.trimmingCharacters(in: .whitespacesAndNewlines),
            entryRelativePath: finalPkg.entryRelativePath,
            thumbnailRelativePath: safeThumbPath,
            allowInlineScripts: false,
            hasInlineScripts: hasInline,
            importedAt: Date(),
            sizeBytes: totalBytes
        )
        dlog("Imported web package '\(installed.title)' (id=\(finalID), size=\(totalBytes)B, inlineScripts=\(hasInline))")
        return ImportResult(installed: installed, destinationDirectory: finalDirectory)
    }

    // MARK: - 内联脚本检测

    static func detectInlineScript(in htmlFile: URL) -> Bool {
        guard let data = try? Data(contentsOf: htmlFile),
              let content = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return false
        }
        return detectInlineScript(inHTML: content)
    }

    static func detectInlineScript(inHTML html: String) -> Bool {
        // 查找所有 `<script ...>` 开始标签，排除带有 `src=` 属性的外链脚本和 `application/json` 等非执行数据块
        guard let regex = try? NSRegularExpression(
            pattern: "<script\\b([^>]*)>",
            options: [.caseInsensitive]
        ) else { return false }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        for match in regex.matches(in: html, range: range) {
            guard let attrRange = Range(match.range(at: 1), in: html) else { continue }
            let attrs = html[attrRange].lowercased()
            if attrs.range(of: "\\bsrc\\s*=", options: .regularExpression) != nil {
                continue
            }
            if let typeMatch = attrs.range(of: "type\\s*=\\s*[\"']?([^\"'\\s>]+)", options: .regularExpression) {
                let snippet = String(attrs[typeMatch])
                if snippet.contains("json") || snippet.contains("glsl") || snippet.contains("x-shader") || snippet.contains("text/plain") {
                    continue
                }
            }
            return true
        }
        return false
    }

    // MARK: - 路径与类型安全校验

    static func validateRelativePath(_ rawPath: String) -> [String]? {
        if rawPath.contains("\0") || rawPath.contains("\\") { return nil }
        if rawPath.hasPrefix("/") { return nil }
        // 拦截 Windows 盘符路径（例如 C:foo）
        if rawPath.count >= 2, rawPath[rawPath.index(after: rawPath.startIndex)] == ":" { return nil }
        let lower = rawPath.lowercased()
        if lower.contains("%2e%2e") || lower.contains("%00") || lower.contains("%5c") { return nil }
        let parts = rawPath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        if parts.contains("..") || parts.contains(".") { return nil }
        return parts
    }

    private static func isIgnoredSystemEntry(_ parts: [String]) -> Bool {
        if parts.isEmpty { return true }
        if parts.first == "__MACOSX" { return true }
        if let last = parts.last, last == ".DS_Store" || last.hasPrefix("._") { return true }
        return false
    }

    private static func checkExtensionAllowed(_ fileName: String) throws {
        let ext = (fileName as NSString).pathExtension.lowercased()
        if !ext.isEmpty && forbiddenExtensions.contains(ext) {
            throw WebPackageImportError.forbiddenFileType(ext)
        }
    }

    // MARK: - 本地目录安全复制

    private static func copySafeFolder(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        let canonicalSource = source.standardizedFileURL.resolvingSymlinksInPath()
        let sourcePrefix = canonicalSource.path.hasSuffix("/") ? canonicalSource.path : canonicalSource.path + "/"
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)

        guard let enumerator = fm.enumerator(
            at: canonicalSource,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey],
            options: []
        ) else {
            throw WebPackageImportError.corruptArchive("cannot enumerate directory")
        }

        var count = 0
        var totalBytes = 0
        for case let item as URL in enumerator {
            let values = try item.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey])
            if values.isSymbolicLink == true {
                throw WebPackageImportError.symlinkNotAllowed(item.lastPathComponent)
            }
            let itemPath = item.standardizedFileURL.path
            guard itemPath.hasPrefix(sourcePrefix) else {
                throw WebPackageImportError.unsafeEntryPath(item.lastPathComponent)
            }
            let relative = String(itemPath.dropFirst(sourcePrefix.count))
            guard let parts = validateRelativePath(relative) else {
                throw WebPackageImportError.unsafeEntryPath(relative)
            }
            if isIgnoredSystemEntry(parts) { continue }
            if values.isDirectory == true { continue }
            guard values.isRegularFile == true else { continue }

            count += 1
            if count > maxEntries {
                throw WebPackageImportError.limitExceeded("more than \(maxEntries) entries")
            }
            let size = values.fileSize ?? 0
            if size > maxFileBytes {
                throw WebPackageImportError.limitExceeded("file '\(relative)' exceeds 25 MiB")
            }
            totalBytes += size
            if totalBytes > maxTotalBytes {
                throw WebPackageImportError.limitExceeded("package exceeds 100 MiB")
            }
            try checkExtensionAllowed(parts.last!)

            let target = parts.reduce(destination) { $0.appendingPathComponent($1) }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try fm.copyItem(at: item, to: target)
        }
    }

    // MARK: - 纯 Swift 安全 ZIP 解压器（Central Directory + Compression）

    static func extractSafeZip(data: Data, to destination: URL) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destination, withIntermediateDirectories: true)

        let bytes = [UInt8](data)
        guard bytes.count >= 22 else {
            throw WebPackageImportError.corruptArchive("archive too small")
        }

        // 从文件末尾向回定位 EOCD (0x06054b50)
        let minOffset = max(0, bytes.count - 65_557)
        var eocdOffset: Int?
        var idx = bytes.count - 22
        while idx >= minOffset {
            if readUInt32LE(bytes, at: idx) == 0x06054b50 {
                eocdOffset = idx
                break
            }
            idx -= 1
        }
        guard let eocd = eocdOffset else {
            throw WebPackageImportError.corruptArchive("missing end of central directory")
        }

        let totalEntries = Int(readUInt16LE(bytes, at: eocd + 10))
        let cdSize = Int(readUInt32LE(bytes, at: eocd + 12))
        let cdOffset = Int(readUInt32LE(bytes, at: eocd + 16))
        guard totalEntries <= maxEntries else {
            throw WebPackageImportError.limitExceeded("archive has \(totalEntries) entries (max \(maxEntries))")
        }
        guard cdOffset >= 0, cdSize >= 0, cdOffset <= bytes.count - cdSize else {
            throw WebPackageImportError.corruptArchive("central directory out of bounds")
        }

        var cursor = cdOffset
        var totalWritten = 0
        var processed = 0

        for _ in 0..<totalEntries {
            guard cursor + 46 <= bytes.count, readUInt32LE(bytes, at: cursor) == 0x02014b50 else {
                throw WebPackageImportError.corruptArchive("invalid central directory entry")
            }
            let versionMadeBy = readUInt16LE(bytes, at: cursor + 4)
            let flags = readUInt16LE(bytes, at: cursor + 8)
            let method = readUInt16LE(bytes, at: cursor + 10)
            let compSize = Int(readUInt32LE(bytes, at: cursor + 20))
            let uncompSize = Int(readUInt32LE(bytes, at: cursor + 24))
            let nameLen = Int(readUInt16LE(bytes, at: cursor + 28))
            let extraLen = Int(readUInt16LE(bytes, at: cursor + 30))
            let commentLen = Int(readUInt16LE(bytes, at: cursor + 32))
            let externalAttrs = readUInt32LE(bytes, at: cursor + 38)
            let localHeaderOffset = Int(readUInt32LE(bytes, at: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd + extraLen + commentLen <= bytes.count else {
                throw WebPackageImportError.corruptArchive("central directory entry truncated")
            }
            cursor = nameEnd + extraLen + commentLen

            let nameData = Data(bytes[nameStart..<nameEnd])
            guard let rawName = String(data: nameData, encoding: .utf8) ?? String(data: nameData, encoding: .isoLatin1) else {
                throw WebPackageImportError.corruptArchive("invalid entry filename encoding")
            }

            if (flags & 0x0001) != 0 {
                throw WebPackageImportError.encryptedArchive
            }

            // 检测 UNIX 符号链接 (versionMadeBy high byte == 3 表示 UNIX)
            let madeByOS = versionMadeBy >> 8
            let unixMode = (externalAttrs >> 16) & 0o170000
            if madeByOS == 3 && unixMode == 0o120000 {
                throw WebPackageImportError.symlinkNotAllowed(rawName)
            }
            // 即使 madeByOS 不是 3，如果外部属性显式带了 S_IFLNK 也拦截
            if unixMode == 0o120000 {
                throw WebPackageImportError.symlinkNotAllowed(rawName)
            }

            guard let parts = validateRelativePath(rawName) else {
                throw WebPackageImportError.unsafeEntryPath(rawName)
            }
            if isIgnoredSystemEntry(parts) { continue }
            if rawName.hasSuffix("/") { continue } // 目录项按需创建

            processed += 1
            guard processed <= maxEntries else {
                throw WebPackageImportError.limitExceeded("too many entries")
            }
            guard uncompSize >= 0, uncompSize <= maxFileBytes else {
                throw WebPackageImportError.limitExceeded("entry '\(rawName)' exceeds 25 MiB")
            }
            guard totalWritten + uncompSize <= maxTotalBytes else {
                throw WebPackageImportError.limitExceeded("total extracted size exceeds 100 MiB")
            }
            try checkExtensionAllowed(parts.last!)

            // 读取 Local File Header 定位实际压缩载荷
            guard localHeaderOffset >= 0, localHeaderOffset + 30 <= bytes.count,
                  readUInt32LE(bytes, at: localHeaderOffset) == 0x04034b50 else {
                throw WebPackageImportError.corruptArchive("invalid local file header for '\(rawName)'")
            }
            let localNameLen = Int(readUInt16LE(bytes, at: localHeaderOffset + 26))
            let localExtraLen = Int(readUInt16LE(bytes, at: localHeaderOffset + 28))
            let payloadStart = localHeaderOffset + 30 + localNameLen + localExtraLen
            guard payloadStart >= 0, compSize >= 0, payloadStart + compSize <= bytes.count else {
                throw WebPackageImportError.corruptArchive("payload out of bounds for '\(rawName)'")
            }

            let outputData: Data
            if method == 0 {
                guard compSize == uncompSize else {
                    throw WebPackageImportError.corruptArchive("stored entry size mismatch for '\(rawName)'")
                }
                outputData = Data(bytes[payloadStart..<(payloadStart + compSize)])
            } else if method == 8 {
                outputData = try inflateRawDeflate(
                    source: bytes,
                    start: payloadStart,
                    compressedSize: compSize,
                    expectedSize: uncompSize
                )
            } else {
                throw WebPackageImportError.corruptArchive("unsupported compression method \(method)")
            }

            guard outputData.count <= maxFileBytes else {
                throw WebPackageImportError.limitExceeded("decompressed entry exceeds 25 MiB")
            }
            totalWritten += outputData.count
            guard totalWritten <= maxTotalBytes else {
                throw WebPackageImportError.limitExceeded("total extracted size exceeds 100 MiB")
            }

            let target = parts.reduce(destination) { $0.appendingPathComponent($1) }
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try outputData.write(to: target, options: .atomic)
        }
    }

    private static func inflateRawDeflate(source: [UInt8],
                                          start: Int,
                                          compressedSize: Int,
                                          expectedSize: Int) throws -> Data {
        if expectedSize == 0 { return Data() }
        let dstCapacity = max(expectedSize, 1)
        var dst = [UInt8](repeating: 0, count: dstCapacity)
        let decodedCount = source.withUnsafeBytes { rawSrc -> Int in
            guard let base = rawSrc.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            let srcPtr = base.advanced(by: start)
            return dst.withUnsafeMutableBufferPointer { dstBuf in
                guard let dstPtr = dstBuf.baseAddress else { return 0 }
                return compression_decode_buffer(
                    dstPtr, dstCapacity,
                    srcPtr, compressedSize,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard decodedCount > 0, decodedCount == expectedSize else {
            throw WebPackageImportError.corruptArchive("deflate decode failed (got \(decodedCount), expected \(expectedSize))")
        }
        return Data(dst.prefix(decodedCount))
    }

    /// 若解压根目录只包含一个子目录（典型 ZIP 打包方式），自动解包到该子目录。
    private static func unwrapSingleTopLevelFolder(in root: URL) -> URL {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return root }
        if items.count == 1,
           let first = items.first,
           (try? first.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            dlog("Unwrapped single top-level directory '\(first.lastPathComponent)' inside archive")
            return first
        }
        return root
    }

    private static func readUInt16LE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func readUInt32LE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}
