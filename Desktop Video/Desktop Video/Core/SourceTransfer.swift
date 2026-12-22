import AVFoundation
import CryptoKit
import Foundation
import ImageIO

/// 单次受限传输：无 Cookie / 凭据，仅允许最多 3 次 HTTPS 安全重定向，支持断点续传、镜像回退与 SHA-256 校验。
final class SourceTransfer: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    static var managedRoot: URL? { DownloadStorageManager.downloadsRoot }
    static var directory: URL? {
        managedRoot?.appendingPathComponent("Subscriptions", isDirectory: true)
    }
    static var resumeDirectory: URL? {
        managedRoot?.appendingPathComponent("Resume", isDirectory: true)
    }

    private static let maxRedirects = 3

    private let limit: Int64
    private let report: @Sendable (Double) -> Void
    private let lock = NSLock()
    private var redirectCount = 0
    private var downloadedFile: URL?
    private var continuation: CheckedContinuation<TransferOutcome, Error>?
    private var activeTask: URLSessionDownloadTask?
    private var resumeSaved = false

    private enum TransferOutcome {
        case finished(file: URL, response: HTTPURLResponse)
    }

    private struct TransferFailure: Error {
        let underlying: Error
        let resumeData: Data?
        let statusCode: Int?
    }

    private init(limit: Int64, report: @escaping @Sendable (Double) -> Void = { _ in }) {
        self.limit = limit
        self.report = report
        super.init()
        dlog("Prepared capped subscription transfer (limit=\(limit))")
    }

    // MARK: - 断点续传文件

    static func urlDigest(for url: URL) -> String {
        SHA256.hash(data: Data(url.absoluteString.utf8))
            .prefix(12)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    static func resumeFileURL(for url: URL, resumeDirectory: URL? = resumeDirectory) -> URL? {
        resumeDirectory?.appendingPathComponent(urlDigest(for: url)).appendingPathExtension("resume")
    }

    /// 检查给定 URL 是否存在尚未完成的断点续传数据。
    static func hasPartialDownload(for url: URL, resumeDirectory: URL? = resumeDirectory) -> Bool {
        guard let file = resumeFileURL(for: url, resumeDirectory: resumeDirectory) else { return false }
        let exists = FileManager.default.fileExists(atPath: file.path)
        if exists { dlog("Found partial download resume data for \(url.host ?? "")") }
        return exists
    }

    static func clearPartialDownload(for url: URL, resumeDirectory: URL? = resumeDirectory) {
        guard let file = resumeFileURL(for: url, resumeDirectory: resumeDirectory) else { return }
        if FileManager.default.fileExists(atPath: file.path) {
            try? FileManager.default.removeItem(at: file)
            dlog("Cleared partial download resume data for \(url.lastPathComponent)")
        }
    }

    private static func saveResumeData(_ data: Data, for url: URL, resumeDirectory: URL?) {
        guard !data.isEmpty, let dir = resumeDirectory,
              let file = resumeFileURL(for: url, resumeDirectory: dir) else { return }
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try data.write(to: file, options: .atomic)
            dlog("Saved resume data (\(data.count) bytes) for \(url.lastPathComponent)")
        } catch {
            errorLog("Failed to save resume data for \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }

    private static func loadResumeData(for url: URL, resumeDirectory: URL?) -> Data? {
        guard let file = resumeFileURL(for: url, resumeDirectory: resumeDirectory),
              let data = try? Data(contentsOf: file), !data.isEmpty else { return nil }
        return data
    }

    // MARK: - URLSessionDownloadDelegate

    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        guard let target = request.url, WallpaperSource.https(target.absoluteString) != nil else {
            dlog("Rejected non-HTTPS or unsafe subscription redirect")
            completionHandler(nil)
            return
        }
        let hops: Int = lock.withLock {
            redirectCount += 1
            return redirectCount
        }
        guard hops <= Self.maxRedirects else {
            dlog("Rejected subscription redirect exceeding \(Self.maxRedirects) hops")
            completionHandler(nil)
            return
        }
        dlog("Allowing safe HTTPS redirect #\(hops) to \(target.host ?? "")")
        completionHandler(request)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        let manager = FileManager.default
        let staged = manager.temporaryDirectory
            .appendingPathComponent("dv-transfer-\(UUID().uuidString)")
        do {
            try manager.moveItem(at: location, to: staged)
            lock.withLock { downloadedFile = staged }
            dlog("Subscription transfer finished writing temporary file")
        } catch {
            errorLog("Failed moving downloaded temp file: \(error.localizedDescription)")
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite expected: Int64) {
        if totalBytesWritten > limit || expected > limit {
            dlog("Subscription exceeds size limit (\(limit) bytes)")
            downloadTask.cancel()
        } else if expected > 0 {
            report(min(1, Double(totalBytesWritten) / Double(expected)))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let (cont, file) = lock.withLock { () -> (CheckedContinuation<TransferOutcome, Error>?, URL?) in
            let current = continuation
            continuation = nil
            let moved = downloadedFile
            downloadedFile = nil
            activeTask = nil
            return (current, moved)
        }
        guard let cont else {
            if let file { try? FileManager.default.removeItem(at: file) }
            return
        }
        let http = task.response as? HTTPURLResponse
        if let error {
            if let file { try? FileManager.default.removeItem(at: file) }
            let nsError = error as NSError
            let resume = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
            cont.resume(throwing: TransferFailure(underlying: error, resumeData: resume, statusCode: http?.statusCode))
            return
        }
        guard let http, let file else {
            if let file { try? FileManager.default.removeItem(at: file) }
            cont.resume(throwing: TransferFailure(underlying: URLError(.badServerResponse), resumeData: nil, statusCode: http?.statusCode))
            return
        }
        cont.resume(returning: .finished(file: file, response: http))
    }

    private func cancelTask(saveResume: Bool, for url: URL, resumeDirectory: URL?) {
        let task = lock.withLock { activeTask }
        guard let task else { return }
        if saveResume {
            task.cancel { [weak self] data in
                guard let self, let data, !data.isEmpty else { return }
                let shouldSave = self.lock.withLock {
                    if self.resumeSaved { return false }
                    self.resumeSaved = true
                    return true
                }
                if shouldSave {
                    Self.saveResumeData(data, for: url, resumeDirectory: resumeDirectory)
                }
            }
        } else {
            task.cancel()
        }
    }

    private func fetch(_ url: URL,
                       configuration baseConfig: URLSessionConfiguration = .ephemeral,
                       resumeData: Data? = nil,
                       saveResumeOnCancel: Bool = false,
                       resumeDirectory: URL? = nil) async throws -> URL {
        dlog("Fetching subscription resource from \(url.host ?? "") (resuming=\(resumeData != nil))")
        guard WallpaperSource.https(url.absoluteString) != nil else { throw URLError(.badURL) }
        let config = (baseConfig.copy() as? URLSessionConfiguration) ?? .ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 20
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        defer { session.invalidateAndCancel() }

        let outcome: TransferOutcome
        do {
            outcome = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { cont in
                    let task: URLSessionDownloadTask
                    if let resumeData {
                        task = session.downloadTask(withResumeData: resumeData)
                    } else {
                        task = session.downloadTask(with: url)
                    }
                    lock.withLock {
                        continuation = cont
                        activeTask = task
                    }
                    if Task.isCancelled { task.cancel() }
                    task.resume()
                }
            } onCancel: { [weak self] in
                self?.cancelTask(saveResume: saveResumeOnCancel, for: url, resumeDirectory: resumeDirectory)
            }
        } catch let failure as TransferFailure {
            if saveResumeOnCancel, let data = failure.resumeData {
                let shouldSave = lock.withLock {
                    if resumeSaved { return false }
                    resumeSaved = true
                    return true
                }
                if shouldSave {
                    Self.saveResumeData(data, for: url, resumeDirectory: resumeDirectory)
                }
            }
            throw failure
        }

        switch outcome {
        case .finished(let temp, let response):
            let status = response.statusCode
            guard status == 200 || status == 206 else {
                try? FileManager.default.removeItem(at: temp)
                throw TransferFailure(underlying: URLError(.badServerResponse), resumeData: nil, statusCode: status)
            }
            let size = (try? temp.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 0, Int64(size) <= limit else {
                try? FileManager.default.removeItem(at: temp)
                throw URLError(.badServerResponse)
            }
            return temp
        }
    }

    // MARK: - 公开入口

    static func previewImage(_ url: URL, configuration: URLSessionConfiguration = .ephemeral) async throws -> CGImage {
        dlog("Loading bounded preview from \(url.host ?? "")")
        try Task.checkCancellation()
        let transfer = SourceTransfer(limit: 5 * 1024 * 1024)
        let file = try await transfer.fetch(url, configuration: configuration)
        defer { try? FileManager.default.removeItem(at: file) }
        try Task.checkCancellation()
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 800,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw URLError(.cannotDecodeContentData) }
        return image
    }

    static func index(_ url: URL, configuration: URLSessionConfiguration = .ephemeral) async throws -> Data {
        dlog("Reading subscription JSON from \(url.host ?? "")")
        let transfer = SourceTransfer(limit: 2 * 1024 * 1024)
        let file: URL
        do {
            file = try await transfer.fetch(url, configuration: configuration)
        } catch let failure as TransferFailure {
            throw failure.underlying
        }
        defer { try? FileManager.default.removeItem(at: file) }
        return try Data(contentsOf: file)
    }

    static func download(_ url: URL,
                         type: String,
                         directory: URL? = directory,
                         configuration: URLSessionConfiguration = .ephemeral,
                         mirrors: [URL] = [],
                         expectedSHA256: String? = nil,
                         resumable: Bool = true,
                         resumeDirectory: URL? = resumeDirectory,
                         report: @escaping @Sendable (Double) -> Void) async throws -> URL {
        dlog("Downloading subscription \(type) from \(url.host ?? "") (mirrors=\(mirrors.count), resumable=\(resumable))")
        guard let directory, ["video", "image"].contains(type) else { throw URLError(.badURL) }
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let digest = urlDigest(for: url)
        let ext = url.pathExtension.lowercased()
        let output = directory.appendingPathComponent(digest).appendingPathExtension(ext)
        if manager.fileExists(atPath: output.path) {
            do {
                try await validate(output, type: type)
                if let expectedSHA256 { try verifySHA256(output, expected: expectedSHA256) }
                clearPartialDownload(for: url, resumeDirectory: resumeDirectory)
                return output
            } catch {
                dlog("Existing cached download failed validation; re-downloading \(output.lastPathComponent)")
                try? manager.removeItem(at: output)
            }
        }

        let limit: Int64 = type == "video" ? 1_073_741_824 : 41_943_040
        let candidates = [url] + mirrors.filter { $0 != url && WallpaperSource.https($0.absoluteString) != nil }
        var lastError: Error = URLError(.cannotLoadFromNetwork)

        for (index, candidate) in candidates.enumerated() {
            try Task.checkCancellation()
            let canResume = resumable && (index == 0)
            let savedResume = canResume ? loadResumeData(for: candidate, resumeDirectory: resumeDirectory) : nil
            let temp: URL
            do {
                temp = try await fetchWithResumeFallback(
                    candidate, limit: limit, configuration: configuration,
                    resumeData: savedResume, resumable: canResume,
                    resumeDirectory: resumeDirectory, report: report
                )
            } catch {
                let unwrapped = (error as? TransferFailure)?.underlying ?? error
                if Task.isCancelled || (unwrapped as? URLError)?.code == .cancelled {
                    throw CancellationError()
                }
                errorLog("Candidate #\(index + 1) (\(candidate.host ?? "")) failed: \(unwrapped.localizedDescription)")
                lastError = unwrapped
                continue
            }

            let staged = manager.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(ext)
            do {
                try manager.moveItem(at: temp, to: staged)
                defer { try? manager.removeItem(at: staged) }
                try await validate(staged, type: type)
                if let expectedSHA256 {
                    try verifySHA256(staged, expected: expectedSHA256)
                }
                try Task.checkCancellation()
                if manager.fileExists(atPath: output.path) {
                    try manager.removeItem(at: output)
                }
                try manager.moveItem(at: staged, to: output)
                clearPartialDownload(for: candidate, resumeDirectory: resumeDirectory)
                clearPartialDownload(for: url, resumeDirectory: resumeDirectory)
                dlog("Successfully saved validated \(type) to \(output.lastPathComponent)")
                return output
            } catch {
                try? manager.removeItem(at: temp)
                if Task.isCancelled || error is CancellationError { throw CancellationError() }
                lastError = error
                errorLog("Validation failed for candidate #\(index + 1): \(error.localizedDescription)")
            }
        }
        throw lastError
    }

    private static func fetchWithResumeFallback(_ url: URL,
                                                limit: Int64,
                                                configuration: URLSessionConfiguration,
                                                resumeData: Data?,
                                                resumable: Bool,
                                                resumeDirectory: URL?,
                                                report: @escaping @Sendable (Double) -> Void) async throws -> URL {
        if let resumeData {
            do {
                return try await SourceTransfer(limit: limit, report: report).fetch(
                    url, configuration: configuration, resumeData: resumeData,
                    saveResumeOnCancel: resumable, resumeDirectory: resumeDirectory
                )
            } catch let failure as TransferFailure {
                let isCancel = Task.isCancelled || (failure.underlying as? URLError)?.code == .cancelled
                if isCancel { throw failure }
                dlog("Resume attempt failed (status=\(failure.statusCode ?? -1)); clearing partial data and retrying fresh")
                clearPartialDownload(for: url, resumeDirectory: resumeDirectory)
            }
        }
        return try await SourceTransfer(limit: limit, report: report).fetch(
            url, configuration: configuration, resumeData: nil,
            saveResumeOnCancel: resumable, resumeDirectory: resumeDirectory
        )
    }

    // MARK: - 完整性与媒体校验

    /// 流式计算文件 SHA-256 并与期望十六进制字符串（大小写不敏感）比对。
    static func sha256Hex(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = (try? handle.read(upToCount: 1_048_576)) ?? Data()
            if chunk.isEmpty { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    static func verifySHA256(_ file: URL, expected: String) throws {
        let trimmed = expected.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return }
        let actual = try sha256Hex(of: file)
        guard actual == trimmed else {
            errorLog("SHA-256 mismatch for \(file.lastPathComponent): expected \(trimmed), got \(actual)")
            throw URLError(.cannotDecodeContentData)
        }
        dlog("SHA-256 verified for \(file.lastPathComponent)")
    }

    static func validate(_ file: URL, type: String) async throws {
        dlog("Validating subscription \(type)")
        if type == "video" {
            let asset = AVURLAsset(url: file, options: [
                AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue
            ])
            guard try await asset.load(.isPlayable), try await !asset.loadTracks(withMediaType: .video).isEmpty else {
                throw URLError(.cannotDecodeContentData)
            }
        } else {
            guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
                  let format = CGImageSourceGetType(source) as String?,
                  ["public.jpeg", "public.png", "com.compuserve.gif"].contains(format),
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = props[kCGImagePropertyPixelWidth] as? Int,
                  let height = props[kCGImagePropertyPixelHeight] as? Int,
                  (1...16384).contains(width), (1...16384).contains(height), width * height <= 64_000_000,
                  CGImageSourceGetStatus(source) == .statusComplete else {
                throw URLError(.cannotDecodeContentData)
            }
        }
    }
}
