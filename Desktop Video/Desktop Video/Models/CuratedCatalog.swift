import Foundation

/// 内置的精选在线动态视频目录离线快照与推荐订阅源预设。
/// 卡片显示时加载封面，预览视频、下载和刷新目录由用户触发。
enum CuratedCatalog {
    struct RecommendedFeed: Identifiable, Hashable, Sendable {
        let id: String
        let name: String
        let subtitleKey: String
        let url: URL
        let formatBadge: String
        let licenseNote: String
    }

    static let snapshotURL = URL(string: "https://raw.githubusercontent.com/TzJ2006/desktop-video-wallpaper-for-mac/main/docs/curated-catalog.json")!

    static let recommendedFeeds: [RecommendedFeed] = [
        RecommendedFeed(
            id: "dv-curated-eso",
            name: "Desktop Video Curated (ESO)",
            subtitleKey: "FeedCuratedESODesc",
            url: snapshotURL,
            formatBadge: "JSON v1",
            licenseNote: "CC BY 4.0"
        )
    ]

    /// 离线内置精选快照（与 `docs/curated-catalog.json` 保持一致）。
    static let snapshotJSON = """
    {
      "version": 1,
      "name": "Desktop Video Curated (ESO CC BY 4.0)",
      "more": "https://www.eso.org/public/videos/",
      "license": "https://www.eso.org/public/outreach/copyright/",
      "wallpapers": [
        {
          "id": "eso-alma-timelapse-2",
          "type": "video",
          "title": "ALMA Milky Way Time-lapse II",
          "category": "cosmos",
          "resolution": "4K / 1080p",
          "author": "P. Horálek / ESO",
          "tags": ["cosmos", "space", "milky way", "alma", "stars", "night", "nature", "银河", "星空", "天文台", "宇宙"],
          "thumbnail": "https://www.eso.org/public/archives/videos/videoframe/timelapse_horalek_alma2.jpg",
          "variants": [
            { "label": "1080p H.264", "url": "https://www.eso.org/public/archives/videos/hd_1080p25_screen/timelapse_horalek_alma2.mp4" },
            { "label": "4K H.264", "url": "https://www.eso.org/public/archives/videos/ultra_hd/timelapse_horalek_alma2.mp4" }
          ],
          "source": "https://www.eso.org/public/videos/timelapse_horalek_alma2/",
          "license": "CC BY 4.0",
          "licenseURL": "https://creativecommons.org/licenses/by/4.0/"
        },
        {
          "id": "eso-alma-timelapse-4",
          "type": "video",
          "title": "ALMA Antennas Under the Stars IV",
          "category": "cosmos",
          "resolution": "4K / 1080p",
          "author": "P. Horálek / ESO",
          "tags": ["cosmos", "space", "stars", "observatory", "alma", "night", "nature", "星空", "夜空", "射电望远镜", "宇宙"],
          "thumbnail": "https://www.eso.org/public/archives/videos/videoframe/timelapse_horalek_alma4.jpg",
          "variants": [
            { "label": "1080p H.264", "url": "https://www.eso.org/public/archives/videos/hd_1080p25_screen/timelapse_horalek_alma4.mp4" },
            { "label": "4K H.264", "url": "https://www.eso.org/public/archives/videos/ultra_hd/timelapse_horalek_alma4.mp4" }
          ],
          "source": "https://www.eso.org/public/videos/timelapse_horalek_alma4/",
          "license": "CC BY 4.0",
          "licenseURL": "https://creativecommons.org/licenses/by/4.0/"
        },
        {
          "id": "eso-alma-timelapse-1",
          "type": "video",
          "title": "ALMA Night Sky Rotation I",
          "category": "cosmos",
          "resolution": "4K / 1080p",
          "author": "P. Horálek / ESO",
          "tags": ["cosmos", "space", "night", "timelapse", "alma", "stars", "星空", "延时", "宇宙"],
          "thumbnail": "https://www.eso.org/public/archives/videos/videoframe/timelapse_horalek_alma1.jpg",
          "variants": [
            { "label": "1080p H.264", "url": "https://www.eso.org/public/archives/videos/hd_1080p25_screen/timelapse_horalek_alma1.mp4" },
            { "label": "4K H.264", "url": "https://www.eso.org/public/archives/videos/ultra_hd/timelapse_horalek_alma1.mp4" }
          ],
          "source": "https://www.eso.org/public/videos/timelapse_horalek_alma1/",
          "license": "CC BY 4.0",
          "licenseURL": "https://creativecommons.org/licenses/by/4.0/"
        },
        {
          "id": "eso-alma-timelapse-3",
          "type": "video",
          "title": "Chajnantor Plateau Star Trails III",
          "category": "cosmos",
          "resolution": "4K / 1080p",
          "author": "P. Horálek / ESO",
          "tags": ["cosmos", "space", "desert", "plateau", "stars", "alma", "nature", "星轨", "高原", "自然", "宇宙"],
          "thumbnail": "https://www.eso.org/public/archives/videos/videoframe/timelapse_horalek_alma3.jpg",
          "variants": [
            { "label": "1080p H.264", "url": "https://www.eso.org/public/archives/videos/hd_1080p25_screen/timelapse_horalek_alma3.mp4" },
            { "label": "4K H.264", "url": "https://www.eso.org/public/archives/videos/ultra_hd/timelapse_horalek_alma3.mp4" }
          ],
          "source": "https://www.eso.org/public/videos/timelapse_horalek_alma3/",
          "license": "CC BY 4.0",
          "licenseURL": "https://creativecommons.org/licenses/by/4.0/"
        }
      ]
    }
    """

    static let offlineSnapshot: WallpaperSource? = {
        let data = Data(snapshotJSON.utf8)
        do {
            let source = try WallpaperSource.loadFromData(data, sourceURL: snapshotURL)
            dlog("Loaded bundled curated catalog snapshot with \(source.items.count) item(s)")
            return source
        } catch {
            errorLog("Failed parsing bundled curated catalog snapshot: \(error.localizedDescription)")
            return nil
        }
    }()

    /// 计算某个订阅媒体变体在本地托管下载目录中的目标路径。
    static func localDestination(for variantURL: URL, directory: URL? = SourceTransfer.directory) -> URL? {
        guard let directory else { return nil }
        let ext = variantURL.pathExtension.lowercased()
        return directory.appendingPathComponent(SourceTransfer.urlDigest(for: variantURL)).appendingPathExtension(ext)
    }

    /// 在当前及默认托管下载目录中查找已下载的订阅媒体文件（切换下载目录后仍可识别）。
    static func existingLocalFile(for variantURL: URL) -> URL? {
        var candidates = [variantURL]
        // 切换 ESO 档案地址后继续识别旧版按 CDN 地址保存的文件。
        let archive = "https://www.eso.org/public/archives/videos/"
        if variantURL.absoluteString.hasPrefix(archive),
           variantURL.lastPathComponent.hasPrefix("timelapse_horalek_alma"),
           let legacy = URL(string: variantURL.absoluteString
                .replacingOccurrences(of: archive, with: "https://cdn.eso.org/videos/")
                .replacingOccurrences(of: "/hd_1080p25_screen/", with: "/hd_and_apple/")) {
            candidates.append(legacy)
        }
        for root in DownloadStorageManager.allManagedRoots {
            let directory = root.appendingPathComponent("Subscriptions", isDirectory: true)
            for url in candidates {
                if let file = localDestination(for: url, directory: directory),
                   FileManager.default.fileExists(atPath: file.path) { return file }
            }
        }
        return nil
    }
}
