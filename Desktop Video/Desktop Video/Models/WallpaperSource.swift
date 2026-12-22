import Foundation

/// 统一且可缓存的壁纸源目录（兼容 Desktop Video JSON v1 与 Aerial 在线视频源）。
struct WallpaperSource: Codable, Identifiable, Equatable {
    struct Variant: Codable, Hashable, Equatable {
        let label: String
        let url: URL
    }

    struct Item: Codable, Identifiable, Equatable {
        let id: String
        let title: String
        let type: String
        let tags: [String]
        let variants: [Variant]
        let author: String?
        let source: URL?
        let license: String?
        let licenseURL: URL?
        var thumbnail: URL? = nil
        var category: String? = nil
        var resolution: String? = nil
        var sha256: String? = nil
        var mirrors: [URL]? = nil

        func matches(_ query: String) -> Bool {
            let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return true }
            dlog("Filtering catalog item \(id)")
            return ([title, type, author ?? "", category ?? "", resolution ?? ""] + tags)
                .joined(separator: " ")
                .localizedCaseInsensitiveContains(trimmed)
        }

        func matchesCategory(_ target: DiscoverCategory) -> Bool {
            guard target != .all else { return true }
            if target == .video { return type == "video" }
            let hay = ([category ?? ""] + tags).joined(separator: " ").lowercased()
            switch target {
            case .nature:   return hay.contains("nature") || hay.contains("landscape") || hay.contains("sea") || hay.contains("mountain") || hay.contains("sky") || hay.contains("自然") || hay.contains("海岸")
            case .cozy:     return hay.contains("cozy") || hay.contains("rain") || hay.contains("cafe") || hay.contains("治愈") || hay.contains("雨")
            case .pixel:    return hay.contains("pixel") || hay.contains("像素")
            case .cosmos:   return hay.contains("space") || hay.contains("cosmos") || hay.contains("galaxy") || hay.contains("milky") || hay.contains("star") || hay.contains("astronomy") || hay.contains("星空") || hay.contains("宇宙") || hay.contains("天文")
            case .scifi:    return hay.contains("scifi") || hay.contains("sci-fi") || hay.contains("cyber") || hay.contains("neon") || hay.contains("科幻") || hay.contains("赛博")
            case .abstract: return hay.contains("abstract") || hay.contains("fluid") || hay.contains("wave") || hay.contains("抽象") || hay.contains("流体")
            case .minimal:  return hay.contains("minimal") || hay.contains("clock") || hay.contains("极简") || hay.contains("时钟")
            default:        return false
            }
        }
    }

    let url: URL
    let name: String
    let items: [Item]
    var id: URL { url }

    static func https(_ text: String?, base: URL? = nil) -> URL? {
        guard let text, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = URL(string: text, relativeTo: base)?.absoluteURL,
              url.scheme?.lowercased() == "https", let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil, url.fragment == nil else {
            if let text, !text.isEmpty { dlog("Rejected invalid subscription URL") }
            return nil
        }
        return url
    }

    private static func entryURL(_ text: String?, type: String, base: URL) -> URL? {
        guard let url = https(text, base: base) else { return nil }
        switch type {
        case "video" where ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased()): return url
        case "image" where ["jpg", "jpeg", "png", "gif"].contains(url.pathExtension.lowercased()): return url
        case "web": return url
        default:
            dlog("Skipping unsupported subscription media")
            return nil
        }
    }

    private static func thumbnailURL(_ text: String?, base: URL) -> URL? {
        guard let url = https(text, base: base) else { return nil }
        let ext = url.pathExtension.lowercased()
        guard ["jpg", "jpeg", "png", "webp", "gif"].contains(ext) || ext.isEmpty else { return nil }
        return url
    }

    private static func normalizedSHA256(_ text: String?) -> String? {
        guard let raw = text?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              raw.count == 64,
              raw.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil else {
            return nil
        }
        return raw
    }

    /// 直接从内存 JSON 数据解析 DV v1 壁纸目录（供内置精选快照与单元测试复用）。
    static func loadFromData(_ data: Data, sourceURL: URL) throws -> Self {
        dlog("Parsing DV v1 catalog data for \(sourceURL.host ?? "local")")
        let root = try JSONSerialization.jsonObject(with: data)
        guard let header = root as? [String: Any],
              let name = header["name"] as? String, !name.isEmpty,
              header["version"] as? Int == 1,
              let wallpapers = header["wallpapers"] as? [[String: Any]] else {
            throw URLError(.cannotParseResponse)
        }
        return try parseRows(wallpapers, header: header, base: sourceURL, index: sourceURL, aerial: false, name: name)
    }

    /// Aerial manifest.json 指向 entries.json；DV v1 直接内联 wallpapers 数组。
    static func load(_ url: URL, fetch: (URL) async throws -> Data = { try await SourceTransfer.index($0) }) async throws -> Self {
        dlog("Loading wallpaper catalog from \(url.host ?? "")")
        guard https(url.absoluteString) != nil else { throw URLError(.badURL) }
        let index = url.hasDirectoryPath ? url.appendingPathComponent("manifest.json") : url
        let root = try JSONSerialization.jsonObject(with: await fetch(index))
        guard let header = root as? [String: Any], let name = header["name"] as? String,
              !name.isEmpty else { throw URLError(.cannotParseResponse) }
        let aerial = header["manifestUrl"] != nil
        let base: URL
        let rows: [[String: Any]]
        if aerial {
            guard header["local"] as? Bool != true,
                  let target = https(header["manifestUrl"] as? String, base: index) else { throw URLError(.badURL) }
            base = target
            let entries = try JSONSerialization.jsonObject(with: await fetch(target))
            let object = entries as? [String: Any]
            guard let videos = (object?["assets"] ?? object?["entries"] ?? entries) as? [[String: Any]] else {
                throw URLError(.cannotParseResponse)
            }
            rows = videos
        } else {
            guard header["version"] as? Int == 1, let wallpapers = header["wallpapers"] as? [[String: Any]] else {
                throw URLError(.cannotParseResponse)
            }
            base = index
            rows = wallpapers
        }
        return try parseRows(rows, header: header, base: base, index: index, aerial: aerial, name: name)
    }

    private static func parseRows(_ rows: [[String: Any]],
                                  header: [String: Any],
                                  base: URL,
                                  index: URL,
                                  aerial: Bool,
                                  name: String) throws -> Self {
        guard rows.count <= 2000 else { throw URLError(.dataLengthExceedsMaximum) }
        var seen = Set<String>()
        let items = rows.compactMap { row -> Item? in
            guard let id = row["id"] as? String, !id.isEmpty, !seen.contains(id),
                  let title = (row["title"] ?? row["accessibilityLabel"]) as? String, !title.isEmpty else { return nil }
            let type = aerial ? "video" : row["type"] as? String ?? ""
            var variants: [Variant] = []
            if aerial {
                let formats = ["1080-H264", "1080-SDR", "1080-HDR", "4K-H264", "4K-SDR", "4K-HDR"]
                variants = formats.compactMap { format -> Variant? in
                    guard let file = entryURL(row["url-" + format] as? String, type: type, base: base) else { return nil }
                    return Variant(label: format, url: file)
                }
            } else {
                if let list = row["variants"] as? [[String: Any]] {
                    variants = list.compactMap { entry -> Variant? in
                        guard let file = entryURL(entry["url"] as? String, type: type, base: base) else { return nil }
                        let rawLabel = (entry["label"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                        let label = (rawLabel?.isEmpty == false) ? rawLabel! : file.pathExtension.uppercased()
                        return Variant(label: label, url: file)
                    }
                }
                if variants.isEmpty, let file = entryURL(row["url"] as? String, type: type, base: base) {
                    variants = [Variant(label: file.pathExtension.uppercased(), url: file)]
                }
            }
            guard !variants.isEmpty else { return nil }
            seen.insert(id)
            let tags = (row["tags"] as? [String] ?? []) + ["scene", "timeOfDay", "accessibilityLabel"].compactMap { row[$0] as? String }
            let rawMirrors = row["mirrors"] as? [String] ?? []
            let mirrors = rawMirrors.compactMap { entryURL($0, type: type, base: base) }
            let thumb = thumbnailURL((row["thumbnail"] ?? row["previewImage"]) as? String, base: base)
            let category = (row["category"] ?? row["scene"]) as? String
            let resolution = row["resolution"] as? String
            let sha = normalizedSHA256(row["sha256"] as? String)
            return Item(
                id: id,
                title: title,
                type: type,
                tags: tags,
                variants: variants,
                author: row["author"] as? String,
                source: https(row["source"] as? String, base: base) ?? https(header["more"] as? String, base: index),
                license: row["license"] as? String,
                licenseURL: https(row["licenseURL"] as? String, base: base) ?? https(header["license"] as? String, base: index),
                thumbnail: thumb,
                category: category,
                resolution: resolution,
                sha256: sha,
                mirrors: mirrors.isEmpty ? nil : mirrors
            )
        }
        guard !items.isEmpty else { throw URLError(.cannotParseResponse) }
        return Self(url: index, name: name, items: items)
    }
}
