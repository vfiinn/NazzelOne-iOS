import Foundation
import SwiftUI
import UIKit
import WebKit

/// Runs an invisible real iOS Safari WebKit (WKWebView) session on-device to execute
/// site JavaScript (Instagram, Facebook, TikTok, generic web) and capture direct media URLs.
@MainActor
final class WebKitMediaSniffer: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    static let shared = WebKitMediaSniffer()

    private var webView: WKWebView?
    private var continuation: CheckedContinuation<AnalyzedMedia?, Never>?
    private var timeoutTask: Task<Void, Never>?

    private var currentSourceURL: URL?
    private var currentPlatform: MediaPlatform = .other
    private var capturedURLs: [URL] = []
    private var capturedTitle: String?
    private var capturedThumb: URL?
    private var hasFinished = false

    private static let handlerName = "nazzelSniffer"

    private static let snifferScript = """
    (function() {
        if (window.__nazzelSnifferInstalled) return;
        window.__nazzelSnifferInstalled = true;

        var seen = new Set();
        function emit(url, kind) {
            if (!url || typeof url !== 'string') return;
            url = url.replace(/\\\\\\//g, '/').replace(/\\\\u0026/g, '&').replace(/&amp;/g, '&');
            if (!url.startsWith('http://') && !url.startsWith('https://')) return;
            if (url.startsWith('blob:')) return;
            if (seen.has(url)) return;
            seen.add(url);
            try {
                var ogImg = document.querySelector('meta[property="og:image"]');
                var ogTitle = document.querySelector('meta[property="og:title"]');
                window.webkit.messageHandlers.nazzelSniffer.postMessage({
                    url: url,
                    kind: kind || 'video',
                    title: (ogTitle && ogTitle.content) || document.title || '',
                    thumb: (ogImg && ogImg.content) || ''
                });
            } catch (e) {}
        }

        function scanText(text) {
            if (!text || typeof text !== 'string' || text.length < 20) return;
            var keyPatterns = [
                /"browser_native_hd_url"\\s*:\\s*"(https?:[^"]+)"/g,
                /"playable_url_quality_hd"\\s*:\\s*"(https?:[^"]+)"/g,
                /"video_url"\\s*:\\s*"(https?:[^"]+)"/g,
                /"browser_native_sd_url"\\s*:\\s*"(https?:[^"]+)"/g,
                /"playable_url"\\s*:\\s*"(https?:[^"]+)"/g,
                /"playAddr"\\s*:\\s*"(https?:[^"]+)"/g,
                /"downloadAddr"\\s*:\\s*"(https?:[^"]+)"/g,
                /"video_versions"\\s*:\\s*\\[\\s*\\{[^\\}]*"url"\\s*:\\s*"(https?:[^"]+)"/g
            ];
            for (var i = 0; i < keyPatterns.length; i++) {
                var re = keyPatterns[i];
                var m;
                while ((m = re.exec(text)) !== null) {
                    emit(m[1], 'video');
                }
            }
            var mp4Re = /https?:(?:\\\\\\/|\\/){2}[^"'\\s<>\\\\]+?\\.mp4(?:\\?[^"'\\s<>\\\\]*)?/g;
            var mm;
            while ((mm = mp4Re.exec(text)) !== null) {
                emit(mm[0], 'video');
            }
        }

        var origFetch = window.fetch;
        if (origFetch) {
            window.fetch = function() {
                var p = origFetch.apply(this, arguments);
                p.then(function(resp) {
                    try {
                        var ct = (resp.headers && resp.headers.get('content-type')) || '';
                        if (ct.indexOf('video') !== -1 || resp.url.indexOf('.mp4') !== -1 || resp.url.indexOf('.m3u8') !== -1) {
                            emit(resp.url, 'video');
                        } else if (ct.indexOf('json') !== -1 || ct.indexOf('text') !== -1) {
                            resp.clone().text().then(scanText).catch(function(){});
                        }
                    } catch (e) {}
                }).catch(function(){});
                return p;
            };
        }

        var origOpen = XMLHttpRequest.prototype.open;
        var origSend = XMLHttpRequest.prototype.send;
        XMLHttpRequest.prototype.open = function(method, url) {
            this.__nazzelUrl = url;
            return origOpen.apply(this, arguments);
        };
        XMLHttpRequest.prototype.send = function() {
            this.addEventListener('load', function() {
                try {
                    if (this.responseType === '' || this.responseType === 'text') {
                        scanText(this.responseText);
                    }
                } catch (e) {}
            });
            return origSend.apply(this, arguments);
        };

        function scanDOM() {
            try {
                var vids = document.querySelectorAll('video, source');
                for (var i = 0; i < vids.length; i++) {
                    var el = vids[i];
                    var s = el.currentSrc || el.src || el.getAttribute('src');
                    if (s && !s.startsWith('blob:')) emit(s, 'video');
                }
                if (window.performance && performance.getEntriesByType) {
                    var entries = performance.getEntriesByType('resource');
                    for (var j = 0; j < entries.length; j++) {
                        var u = entries[j].name || '';
                        if (u.indexOf('.mp4') !== -1 || u.indexOf('.m3u8') !== -1 || u.indexOf('video/mp4') !== -1) {
                            emit(u, 'video');
                        }
                    }
                }
                var scripts = document.querySelectorAll('script[type="application/json"], script[id="__UNIVERSAL_DATA_FOR_REHYDRATION__"]');
                for (var k = 0; k < scripts.length; k++) {
                    scanText(scripts[k].textContent || '');
                }
            } catch (e) {}
        }

        setInterval(scanDOM, 700);
        setTimeout(scanDOM, 400);
    })();
    """

    private override init() {
        super.init()
    }

    func sniff(url: URL, platform: MediaPlatform, timeoutSeconds: Double = 11.0) async -> AnalyzedMedia? {
        cleanup()

        currentSourceURL = url
        currentPlatform = platform
        capturedURLs = []
        capturedTitle = nil
        capturedThumb = nil
        hasFinished = false

        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []

        let userContent = WKUserContentController()
        userContent.add(self, name: Self.handlerName)
        let script = WKUserScript(source: Self.snifferScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
        userContent.addUserScript(script)
        config.userContentController = userContent

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        wv.navigationDelegate = self
        wv.alpha = 0.01
        wv.isUserInteractionEnabled = false
        wv.customUserAgent =
            "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

        // Attach invisibly to active window so iOS WebKit executes JS & video loading without throttling
        if let scene = UIApplication.shared.connectedScenes.first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
           let window = scene.windows.first(where: { $0.isKeyWindow }) ?? scene.windows.first {
            window.addSubview(wv)
        }

        self.webView = wv

        return await withCheckedContinuation { cont in
            self.continuation = cont

            let req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
            wv.load(req)

            self.timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                await self?.finishWithCurrentCaptures()
            }
        }
    }

    // MARK: - WKScriptMessageHandler

    nonisolated func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.handlerName,
              let dict = message.body as? [String: Any],
              let urlStr = dict["url"] as? String else {
            return
        }
        let title = dict["title"] as? String
        let thumb = dict["thumb"] as? String

        Task { @MainActor in
            guard !self.hasFinished, let url = URL(string: urlStr) else { return }
            if let t = title, !t.isEmpty, self.capturedTitle == nil {
                self.capturedTitle = t
            }
            if let th = thumb, !th.isEmpty, self.capturedThumb == nil {
                self.capturedThumb = URL(string: th)
            }
            if !self.capturedURLs.contains(url) {
                self.capturedURLs.append(url)
            }
            // Give a brief 1.2s window to gather HD + SD variants, then finish quickly!
            if self.capturedURLs.count == 1 {
                self.timeoutTask?.cancel()
                self.timeoutTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                    await self?.finishWithCurrentCaptures()
                }
            }
        }
    }

    // MARK: - WKNavigationDelegate

    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        // Ignore cancellations/subframe errors; timeout will finalize cleanly
    }

    private func finishWithCurrentCaptures() async {
        guard !hasFinished else { return }
        hasFinished = true
        timeoutTask?.cancel()
        timeoutTask = nil

        let sourceURL = currentSourceURL
        let platform = currentPlatform
        let urls = capturedURLs
        let title = capturedTitle
        let thumb = capturedThumb

        var headers: [String: String] = [
            "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
        ]
        if let src = sourceURL {
            headers["Referer"] = src.absoluteString
            let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
            let matching = cookies.filter { cookie in
                guard let host = src.host?.lowercased() else { return false }
                let dom = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                return host == dom || host.hasSuffix(".\(dom)")
            }
            if let cookieHeader = HTTPCookie.requestHeaderFields(with: matching)["Cookie"], !cookieHeader.isEmpty {
                headers["Cookie"] = cookieHeader
            }
        }

        let cont = continuation
        continuation = nil
        cleanup()

        guard let sourceURL, !urls.isEmpty else {
            cont?.resume(returning: nil)
            return
        }

        // Prefer non-HLS direct MP4 streams first
        let sorted = urls.sorted { a, b in
            let aHLS = a.pathExtension.lowercased() == "m3u8"
            let bHLS = b.pathExtension.lowercased() == "m3u8"
            return !aHLS && bHLS
        }

        var formats: [MediaFormatOption] = sorted.prefix(4).enumerated().map { idx, u in
            let isHLS = u.pathExtension.lowercased() == "m3u8" || u.absoluteString.lowercased().contains(".m3u8")
            return MediaFormatOption(
                id: "wk_\(idx)",
                label: isHLS ? "HLS → MP4 • Stream \(idx + 1)" : (idx == 0 ? "MP4 • Best Quality" : "MP4 • Stream \(idx + 1)"),
                resolutionHeight: idx == 0 ? 1080 : 720,
                kind: .video,
                fileExtension: "mp4",
                estimatedBytes: nil,
                streamURL: u,
                audioStreamURL: nil,
                isHLS: isHLS,
                httpHeaders: headers
            )
        }

        if let first = sorted.first, !first.absoluteString.lowercased().contains(".m3u8") {
            formats.append(MediaFormatOption(
                id: "wk_audio",
                label: "M4A • Extract Audio",
                resolutionHeight: 0,
                kind: .audio,
                fileExtension: "m4a",
                estimatedBytes: nil,
                streamURL: first,
                audioStreamURL: nil,
                isHLS: false,
                httpHeaders: headers
            ))
        }

        let cleanTitle = (title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let displayTitle = cleanTitle.isEmpty ? "\(platform.displayName) Video" : cleanTitle

        let media = AnalyzedMedia(
            id: "\(platform.rawValue):\(sourceURL.path.isEmpty ? sourceURL.absoluteString : sourceURL.path)",
            sourceURL: sourceURL.absoluteString,
            canonicalKey: "\(platform.rawValue):\(sourceURL.path.isEmpty ? sourceURL.absoluteString : sourceURL.path)",
            title: displayTitle,
            author: platform.displayName,
            durationSeconds: nil,
            thumbnailURL: thumb,
            platform: platform,
            formats: formats
        )
        cont?.resume(returning: media)
    }

    private func cleanup() {
        timeoutTask?.cancel()
        timeoutTask = nil
        if let wv = webView {
            wv.stopLoading()
            wv.configuration.userContentController.removeScriptMessageHandler(forName: Self.handlerName)
            wv.removeFromSuperview()
        }
        webView = nil
    }
}

// MARK: - In-App Site Login Browser (Shares WKWebsiteDataStore cookies locally on-device)

struct WebLoginSheetView: View {
    let title: String
    let startURL: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            WebLoginRepresentable(url: startURL)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("OK") {
                            dismiss()
                        }
                        .font(.body.weight(.semibold))
                    }
                }
        }
    }
}

private struct WebLoginRepresentable: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let wv = WKWebView(frame: .zero, configuration: config)
        wv.load(URLRequest(url: url))
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
