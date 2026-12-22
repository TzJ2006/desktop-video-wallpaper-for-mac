import Foundation

/// 壁纸库条目与历史记录共用的「指向一个壁纸」的只读描述（画廊磁贴、历史行与 WallpaperApplier 只依赖它）。
protocol WallpaperMediaRef {
    /// URL 的 absoluteString（库与历史都以它为键）
    var urlString: String { get }
    /// "video" / "image" / "web"
    var contentType: String { get }
}

extension WallpaperMediaRef {
    var url: URL? { URL(string: urlString) }
    var isVideo: Bool { contentType == "video" }
    var isWeb: Bool { contentType == "web" }
    var fileName: String { url?.lastPathComponent ?? urlString }

    /// 用于界面展示的名称。离线场景与社区网页包显示可读标题，普通网页取 host（或完整 URL），文件取文件名。
    var displayName: String {
        if isWeb, let url {
            if let scene = OfflineScene.from(url: url) {
                return scene.title
            }
            if url.scheme?.lowercased() == WebWallpaperPackage.scheme,
               let host = url.host?.lowercased(), !host.isEmpty {
                return host
            }
            return url.host ?? urlString
        }
        return fileName
    }
}

/// 壁纸库（用户收藏）中的一项。持久化在 Library.json（见 LibraryStore）。
struct LibraryItem: Codable, Identifiable, Equatable, WallpaperMediaRef {
    let urlString: String
    let contentType: String
    /// 加入壁纸库的时间（「最近添加」排序）
    var addedAt: Date
    /// 最近一次被用户设为壁纸的时间（「最近使用」排序）；从未使用为 nil。
    /// 历史记录按屏限量会被裁剪，这里单独保存，排序不受裁剪影响。
    var lastUsedAt: Date?
    // 旧版文件中的 `sourceFolder` 字段（写入但从未读取）已移除；合成的解码会忽略多余字段，旧文件照常读取。

    var id: String { urlString }

    init(url: URL, contentType: String, addedAt: Date = Date(), lastUsedAt: Date? = nil) {
        self.init(urlString: url.absoluteString, contentType: contentType, addedAt: addedAt, lastUsedAt: lastUsedAt)
    }

    init(urlString: String, contentType: String, addedAt: Date, lastUsedAt: Date?) {
        self.urlString = urlString
        self.contentType = contentType
        self.addedAt = addedAt
        self.lastUsedAt = lastUsedAt
    }
}

/// 某块屏幕上的一次「设为壁纸」记录。持久化在 History.json（见 HistoryStore）。
/// 同一屏幕同一 URL 只保留最近一条。
struct HistoryRecord: Codable, Identifiable, Equatable, WallpaperMediaRef {
    let urlString: String
    let contentType: String
    /// 屏幕 UUID（dv_displayUUID）。空字符串表示迁移时无法归属屏幕的旧记录，在所有屏幕上显示。
    let screenID: String
    /// 在该屏幕上最近一次被设为壁纸的时间
    var date: Date

    var id: String { screenID + "\n" + urlString }
}
