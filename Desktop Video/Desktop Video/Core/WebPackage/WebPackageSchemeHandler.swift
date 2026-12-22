//
//  WebPackageSchemeHandler.swift
//  Desktop Video
//
//  为离线壁纸包提供 `dv-wallpaper://` 自定义协议响应（返回 HTTPURLResponse 与精确 MIME 类型，
//  以支持 ES Module 和同包 fetch），并提供阻止离线包外联网络的 WKContentRuleList。
//

import Foundation
import UniformTypeIdentifiers
import WebKit

final class WebPackageSchemeHandler: NSObject, WKURLSchemeHandler {
    static let offlineIsolationRuleIdentifier = "dv.offline-package.block-network.v1"

    let package: WebWallpaperPackage
    /// 是否允许社区包内联 `<script>`（默认关闭，仅在用户显式确认后开启；外联网络拦截始终开启）。
    let allowInlineScripts: Bool

    private let lock = NSLock()
    private var activeTasks = Set<ObjectIdentifier>()

    init(package: WebWallpaperPackage, allowInlineScripts: Bool = false) {
        self.package = package
        self.allowInlineScripts = allowInlineScripts
        super.init()
        dlog("scheme handler initialized for package '\(package.id)' (inlineScripts=\(allowInlineScripts))")
    }

    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let taskID = ObjectIdentifier(urlSchemeTask)
        registerTask(taskID)

        guard let url = urlSchemeTask.request.url else {
            finishTask(taskID, urlSchemeTask, with: NSError(domain: NSURLErrorDomain, code: NSURLErrorBadURL))
            return
        }

        guard let fileURL = package.resolveSafeFileURL(for: url) else {
            errorLog("scheme handler blocked or missing resource for package '\(package.id)': \(url.absoluteString)")
            finishTask(taskID, urlSchemeTask, with: NSError(
                domain: NSURLErrorDomain,
                code: NSURLErrorNoPermissionsToReadFile,
                userInfo: [NSLocalizedDescriptionKey: "Resource blocked or missing: \(url.path)"]
            ))
            return
        }

        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            errorLog("scheme handler failed reading \(fileURL.lastPathComponent): \(error.localizedDescription)")
            finishTask(taskID, urlSchemeTask, with: error)
            return
        }

        let mime = Self.mimeType(for: fileURL)
        let origin = "\(WebWallpaperPackage.scheme)://\(package.id)"
        let scriptSrc = allowInlineScripts ? "\(origin) 'unsafe-inline'" : origin
        let headers: [String: String] = [
            "Content-Type": mime,
            "Content-Length": "\(data.count)",
            "Access-Control-Allow-Origin": origin,
            "Content-Security-Policy": "default-src 'none'; script-src \(scriptSrc); style-src \(origin) 'unsafe-inline'; img-src \(origin) data: blob:; font-src \(origin) data:; media-src \(origin) data: blob:; connect-src \(origin) data: blob:; worker-src \(origin) blob:; base-uri 'none'; form-action 'none'",
            "Cache-Control": "no-store",
        ]

        guard let response = HTTPURLResponse(
            url: url,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        ) else {
            finishTask(taskID, urlSchemeTask, with: NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotParseResponse))
            return
        }

        guard consumeTaskIfActive(taskID) else {
            dlog("scheme handler task already stopped before response: \(fileURL.lastPathComponent)")
            return
        }
        urlSchemeTask.didReceive(response)
        urlSchemeTask.didReceive(data)
        urlSchemeTask.didFinish()
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        let taskID = ObjectIdentifier(urlSchemeTask)
        lock.lock()
        activeTasks.remove(taskID)
        lock.unlock()
    }

    // MARK: - 任务跟踪

    private func registerTask(_ id: ObjectIdentifier) {
        lock.lock()
        activeTasks.insert(id)
        lock.unlock()
    }

    private func consumeTaskIfActive(_ id: ObjectIdentifier) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return activeTasks.remove(id) != nil
    }

    private func finishTask(_ id: ObjectIdentifier, _ task: WKURLSchemeTask, with error: Error) {
        guard consumeTaskIfActive(id) else { return }
        task.didFailWithError(error)
    }

    // MARK: - MIME 类型

    static func mimeType(for fileURL: URL) -> String {
        let ext = fileURL.pathExtension.lowercased()
        switch ext {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs":    return "application/javascript; charset=utf-8"
        case "css":          return "text/css; charset=utf-8"
        case "json":         return "application/json; charset=utf-8"
        case "svg":          return "image/svg+xml"
        case "png":          return "image/png"
        case "jpg", "jpeg":  return "image/jpeg"
        case "webp":         return "image/webp"
        case "gif":          return "image/gif"
        case "woff":         return "font/woff"
        case "woff2":        return "font/woff2"
        case "ttf":          return "font/ttf"
        case "otf":          return "font/otf"
        case "wasm":         return "application/wasm"
        case "glsl", "vert", "frag", "txt":
            return "text/plain; charset=utf-8"
        case "mp4":          return "video/mp4"
        case "webm":         return "video/webm"
        case "mp3":          return "audio/mpeg"
        case "ogg":          return "audio/ogg"
        default:
            if let type = UTType(filenameExtension: ext), let preferred = type.preferredMIMEType {
                return preferred
            }
            return "application/octet-stream"
        }
    }

    // MARK: - 离线网络隔离规则

    /// 编译并返回禁止 `http` / `https` / `ws` / `wss` 外联请求的 `WKContentRuleList`。
    @MainActor
    static func compileOfflineIsolationRuleList() async -> WKContentRuleList? {
        let rules = """
        [
          {"trigger": {"url-filter": "^http://"}, "action": {"type": "block"}},
          {"trigger": {"url-filter": "^https://"}, "action": {"type": "block"}},
          {"trigger": {"url-filter": "^ws://"}, "action": {"type": "block"}},
          {"trigger": {"url-filter": "^wss://"}, "action": {"type": "block"}}
        ]
        """
        return await withCheckedContinuation { continuation in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: offlineIsolationRuleIdentifier,
                encodedContentRuleList: rules
            ) { list, error in
                if let error {
                    errorLog("failed to compile offline isolation rule list: \(error.localizedDescription)")
                    continuation.resume(returning: nil)
                } else {
                    dlog("compiled offline isolation rule list '\(offlineIsolationRuleIdentifier)'")
                    continuation.resume(returning: list)
                }
            }
        }
    }
}
