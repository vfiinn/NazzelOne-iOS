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
            return try await extractTikTok(url: url)
        case .instagram:
            return try await extractInstagram(url: url)
        case .direct:
            return try await extractDirectMedia(url: url)
        case .other:
            return try await extractDirectOrGenericWeb(url: url)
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

    // MARK: - Instagram (On-Device Public Page Scraping)

    private func extractInstagram(url: URL) async throws -> AnalyzedMedia {
        var req = URLRequest(url: url)
        req.setValue(Self.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml", forHTTPHeaderField: "Accept")
        req.setValue("en-US,en;q=0.9", forHTTPHeaderField: "Accept-Language")

        let (data, response) = try await session.data(for: req)
        let finalURL = response.url ?? url
        let html = String(data: data, encoding: .utf8) ?? ""

        let title = extractMetaContent(from: html, property: "og:title")
            ?? extractMetaContent(from: html, property: "twitter:title")
            ?? "Instagram Video"
        let thumbStr = extractMetaContent(from: html, property: "og:image")
        let thumbURL = thumbStr.flatMap { URL(string: decodeHTMLEntities($0)) }

        var videoCandidates: [URL] = []
        if let ogVideo = extractMetaContent(from: html, property: "og:video")
            ?? extractMetaContent(from: html, property: "og:video:secure_url"),
           let u = URL(string: decodeHTMLEntities(ogVideo)) {
            videoCandidates.append(u)
        }

        // Also scan inline JSON `"video_url":"https:\/\/..."`
        let pattern = #""video_url"\s*:\s*"(https?:\\?/\\?/[^"]+)""#
        if let regex = try? NSRegularExpression(pattern: pattern) {
            let ns = html as NSString
            let matches = regex.matches(in: html, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                if m.numberOfRanges > 1 {
                    let raw = ns.substring(with: m.range(at: 1))
                        .replacingOccurrences(of: "\\/", with: "/")
                        .replacingOccurrences(of: "\\u0026", with: "&")
                    if let u = URL(string: raw), !videoCandidates.contains(u) {
                        videoCandidates.append(u)
                    }
                }
            }
        }

        guard !videoCandidates.isEmpty else {
            throw ExtractorError.unsupportedOrPrivate
        }

        let headers = ["User-Agent": Self.mobileUserAgent, "Referer": "https://www.instagram.com/"]
        var formats: [MediaFormatOption] = videoCandidates.enumerated().map { idx, streamURL in
            MediaFormatOption(
                id: "ig_video_\(idx)",
                label: idx == 0 ? "MP4 • Best Quality" : "MP4 • Stream \(idx + 1)",
                resolutionHeight: idx == 0 ? 1080 : 720,
                kind: .video,
                fileExtension: "mp4",
                estimatedBytes: nil,
                streamURL: streamURL,
                audioStreamURL: nil,
                isHLS: streamURL.pathExtension.lowercased() == "m3u8",
                httpHeaders: headers
            )
        }
        if let first = videoCandidates.first {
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
            id: "instagram:\(finalURL.path)",
            sourceURL: finalURL.absoluteString,
            canonicalKey: "instagram:\(finalURL.path)",
            title: decodeHTMLEntities(title),
            author: "Instagram",
            durationSeconds: nil,
            thumbnailURL: thumbURL,
            platform: .instagram,
            formats: formats
        )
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
