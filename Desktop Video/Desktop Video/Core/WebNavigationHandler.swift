//
//  WebNavigationHandler.swift
//  desktop video
//
//  网页壁纸的导航代理与 UI 代理：处理加载完成 / 失败、内容进程崩溃、新窗口请求与权限请求
//

import WebKit

@MainActor
class WebNavigationHandler: NSObject, WKNavigationDelegate, WKUIDelegate {
    static let shared = WebNavigationHandler()

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        dlog("WebView finished loading: \(webView.url?.host ?? "unknown")")
        SharedWallpaperWindowManager.shared.applyWebSettings(for: webView)
    }

    /// 主框架导航提交：真实页面提交时由管理器清除「显示错误页」标记。
    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        SharedWallpaperWindowManager.shared.webDidCommitNavigation(webView)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleFailure(in: webView, error: error, provisional: false)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleFailure(in: webView, error: error, provisional: true)
    }

    /// 内容进程被系统回收（内存压力 / 崩溃）后页面会变成空白：交给管理器按退避重载。
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        errorLog("WebView content process terminated: \(webView.url?.host ?? "unknown")")
        SharedWallpaperWindowManager.shared.handleWebContentProcessTerminated(webView)
    }

    /// 限制离线壁纸包只能导航到自身的 `dv-wallpaper://` 资源（或错误页 `about:`），防止跳转到外网或本地 `file://`。
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction,
        decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void
    ) {
        let isOfflinePackage = webView.configuration.urlSchemeHandler(forURLScheme: WebWallpaperPackage.scheme) != nil
        if isOfflinePackage, let targetURL = navigationAction.request.url {
            let scheme = targetURL.scheme?.lowercased() ?? ""
            if scheme == "about" {
                decisionHandler(.allow)
                return
            }
            if scheme == WebWallpaperPackage.scheme {
                if let currentHost = webView.url?.host?.lowercased(),
                   let targetHost = targetURL.host?.lowercased(),
                   currentHost != targetHost {
                    dlog("blocked cross-package navigation from \(currentHost) to \(targetHost)")
                    decisionHandler(.cancel)
                    return
                }
                decisionHandler(.allow)
                return
            }
            dlog("blocked external navigation from offline package: \(targetURL.absoluteString)")
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    /// 无法在页面内显示的响应（下载等）直接取消，避免页面被替换或进入错误状态。
    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationResponse: WKNavigationResponse,
        decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void
    ) {
        if navigationResponse.isForMainFrame && !navigationResponse.canShowMIMEType {
            dlog("cancel non-displayable response: \(navigationResponse.response.mimeType ?? "unknown")")
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    /// 取消 / 被策略中断的导航不是真正的失败（用户连续点击、取消下载等），直接忽略；
    /// 其余错误交给管理器决定是否显示错误页并安排重试。
    private func handleFailure(in webView: WKWebView, error: Error, provisional: Bool) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            dlog("WebView navigation cancelled; ignored")
            return
        }
        if nsError.domain == WKErrorDomain && nsError.code == 102 {
            // WebKitErrorFrameLoadInterruptedByPolicyChange
            dlog("WebView navigation interrupted by policy change; ignored")
            return
        }
        errorLog("WebView \(provisional ? "provisional " : "")navigation failed: \(nsError.domain) \(nsError.code) \(error.localizedDescription)")
        SharedWallpaperWindowManager.shared.handleWebLoadFailure(webView, error: nsError)
    }

    /// 显示本地错误页（错误描述已做 HTML 转义）。baseURL 为 nil，页面 URL 为 about:blank；
    /// 调用方（SharedWallpaperWindowManager.handleWebLoadFailure）需先标记该屏「显示错误页」。
    func showErrorPage(in webView: WKWebView, error: Error) {
        let message = Self.htmlEscaped(error.localizedDescription)
        let title = Self.htmlEscaped(L("Failed to load"))
        let html = """
        <html><head><meta charset="utf-8"></head><body style="background:#1a1a1a;color:#aaa;display:flex;align-items:center;justify-content:center;height:100vh;margin:0;font-family:-apple-system,system-ui;">
        <div style="text-align:center">
        <h2 style="color:#fff">\(title)</h2>
        <p>\(message)</p>
        </div></body></html>
        """
        webView.loadHTMLString(html, baseURL: nil)
    }

    /// 转义 HTML 特殊字符，防止错误描述被当作标记解析。
    static func htmlEscaped(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.count)
        for ch in text {
            switch ch {
            case "&": result += "&amp;"
            case "<": result += "&lt;"
            case ">": result += "&gt;"
            case "\"": result += "&quot;"
            case "'": result += "&#39;"
            default: result.append(ch)
            }
        }
        return result
    }

    // MARK: - WKUIDelegate

    /// target=_blank / window.open：浏览模式下在同一视图中打开；壁纸模式下页面无法交互，忽略自动弹窗。
    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if webView.configuration.urlSchemeHandler(forURLScheme: WebWallpaperPackage.scheme) != nil {
            dlog("blocked popup from offline package: \(navigationAction.request.url?.absoluteString ?? "nil")")
            return nil
        }
        let browsing = SharedWallpaperWindowManager.shared.isBrowsing(webView)
        dlog("web popup request (browsing=\(browsing)): \(navigationAction.request.url?.absoluteString ?? "nil")")
        if browsing, navigationAction.targetFrame == nil, let url = navigationAction.request.url,
           ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
            webView.load(navigationAction.request)
        }
        return nil
    }

    /// 摄像头 / 麦克风请求一律拒绝：沙盒无相应权限，且提示框会挂在桌面层窗口上。
    func webView(
        _ webView: WKWebView,
        requestMediaCapturePermissionFor origin: WKSecurityOrigin,
        initiatedByFrame frame: WKFrameInfo,
        type: WKMediaCaptureType,
        decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void
    ) {
        dlog("deny media capture request from \(origin.host)")
        decisionHandler(.deny)
    }
}
