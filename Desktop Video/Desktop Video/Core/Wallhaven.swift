import Foundation
import ImageIO
import UniformTypeIdentifiers

enum Wallhaven {
    struct SearchOptions: Equatable, Sendable {
        enum Sorting: String, CaseIterable, Identifiable, Sendable {
            case toplist
            case relevance
            case dateAdded = "date_added"
            case random
            case views
            case favorites

            var id: String { rawValue }
        }

        enum Resolution: String, CaseIterable, Identifiable, Sendable {
            case any = ""
            case fhd = "1920x1080"
            case qhd = "2560x1440"
            case uhd = "3840x2160"

            var id: String { rawValue }
        }

        enum AspectRatio: String, CaseIterable, Identifiable, Sendable {
            case any = ""
            case r16x9 = "16x9"
            case r16x10 = "16x10"
            case r21x9 = "21x9"

            var id: String { rawValue }
        }

        var sorting: Sorting = .relevance
        var categories: String = "111" // general / anime / people
        var atleast: Resolution = .any
        var ratios: AspectRatio = .any

        var seed: String? = nil

        static let `default` = SearchOptions()
    }

    /// 生成 Wallhaven random 排序所需的 6 位随机种子（字母与数字）。
    static func makeRandomSeed() -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        var generator = SystemRandomNumberGenerator()
        let seed = String((0..<6).compactMap { _ in alphabet.randomElement(using: &generator) })
        dlog("Generated Wallhaven random seed \(seed)")
        return seed
    }

    struct Result: Decodable, Identifiable {
        struct Thumbnails: Decodable {
            let small: URL
            let large: URL?

            var preferred: URL { large ?? small }
        }

        let id: String
        let resolution: String
        let purity: String
        let category: String?
        let path: URL
        let thumbs: Thumbnails
        let file_size: Int
        let views: Int?
        let favorites: Int?

        var source: URL { URL(string: "https://wallhaven.cc/w/")!.appendingPathComponent(id) }
        var destination: URL? {
            Wallhaven.directory?.appendingPathComponent("wallhaven-\(id).\(path.pathExtension)")
        }
        /// 在当前及默认托管下载目录中查找已下载的文件（切换下载目录后仍可识别）。
        var existingLocalFile: URL? {
            let name = "wallhaven-\(id).\(path.pathExtension)"
            for root in DownloadStorageManager.allManagedRoots {
                let candidate = root.appendingPathComponent("Wallhaven", isDirectory: true).appendingPathComponent(name)
                if FileManager.default.fileExists(atPath: candidate.path) {
                    return candidate
                }
            }
            return nil
        }

        var isSupported: Bool {
            let thumbHostOK = thumbs.small.scheme == "https" && thumbs.small.host == "th.wallhaven.cc"
            let largeOK = thumbs.large.map { $0.scheme == "https" && $0.host == "th.wallhaven.cc" } ?? true
            return purity == "sfw" && id.range(of: "^[a-z0-9]{1,16}$", options: .regularExpression) != nil
                && path.scheme == "https" && path.host == "w.wallhaven.cc"
                && thumbHostOK && largeOK
                && ["jpg", "png"].contains(path.pathExtension)
                && (1...Wallhaven.maxBytes).contains(file_size)
        }
    }

    struct Page: Decodable {
        struct Meta: Decodable {
            let current_page, last_page: Int
            let seed: String?
        }
        let data: [Result]
        let meta: Meta
    }

    static var directory: URL? {
        DownloadStorageManager.downloadsRoot?.appendingPathComponent("Wallhaven", isDirectory: true)
    }
    private static let maxBytes = 40 * 1024 * 1024
    static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 90
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }()

    static func searchURL(_ query: String, page: Int) -> URL {
        searchURL(query, page: page, options: .default)
    }

    static func searchURL(_ query: String, page: Int, options: SearchOptions) -> URL {
        dlog("Preparing SFW wallpaper search, page \(page), sort=\(options.sorting.rawValue)")
        var components = URLComponents(string: "https://wallhaven.cc/api/v1/search")!
        var items: [URLQueryItem] = [
            URLQueryItem(name: "purity", value: "100"),
            URLQueryItem(name: "sorting", value: options.sorting.rawValue),
            URLQueryItem(name: "categories", value: options.categories),
            URLQueryItem(name: "page", value: String(max(1, page)))
        ]
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            items.insert(URLQueryItem(name: "q", value: query), at: 0)
        }
        if !options.atleast.rawValue.isEmpty {
            items.append(URLQueryItem(name: "atleast", value: options.atleast.rawValue))
        }
        if !options.ratios.rawValue.isEmpty {
            items.append(URLQueryItem(name: "ratios", value: options.ratios.rawValue))
        }
        if options.sorting == .random,
           let rawSeed = options.seed?.trimmingCharacters(in: .whitespacesAndNewlines),
           rawSeed.range(of: "^[a-zA-Z0-9]{6}$", options: .regularExpression) != nil {
            items.append(URLQueryItem(name: "seed", value: rawSeed))
        }
        components.queryItems = items
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url!
    }

    static func search(_ query: String, page: Int, session: URLSession = session) async throws -> Page {
        try await search(query, page: page, options: .default, session: session)
    }

    static func search(_ query: String, page: Int, options: SearchOptions, session: URLSession = session) async throws -> Page {
        dlog("Searching Wallhaven page \(page) sort=\(options.sorting.rawValue)")
        let (data, response) = try await session.data(from: searchURL(query, page: page, options: options))
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              http.mimeType == "application/json" else { throw URLError(.badServerResponse) }
        let result = try JSONDecoder().decode(Page.self, from: data)
        return Page(data: result.data.filter(\.isSupported), meta: result.meta)
    }

    static func validate(_ file: URL, for result: Result) throws {
        dlog("Checking Wallhaven image \(result.id)")
        let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize
        let type = result.path.pathExtension == "png" ? UTType.png : UTType.jpeg
        guard size == result.file_size, let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              CGImageSourceGetType(source) as String? == type.identifier,
              CGImageSourceGetStatus(source) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...16384).contains(width), (1...16384).contains(height), width * height <= 64_000_000
        else { throw URLError(.cannotDecodeContentData) }
    }

    static func download(_ item: Result, session: URLSession = session, directory: URL? = directory) async throws -> URL {
        dlog("Importing Wallhaven image \(item.id)")
        guard item.isSupported, let directory, let name = item.destination?.lastPathComponent else {
            throw URLError(.badURL)
        }
        let destination = directory.appendingPathComponent(name)
        let files = FileManager.default
        if files.fileExists(atPath: destination.path) {
            try validate(destination, for: item)
            return destination
        }
        let (file, response) = try await session.download(from: item.path)
        defer { if files.fileExists(atPath: file.path) { try? files.removeItem(at: file) } }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        try validate(file, for: item)
        try Task.checkCancellation()
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        try files.moveItem(at: file, to: destination)
        return destination
    }
}
