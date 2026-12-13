import Foundation

enum ExtractorError: LocalizedError {
    case invalidURL
    case unsupportedOrPrivate
    case networkFailure(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid URL"
        case .unsupportedOrPrivate:
            return "Could not extract public media streams from this link."
        case .networkFailure(let detail):
            return detail
        }
    }
}

final class MediaExtractorService {
    static let shared = MediaExtractorService()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 30
        config.httpShouldSetCookies = true
        config.httpCookieAcceptPolicy = .always
        return URLSession(configuration: config)
    }()

    private static let mobileUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private static let desktopUserAgent =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    private init() {}

    func analyze(rawInput: String) async throws -> AnalyzedMedia {
        let cleaned = extractFirstURLString(from: rawInput)
        guard let url = URL(string: cleaned),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw ExtractorError.invalidURL
        }

        let platform = MediaPlatform.detect(from: cleaned)
        switch platform {
        case .youtube:
            return try await extractYouTube(url: url)
        case .tiktok:
            if let media = try? await extractTikTok(url: url) { return media }
            if let sniffed = await WebKitMediaSniffer.shared.sniff(url: url, platform: .tiktok) { return sniffed }
            throw ExtractorError.unsupportedOrPrivate
        case .instagram:
            if let media = try? await extractInstagram(url: url) { return media }
            if let sniffed = await WebKitMediaSniffer.shared.sniff(url: url, platform: .instagram) { return sniffed }
            throw ExtractorError.unsupportedOrPrivate
        case .facebook:
            if let media = try? await extractFacebook(url: url) { return media }
            if let sniffed = await WebKitMediaSniffer.shared.sniff(url: url, platform: .facebook) { return sniffed }
            throw ExtractorError.unsupportedOrPrivate
        case .direct:
            return try await extractDirectMedia(url: url)
        case .other:
            if let media = try? await extractDirectOrGenericWeb(url: url) { return media }
            if let sniffed = await WebKitMediaSniffer.shared.sniff(url: url, platform: .other) { return sniffed }
            throw ExtractorError.unsupportedOrPrivate
        }
    }

    func extractFirstURLString(from text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
            if let match = detector.firstMatch(in: trimmed, options: [], range: range),
               let url = match.url {
                return url.absoluteString
            }
        }
        return trimmed
    }

    // MARK: - YouTube (On-Device InnerTube API)

    private func extractYouTube(url: URL) async throws -> AnalyzedMedia {
        guard let videoID = parseYouTubeVideoID(from: url) else {
            throw ExtractorError.invalidURL
        }

        struct ClientProfile {
            let clientName: String
            let clientVersion: String
            let userAgent: String
            let headerClientName: String
            let deviceMake: String?
            let deviceModel: String?
            let osName: String?
            let osVersion: String?
        }

        let profiles: [ClientProfile] = [
            ClientProfile(
                clientName: "ANDROID_VR",
                clientVersion: "1.60.19",
                userAgent: "com.google.android.apps.youtube.vr.oculus/1.60.19 (Linux; U; Android 12L; eureka-user Build/SQ3A.220605.009.A1) gzip",
                headerClientName: "28",
                deviceMake: "Oculus",
                deviceModel: "Quest 3",
                osName: "Android",
                osVersion: "12L"
            ),
            ClientProfile(
                clientName: "IOS",
                clientVersion: "19.45.4",
                userAgent: "com.google.ios.youtube/19.45.4 (iPhone11,8; U; CPU iOS 18_0 like Mac OS X;)",
                headerClientName: "5",
                deviceMake: "Apple",
                deviceModel: "iPhone11,8",
                osName: "iPhone",
                osVersion: "18.0.0.22A3354"
            ),
            ClientProfile(
                clientName: "ANDROID",
                clientVersion: "19.45.38",
                userAgent: "com.google.android.youtube/19.45.38 (Linux; U; Android 14) gzip",
                headerClientName: "3",
                deviceMake: "Google",
                deviceModel: "Pixel 8",
                osName: "Android",
                osVersion: "14"
            )
        ]

        for profile in profiles {
            if let media = try? await fetchInnerTube(
                videoID: videoID,
                sourceURL: url.absoluteString,
                clientName: profile.clientName,
                clientVersion: profile.clientVersion,
                userAgent: profile.userAgent,
                headerClientName: profile.headerClientName,
                deviceMake: profile.deviceMake,
                deviceModel: profile.deviceModel,
                osName: profile.osName,
                osVersion: profile.osVersion
            ), !media.formats.isEmpty {
                return media
            }
        }

        throw ExtractorError.unsupportedOrPrivate
    }

    private func parseYouTubeVideoID(from url: URL) -> String? {
        let host = (url.host ?? "").lowercased()
        let pathComponents = url.pathComponents.filter { $0 != "/" }

        if host.contains("youtu.be"), let first = pathComponents.first, first.count >= 11 {
            return String(first.prefix(11))
        }
        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let v = components.queryItems?.first(where: { $0.name == "v" })?.value,
           v.count >= 11 {
            return String(v.prefix(11))
        }
        if pathComponents.count >= 2 {
            let prefix = pathComponents[0].lowercased()
            if prefix == "shorts" || prefix == "embed" || prefix == "live" || prefix == "v" {
                let candidate = pathComponents[1]
                if candidate.count >= 11 {
                    return String(candidate.prefix(11))
                }
            }
        }
        return nil
    }

    // MARK: - TikTok (On-Device HTML Rehydration + Fallback)

    private func extractTikTok(url: URL) async throws -> AnalyzedMedia {
        var req = URLRequest(url: url)
        req.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("en-US,en;q=0.9,ar;q=0.8", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await session.data(for: req)
        let finalURL = response.url ?? url
        let html = String(data: data, encoding: .utf8) ?? ""

        // Try parsing __UNIVERSAL_DATA_FOR_REHYDRATION__ script JSON
        if let jsonString = extractScriptJSON(from: html, id: "__UNIVERSAL_DATA_FOR_REHYDRATION__"),
           let jsonData = jsonString.data(using: .utf8),
           let root = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any],
           let defaultScope = root["__DEFAULT_SCOPE__"] as? [String: Any],
           let videoDetail = defaultScope["webapp.video-detail"] as? [String: Any],
           let itemInfo = videoDetail["itemInfo"] as? [String: Any],
           let itemStruct = itemInfo["itemStruct"] as? [String: Any] {

            let videoId = (itemStruct["id"] as? String) ?? finalURL.lastPathComponent
            let desc = (itemStruct["desc"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let authorDict = itemStruct["author"] as? [String: Any]
            let authorName = (authorDict?["nickname"] as? String)
                ?? (authorDict?["uniqueId"] as? String)
                ?? "TikTok"
            let title = desc.isEmpty ? "TikTok — \(authorName)" : desc

            let videoDict = itemStruct["video"] as? [String: Any]
            let duration = videoDict?["duration"] as? Int
            let coverStr = (videoDict?["cover"] as? String) ?? (videoDict?["originCover"] as? String)
            let thumbURL = coverStr.flatMap { URL(string: $0) }
            let height = (videoDict?["height"] as? Int) ?? 720

            let cookies = HTTPCookieStorage.shared.cookies(for: finalURL) ?? []
            let cookieHeader = HTTPCookie.requestHeaderFields(with: cookies)["Cookie"]
            var headers: [String: String] = [
                "User-Agent": Self.mobileUserAgent,
                "Referer": "https://www.tiktok.com/"
            ]
            if let cookieHeader = cookieHeader, !cookieHeader.isEmpty {
                headers["Cookie"] = cookieHeader
            }

            var formats: [MediaFormatOption] = []
            if let playAddr = videoDict?["playAddr"] as? String, let streamURL = URL(string: playAddr) {
                formats.append(MediaFormatOption(
                    id: "tt_video_hd",
                    label: "MP4 • \(min(height, 1080))p",
                    resolutionHeight: min(height, 1080),
                    kind: .video,
                    fileExtension: "mp4",
                    estimatedBytes: nil,
                    streamURL: streamURL,
                    audioStreamURL: nil,
                    isHLS: false,
                    httpHeaders: headers
                ))
            }
            if let downloadAddr = videoDict?["downloadAddr"] as? String,
               let dlURL = URL(string: downloadAddr),
               formats.first?.streamURL != dlURL {
                formats.append(MediaFormatOption(
                    id: "tt_video_alt",
                    label: "MP4 • Standard",
                    resolutionHeight: 720,
                    kind: .video,
                    fileExtension: "mp4",
                    estimatedBytes: nil,
                    streamURL: dlURL,
                    audioStreamURL: nil,
                    isHLS: false,
                    httpHeaders: headers
                ))
            }
            if let musicDict = itemStruct["music"] as? [String: Any],
               let playUrl = musicDict["playUrl"] as? String,
               let audioURL = URL(string: playUrl) {
                formats.append(MediaFormatOption(
                    id: "tt_audio",
                    label: "Audio • M4A / MP3",
                    resolutionHeight: 0,
                    kind: .audio,
                    fileExtension: "mp3",
                    estimatedBytes: nil,
                    streamURL: audioURL,
                    audioStreamURL: nil,
                    isHLS: false,
                    httpHeaders: headers
                ))
            }

            if !formats.isEmpty {
                return AnalyzedMedia(
                    id: "tiktok:\(videoId)",
                    sourceURL: finalURL.absoluteString,
                    canonicalKey: "tiktok:\(videoId)",
                    title: title,
                    author: authorName,
                    durationSeconds: duration,
                    thumbnailURL: thumbURL,
                    platform: .tiktok,
                    formats: formats
                )
            }
        }

        // Fallback: check generic og:video / HTML5 video tags from the loaded HTML
        if let fallback = parseHTMLMedia(html: html, finalURL: finalURL, platform: .tiktok) {
            return fallback
        }

        throw ExtractorError.unsupportedOrPrivate
    }

    // MARK: - Instagram (GraphQL + Embed + HTML Fallback)

    private func extractInstagram(url: URL) async throws -> AnalyzedMedia {
        // Resolve short links if any (e.g. instagr.am / share links)
        var resolvedURL = url
        if url.absoluteString.lowercased().contains("/share/") || (url.host ?? "").lowercased().contains("instagr.am") {
            var headReq = URLRequest(url: url)
            headReq.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
            if let (_, resp) = try? await session.data(for: headReq), let final = resp.url {
                resolvedURL = final
            }
        }

        let shortcode = parseInstagramShortcode(from: resolvedURL)
        let headers = ["User-Agent": Self.desktopUserAgent, "Referer": "https://www.instagram.com/"]

        // 1. Try Instagram GraphQL (PolarisLoggedOutDesktopWWWPostRootContentQuery & xdt_shortcode_media)
        if let sc = shortcode {
            if let gqlMedia = try? await fetchInstagramGraphQL(shortcode: sc, sourceURL: resolvedURL.absoluteString, headers: headers) {
                return gqlMedia
            }
            if let embedMedia = try? await fetchInstagramEmbed(shortcode: sc, sourceURL: resolvedURL.absoluteString, headers: headers) {
                return embedMedia
            }
        }

        // 2. Fallback: raw HTML scraping
        var req = URLRequest(url: resolvedURL)
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue("navigate", forHTTPHeaderField: "Sec-Fetch-Mode")
        req.setValue("document", forHTTPHeaderField: "Sec-Fetch-Dest")

        let (data, response) = try await session.data(for: req)
        let finalURL = response.url ?? resolvedURL
        let html = String(data: data, encoding: .utf8) ?? ""

        if let media = parseMetaVideoHTML(
            html: html,
            finalURL: finalURL,
            platform: .instagram,
            defaultTitle: "Instagram Video",
            defaultAuthor: "Instagram",
            headers: headers
        ) {
            return media
        }

        throw ExtractorError.unsupportedOrPrivate
    }

    private func parseInstagramShortcode(from url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        let prefixes: Set<String> = ["p", "reel", "reels", "tv"]
        for i in 0..<parts.count {
            if prefixes.contains(parts[i].lowercased()), i + 1 < parts.count {
                let candidate = parts[i + 1]
                if !candidate.isEmpty { return candidate }
            }
        }
        return nil
    }

    private func instagramShortcodeToMediaID(_ shortcode: String) -> String? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        let clean = shortcode.count > 28 ? String(shortcode.dropLast(28)) : shortcode
        var digits: [Int] = [0]
        for ch in clean {
            guard let val = alphabet.firstIndex(of: ch) else { return nil }
            var carry = val
            for i in 0..<digits.count {
                let prod = digits[i] * 64 + carry
                digits[i] = prod % 10
                carry = prod / 10
            }
            while carry > 0 {
                digits.append(carry % 10)
                carry /= 10
            }
        }
        return digits.reversed().map(String.init).joined()
    }

    private func fetchInstagramGraphQL(shortcode: String, sourceURL: String, headers: [String: String]) async throws -> AnalyzedMedia? {
        guard let endpoint = URL(string: "https://www.instagram.com/graphql/query") else { return nil }

        var queries: [(docID: String, variables: String)] = [
            ("8845758582119845", "{\"shortcode\":\"\(shortcode)\"}")
        ]
        if let mediaID = instagramShortcodeToMediaID(shortcode) {
            queries.insert(("27130156389949648", "{\"media_id\":\"\(mediaID)\"}"), at: 0)
        }

        for q in queries {
            var req = URLRequest(url: endpoint)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
            req.setValue("936619743392459", forHTTPHeaderField: "X-IG-App-ID")
            req.setValue("359341", forHTTPHeaderField: "X-ASBD-ID")
            req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
            req.setValue("https://www.instagram.com/", forHTTPHeaderField: "Referer")

            var comps = URLComponents()
            comps.queryItems = [
                URLQueryItem(name: "variables", value: q.variables),
                URLQueryItem(name: "doc_id", value: q.docID)
            ]
            req.httpBody = comps.percentEncodedQuery?.data(using: .utf8)

            guard let (data, resp) = try? await session.data(for: req),
                  let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  let rawText = String(data: data, encoding: .utf8) else {
                continue
            }

            let videoURLs = extractJSONVideoURLs(from: rawText)
            if !videoURLs.isEmpty {
                let thumbURL = extractJSONImageURL(from: rawText)
                var formats = buildVideoFormats(from: videoURLs, prefix: "ig", headers: headers)
                if let first = videoURLs.first {
                    formats.append(MediaFormatOption(
                        id: "ig_audio_extract",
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
                return AnalyzedMedia(
                    id: "instagram:\(shortcode)",
                    sourceURL: sourceURL,
                    canonicalKey: "instagram:\(shortcode)",
                    title: "Instagram Reel (\(shortcode))",
                    author: "Instagram",
                    durationSeconds: nil,
                    thumbnailURL: thumbURL,
                    platform: .instagram,
                    formats: formats
                )
            }
        }
        return nil
    }

    private func fetchInstagramEmbed(shortcode: String, sourceURL: String, headers: [String: String]) async throws -> AnalyzedMedia? {
        guard let embedURL = URL(string: "https://www.instagram.com/p/\(shortcode)/embed/captioned/") else { return nil }
        var req = URLRequest(url: embedURL)
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        let (data, _) = try await session.data(for: req)
        let html = String(data: data, encoding: .utf8) ?? ""
        return parseMetaVideoHTML(
            html: html,
            finalURL: URL(string: sourceURL) ?? embedURL,
            platform: .instagram,
            defaultTitle: "Instagram Reel (\(shortcode))",
            defaultAuthor: "Instagram",
            headers: headers
        )
    }

    // MARK: - Facebook (Reels, Watch, Share Links — HD & SD On-Device)

    private func extractFacebook(url: URL) async throws -> AnalyzedMedia {
        // Normalize m.facebook.com -> www.facebook.com for richer desktop JSON payload
        var targetURL = url
        if var comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let host = comps.host?.lowercased(),
           host == "m.facebook.com" || host == "mbasic.facebook.com" {
            comps.host = "www.facebook.com"
            if let rebuilt = comps.url { targetURL = rebuilt }
        }

        let desktopChromeUA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

        var req = URLRequest(url: targetURL)
        req.setValue(desktopChromeUA, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")
        req.setValue("navigate", forHTTPHeaderField: "Sec-Fetch-Mode")
        req.setValue("none", forHTTPHeaderField: "Sec-Fetch-Site")
        req.setValue("document", forHTTPHeaderField: "Sec-Fetch-Dest")
        req.setValue("?1", forHTTPHeaderField: "Sec-Fetch-User")

        let (data, response) = try await session.data(for: req)
        let finalURL = response.url ?? targetURL
        let html = String(data: data, encoding: .utf8) ?? ""
        let headers = ["User-Agent": desktopChromeUA, "Referer": "https://www.facebook.com/"]

        if let media = parseMetaVideoHTML(
            html: html,
            finalURL: finalURL,
            platform: .facebook,
            defaultTitle: "Facebook Video",
            defaultAuthor: "Facebook",
            headers: headers
        ) {
            return media
        }

        throw ExtractorError.unsupportedOrPrivate
    }

    private func parseMetaVideoHTML(
        html: String,
        finalURL: URL,
        platform: MediaPlatform,
        defaultTitle: String,
        defaultAuthor: String,
        headers: [String: String]
    ) -> AnalyzedMedia? {
        let hdKeys = ["browser_native_hd_url", "playable_url_quality_hd", "hd_src_no_ratelimit", "hd_src"]
        let sdKeys = ["browser_native_sd_url", "playable_url", "sd_src_no_ratelimit", "sd_src", "video_url"]

        var hdURLs: [URL] = []
        var sdURLs: [URL] = []

        for key in hdKeys {
            for u in extractEscapedKeyURLs(from: html, key: key) where !hdURLs.contains(u) {
                hdURLs.append(u)
            }
        }
        for key in sdKeys {
            for u in extractEscapedKeyURLs(from: html, key: key) where !hdURLs.contains(u) && !sdURLs.contains(u) {
                sdURLs.append(u)
            }
        }

        // Also check og:video meta tags
        for prop in ["og:video:secure_url", "og:video:url", "og:video"] {
            if let val = extractMetaContent(from: html, property: prop),
               let u = URL(string: decodeHTMLEntities(val)),
               !hdURLs.contains(u), !sdURLs.contains(u) {
                sdURLs.append(u)
            }
        }

        var formats: [MediaFormatOption] = []
        if let hd = hdURLs.first {
            formats.append(MediaFormatOption(
                id: "\(platform.rawValue)_hd",
                label: "MP4 • HD (1080p / 720p)",
                resolutionHeight: 1080,
                kind: .video,
                fileExtension: "mp4",
                estimatedBytes: nil,
                streamURL: hd,
                audioStreamURL: nil,
                isHLS: hd.pathExtension.lowercased() == "m3u8",
                httpHeaders: headers
            ))
        }
        if let sd = sdURLs.first {
            formats.append(MediaFormatOption(
                id: "\(platform.rawValue)_sd",
                label: hdURLs.isEmpty ? "MP4 • Best Quality" : "MP4 • SD (480p)",
                resolutionHeight: hdURLs.isEmpty ? 720 : 480,
                kind: .video,
                fileExtension: "mp4",
                estimatedBytes: nil,
                streamURL: sd,
                audioStreamURL: nil,
                isHLS: sd.pathExtension.lowercased() == "m3u8",
                httpHeaders: headers
            ))
        }

        guard !formats.isEmpty else { return nil }

        if let firstVideo = formats.first?.streamURL {
            formats.append(MediaFormatOption(
                id: "\(platform.rawValue)_audio",
                label: "M4A • Extract Audio",
                resolutionHeight: 0,
                kind: .audio,
                fileExtension: "m4a",
                estimatedBytes: nil,
                streamURL: firstVideo,
                audioStreamURL: nil,
                isHLS: false,
                httpHeaders: headers
            ))
        }

        let rawTitle = extractMetaContent(from: html, property: "og:title")
            ?? extractMetaContent(from: html, property: "twitter:title")
            ?? extractHTMLTitle(from: html)
            ?? defaultTitle
        let title = decodeHTMLEntities(rawTitle).trimmingCharacters(in: .whitespacesAndNewlines)
        let thumbStr = extractMetaContent(from: html, property: "og:image")
        let thumbURL = thumbStr.flatMap { URL(string: decodeHTMLEntities($0)) }

        let keyPath = finalURL.path.isEmpty ? finalURL.absoluteString : finalURL.path
        return AnalyzedMedia(
            id: "\(platform.rawValue):\(keyPath)",
            sourceURL: finalURL.absoluteString,
            canonicalKey: "\(platform.rawValue):\(keyPath)",
            title: title.isEmpty ? defaultTitle : title,
            author: defaultAuthor,
            durationSeconds: nil,
            thumbnailURL: thumbURL,
            platform: platform,
            formats: formats
        )
    }

    private func extractEscapedKeyURLs(from text: String, key: String) -> [URL] {
        let escapedKey = NSRegularExpression.escapedPattern(for: key)
        let pattern = "\"\(escapedKey)\"\\s*:\\s*\"(https?:[^\"]+)\""
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let ns = text as NSString
        var results: [URL] = []
        for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 1 {
            let raw = unescapeJSONURL(ns.substring(with: m.range(at: 1)))
            if let u = URL(string: raw), !results.contains(u) {
                results.append(u)
            }
        }
        return results
    }

    private func extractJSONVideoURLs(from text: String) -> [URL] {
        var results: [URL] = []
        for key in ["video_url", "browser_native_hd_url", "playable_url_quality_hd", "playable_url"] {
            for u in extractEscapedKeyURLs(from: text, key: key) where !results.contains(u) {
                results.append(u)
            }
        }
        // Also scan video_versions[0].url entries
        let pattern = #""video_versions"\s*:\s*\[\s*\{[^}]*"url"\s*:\s*"(https?:[^"]+)""#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = text as NSString
            for m in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 1 {
                let raw = unescapeJSONURL(ns.substring(with: m.range(at: 1)))
                if let u = URL(string: raw), !results.contains(u) {
                    results.append(u)
                }
            }
        }
        return results
    }

    private func extractJSONImageURL(from text: String) -> URL? {
        for key in ["display_url", "thumbnail_src"] {
            if let first = extractEscapedKeyURLs(from: text, key: key).first {
                return first
            }
        }
        return nil
    }

    private func buildVideoFormats(from urls: [URL], prefix: String, headers: [String: String]) -> [MediaFormatOption] {
        urls.enumerated().map { idx, u in
            MediaFormatOption(
                id: "\(prefix)_v_\(idx)",
                label: idx == 0 ? "MP4 • Best Quality" : "MP4 • Stream \(idx + 1)",
                resolutionHeight: idx == 0 ? 1080 : 720,
                kind: .video,
                fileExtension: "mp4",
                estimatedBytes: nil,
                streamURL: u,
                audioStreamURL: nil,
                isHLS: u.pathExtension.lowercased() == "m3u8",
                httpHeaders: headers
            )
        }
    }

    private func unescapeJSONURL(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "\\u0025", with: "%")
            .replacingOccurrences(of: "\\u003d", with: "=")
            .replacingOccurrences(of: "\\u003D", with: "=")
            .replacingOccurrences(of: "\\u003c", with: "<")
            .replacingOccurrences(of: "\\u003e", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    // MARK: - Direct Media & Generic HTML5

    private func extractDirectMedia(url: URL) async throws -> AnalyzedMedia {
        var headReq = URLRequest(url: url)
        headReq.httpMethod = "HEAD"
        headReq.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")

        var contentLength: Int64?
        var mimeType: String = ""
        if let (_, resp) = try? await session.data(for: headReq),
           let http = resp as? HTTPURLResponse {
            if http.expectedContentLength > 0 {
                contentLength = http.expectedContentLength
            }
            mimeType = http.mimeType?.lowercased() ?? ""
        }

        let ext = url.pathExtension.lowercased()
        let isHLS = ext == "m3u8" || mimeType.contains("mpegurl")
        let isAudio = ["mp3", "m4a", "wav", "aac", "ogg"].contains(ext) || mimeType.hasPrefix("audio/")
        let fileExt = isHLS ? "mp4" : (ext.isEmpty ? (isAudio ? "m4a" : "mp4") : ext)
        let title = url.deletingPathExtension().lastPathComponent.removingPercentEncoding ?? "Direct Media"

        let headers = ["User-Agent": Self.mobileUserAgent]
        var formats: [MediaFormatOption] = [
            MediaFormatOption(
                id: "direct_primary",
                label: isHLS ? "HLS → MP4" : "\(fileExt.uppercased()) • Direct",
                resolutionHeight: isAudio ? 0 : 1080,
                kind: isAudio ? .audio : .video,
                fileExtension: fileExt,
                estimatedBytes: contentLength,
                streamURL: url,
                audioStreamURL: nil,
                isHLS: isHLS,
                httpHeaders: headers
            )
        ]

        if !isAudio && !isHLS {
            formats.append(MediaFormatOption(
                id: "direct_audio_extract",
                label: "M4A • Extract Audio",
                resolutionHeight: 0,
                kind: .audio,
                fileExtension: "m4a",
                estimatedBytes: nil,
                streamURL: url,
                audioStreamURL: nil,
                isHLS: false,
                httpHeaders: headers
            ))
        }

        return AnalyzedMedia(
            id: "direct:\(url.absoluteString)",
            sourceURL: url.absoluteString,
            canonicalKey: "direct:\(url.absoluteString)",
            title: title.isEmpty ? "Direct Media" : title,
            author: url.host ?? "Direct Link",
            durationSeconds: nil,
            thumbnailURL: nil,
            platform: .direct,
            formats: formats
        )
    }

    private func extractDirectOrGenericWeb(url: URL) async throws -> AnalyzedMedia {
        // First check HEAD to see if server serves video/audio directly without file extension
        var headReq = URLRequest(url: url)
        headReq.httpMethod = "HEAD"
        headReq.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        if let (_, resp) = try? await session.data(for: headReq),
           let http = resp as? HTTPURLResponse,
           let mime = http.mimeType?.lowercased(),
           (mime.hasPrefix("video/") || mime.hasPrefix("audio/") || mime.contains("mpegurl")) {
            return try await extractDirectMedia(url: resp.url ?? url)
        }

        // Otherwise load HTML and inspect OpenGraph / HTML5 video tags
        var req = URLRequest(url: url)
        req.setValue(Self.desktopUserAgent, forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        let finalURL = resp.url ?? url
        let html = String(data: data, encoding: .utf8) ?? ""

        if let media = parseHTMLMedia(html: html, finalURL: finalURL, platform: .other) {
            return media
        }
        throw ExtractorError.unsupportedOrPrivate
    }

    // MARK: - InnerTube Implementation

    private func fetchInnerTube(
        videoID: String,
        sourceURL: String,
        clientName: String,
        clientVersion: String,
        userAgent: String,
        headerClientName: String,
        deviceMake: String?,
        deviceModel: String?,
        osName: String?,
        osVersion: String?
    ) async throws -> AnalyzedMedia? {
        guard let endpoint = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false") else {
            return nil
        }

        var clientPayload: [String: Any] = [
            "clientName": clientName,
            "clientVersion": clientVersion,
            "hl": "en",
            "gl": "US"
        ]
        if let deviceMake { clientPayload["deviceMake"] = deviceMake }
        if let deviceModel { clientPayload["deviceModel"] = deviceModel }
        if let osName { clientPayload["osName"] = osName }
        if let osVersion { clientPayload["osVersion"] = osVersion }

        let body: [String: Any] = [
            "videoId": videoID,
            "context": ["client": clientPayload],
            "contentCheckOk": true,
            "racyCheckOk": true
        ]

        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue(headerClientName, forHTTPHeaderField: "X-YouTube-Client-Name")
        request.setValue(clientVersion, forHTTPHeaderField: "X-YouTube-Client-Version")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, resp) = try await session.data(for: request)
        guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            return nil
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if let playability = json["playabilityStatus"] as? [String: Any],
           let status = playability["status"] as? String,
           status != "OK" {
            return nil
        }

        let details = json["videoDetails"] as? [String: Any]
        let title = (details?["title"] as? String) ?? "YouTube Video"
        let author = (details?["author"] as? String) ?? "YouTube"
        let duration = (details?["lengthSeconds"] as? String).flatMap { Int($0) }
        var thumbURL: URL?
        if let thumbDict = details?["thumbnail"] as? [String: Any],
           let thumbs = thumbDict["thumbnails"] as? [[String: Any]],
           let lastUrl = thumbs.last?["url"] as? String {
            thumbURL = URL(string: lastUrl)
        }

        guard let streaming = json["streamingData"] as? [String: Any] else {
            return nil
        }

        let headers = ["User-Agent": userAgent]
        var formats: [MediaFormatOption] = []
        var seenHeights = Set<Int>()

        // 1. Muxed progressive streams (instant direct MP4 download!)
        if let progressive = streaming["formats"] as? [[String: Any]] {
            for entry in progressive {
                guard let urlStr = entry["url"] as? String,
                      let streamURL = URL(string: urlStr) else { continue }
                let mime = (entry["mimeType"] as? String ?? "").lowercased()
                guard mime.contains("mp4") else { continue }
                let height = (entry["height"] as? Int) ?? 360
                let size = (entry["contentLength"] as? String).flatMap { Int64($0) }
                let qualityLabel = (entry["qualityLabel"] as? String) ?? "\(height)p"

                if seenHeights.insert(height).inserted {
                    formats.append(MediaFormatOption(
                        id: "yt_mux_\(height)",
                        label: "MP4 • \(qualityLabel)",
                        resolutionHeight: height,
                        kind: .video,
                        fileExtension: "mp4",
                        estimatedBytes: size,
                        streamURL: streamURL,
                        audioStreamURL: nil,
                        isHLS: false,
                        httpHeaders: headers
                    ))
                }
            }
        }

        // 2. Adaptive streams (best M4A audio + H.264/MP4 high-res video muxed via AVFoundation!)
        var bestAudioURL: URL?
        var bestAudioBitrate = 0
        var bestAudioBytes: Int64?

        if let adaptive = streaming["adaptiveFormats"] as? [[String: Any]] {
            for entry in adaptive {
                guard let urlStr = entry["url"] as? String,
                      let streamURL = URL(string: urlStr) else { continue }
                let mime = (entry["mimeType"] as? String ?? "").lowercased()
                if mime.contains("audio/mp4") {
                    let bitrate = (entry["bitrate"] as? Int) ?? 0
                    if bitrate > bestAudioBitrate {
                        bestAudioBitrate = bitrate
                        bestAudioURL = streamURL
                        bestAudioBytes = (entry["contentLength"] as? String).flatMap { Int64($0) }
                    }
                }
            }

            if let audioURL = bestAudioURL {
                let kbps = max(64, bestAudioBitrate / 1000)
                formats.append(MediaFormatOption(
                    id: "yt_audio_m4a",
                    label: "M4A • \(kbps) kbps",
                    resolutionHeight: 0,
                    kind: .audio,
                    fileExtension: "m4a",
                    estimatedBytes: bestAudioBytes,
                    streamURL: audioURL,
                    audioStreamURL: nil,
                    isHLS: false,
                    httpHeaders: headers
                ))

                for entry in adaptive {
                    guard let urlStr = entry["url"] as? String,
                          let streamURL = URL(string: urlStr) else { continue }
                    let mime = (entry["mimeType"] as? String ?? "").lowercased()
                    // Prefer H.264 (avc1) MP4 so iPhone AVFoundation muxes losslessly with Passthrough!
                    guard mime.contains("video/mp4"), mime.contains("avc1") else { continue }
                    let height = (entry["height"] as? Int) ?? 0
                    guard height >= 480, height <= 1080 else { continue }
                    guard seenHeights.insert(height).inserted else { continue }

                    let vBytes = (entry["contentLength"] as? String).flatMap { Int64($0) }
                    let totalEst: Int64? = {
                        if let v = vBytes, let a = bestAudioBytes { return v + a }
                        return vBytes
                    }()
                    let qLabel = (entry["qualityLabel"] as? String) ?? "\(height)p"

                    formats.append(MediaFormatOption(
                        id: "yt_av_\(height)",
                        label: "MP4 • \(qLabel) (HD)",
                        resolutionHeight: height,
                        kind: .video,
                        fileExtension: "mp4",
                        estimatedBytes: totalEst,
                        streamURL: streamURL,
                        audioStreamURL: audioURL,
                        isHLS: false,
                        httpHeaders: headers
                    ))
                }
            }
        }

        // 3. HLS Manifest fallback
        if formats.filter({ $0.kind == .video }).isEmpty,
           let hlsStr = streaming["hlsManifestUrl"] as? String,
           let hlsURL = URL(string: hlsStr) {
            formats.append(MediaFormatOption(
                id: "yt_hls",
                label: "HLS → MP4 • Auto",
                resolutionHeight: 720,
                kind: .video,
                fileExtension: "mp4",
                estimatedBytes: nil,
                streamURL: hlsURL,
                audioStreamURL: nil,
                isHLS: true,
                httpHeaders: headers
            ))
        }

        // Sort videos highest resolution first, then audio
        formats.sort { lhs, rhs in
            if lhs.kind != rhs.kind { return lhs.kind == .video }
            return lhs.resolutionHeight > rhs.resolutionHeight
        }

        guard !formats.isEmpty else { return nil }

        return AnalyzedMedia(
            id: "youtube:\(videoID)",
            sourceURL: sourceURL,
            canonicalKey: "youtube:\(videoID)",
            title: title,
            author: author,
            durationSeconds: duration,
            thumbnailURL: thumbURL,
            platform: .youtube,
            formats: formats
        )
    }

    // MARK: - HTML Helpers

    private func parseHTMLMedia(html: String, finalURL: URL, platform: MediaPlatform) -> AnalyzedMedia? {
        let title = extractMetaContent(from: html, property: "og:title")
            ?? extractHTMLTitle(from: html)
            ?? finalURL.host
            ?? "Web Video"
        let thumbStr = extractMetaContent(from: html, property: "og:image")
        let thumbURL = thumbStr.flatMap { URL(string: decodeHTMLEntities($0), relativeTo: finalURL)?.absoluteURL }

        var candidateStrings: [String] = []
        for prop in ["og:video:secure_url", "og:video:url", "og:video", "twitter:player:stream"] {
            if let val = extractMetaContent(from: html, property: prop) {
                candidateStrings.append(decodeHTMLEntities(val))
            }
        }

        let tagPatterns = [
            #"<video[^>]+src=["']([^"']+)["']"#,
            #"<source[^>]+src=["']([^"']+)["']"#,
            #""contentUrl"\s*:\s*"(https?:[^"]+)""#
        ]
        for pattern in tagPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let ns = html as NSString
                for m in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 1 {
                    let s = decodeHTMLEntities(ns.substring(with: m.range(at: 1))).replacingOccurrences(of: "\\/", with: "/")
                    candidateStrings.append(s)
                }
            }
        }

        var uniqueURLs: [URL] = []
        for s in candidateStrings {
            if let u = URL(string: s, relativeTo: finalURL)?.absoluteURL,
               (u.scheme == "http" || u.scheme == "https"),
               !uniqueURLs.contains(u) {
                uniqueURLs.append(u)
            }
        }

        guard !uniqueURLs.isEmpty else { return nil }
        let headers = ["User-Agent": Self.mobileUserAgent, "Referer": finalURL.absoluteString]
        let formats = uniqueURLs.enumerated().map { idx, u -> MediaFormatOption in
            let ext = u.pathExtension.lowercased()
            let isHLS = ext == "m3u8"
            let fileExt = isHLS ? "mp4" : (ext.isEmpty ? "mp4" : ext)
            return MediaFormatOption(
                id: "web_\(idx)",
                label: isHLS ? "HLS → MP4" : "\(fileExt.uppercased()) • Stream \(idx + 1)",
                resolutionHeight: 720,
                kind: .video,
                fileExtension: fileExt,
                estimatedBytes: nil,
                streamURL: u,
                audioStreamURL: nil,
                isHLS: isHLS,
                httpHeaders: headers
            )
        }

        return AnalyzedMedia(
            id: "\(platform.rawValue):\(finalURL.absoluteString)",
            sourceURL: finalURL.absoluteString,
            canonicalKey: "\(platform.rawValue):\(finalURL.absoluteString)",
            title: decodeHTMLEntities(title),
            author: finalURL.host ?? "Web",
            durationSeconds: nil,
            thumbnailURL: thumbURL,
            platform: platform,
            formats: formats
        )
    }

    private func extractScriptJSON(from html: String, id: String) -> String? {
        let escapedId = NSRegularExpression.escapedPattern(for: id)
        let pattern = "<script[^>]*id=[\"']\(escapedId)[\"'][^>]*>([\\s\\S]*?)</script>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else {
            return nil
        }
        return ns.substring(with: match.range(at: 1))
    }

    private func extractMetaContent(from html: String, property: String) -> String? {
        let escaped = NSRegularExpression.escapedPattern(for: property)
        let patterns = [
            "<meta[^>]+(?:property|name)=[\"']\(escaped)[\"'][^>]+content=[\"']([^\"']+)[\"']",
            "<meta[^>]+content=[\"']([^\"']+)[\"'][^>]+(?:property|name)=[\"']\(escaped)[\"']"
        ]
        for pattern in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let ns = html as NSString
                if let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
                   match.numberOfRanges > 1 {
                    return ns.substring(with: match.range(at: 1))
                }
            }
        }
        return nil
    }

    private func extractHTMLTitle(from html: String) -> String? {
        let pattern = "<title[^>]*>([\\s\\S]*?)</title>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = html as NSString
        guard let match = regex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges > 1 else {
            return nil
        }
        return ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func decodeHTMLEntities(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }
}
