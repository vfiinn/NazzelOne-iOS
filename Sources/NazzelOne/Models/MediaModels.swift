import Foundation

enum MediaPlatform: String, Codable, CaseIterable {
    case youtube
    case tiktok
    case instagram
    case facebook
    case direct
    case other

    var displayName: String {
        switch self {
        case .youtube: return "YouTube"
        case .tiktok: return "TikTok"
        case .instagram: return "Instagram"
        case .facebook: return "Facebook"
        case .direct: return "Direct"
        case .other: return "Web"
        }
    }

    var systemImage: String {
        switch self {
        case .youtube: return "play.rectangle.fill"
        case .tiktok: return "music.note"
        case .instagram: return "camera.fill"
        case .facebook: return "play.tv.fill"
        case .direct: return "arrow.down.doc.fill"
        case .other: return "globe"
        }
    }

    static func detect(from urlString: String) -> MediaPlatform {
        let lower = urlString.lowercased()
        if lower.contains("youtube.com") || lower.contains("youtu.be") {
            return .youtube
        }
        if lower.contains("tiktok.com") {
            return .tiktok
        }
        if lower.contains("instagram.com") || lower.contains("instagr.am") {
            return .instagram
        }
        if lower.contains("facebook.com") || lower.contains("fb.watch") || lower.contains("fb.com") {
            return .facebook
        }
        let mediaExts = [".mp4", ".mov", ".m4v", ".m4a", ".mp3", ".wav", ".aac", ".m3u8"]
        if let url = URL(string: urlString) {
            let pathLower = url.path.lowercased()
            if mediaExts.contains(where: { pathLower.hasSuffix($0) }) {
                return .direct
            }
        }
        return .other
    }
}

enum MediaKind: String, Codable {
    case video
    case audio
}

enum DownloadStatus: String, Codable {
    case queued
    case downloading
    case processing
    case paused
    case completed
    case failed
}

struct MediaFormatOption: Identifiable, Codable, Hashable {
    let id: String
    let label: String
    let resolutionHeight: Int
    let kind: MediaKind
    let fileExtension: String
    let estimatedBytes: Int64?
    let streamURL: URL
    /// Optional separate audio stream URL when high-res video requires AVFoundation muxing.
    let audioStreamURL: URL?
    let isHLS: Bool
    let httpHeaders: [String: String]

    var formattedSize: String? {
        guard let bytes = estimatedBytes, bytes > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

struct AnalyzedMedia: Identifiable, Hashable {
    let id: String
    let sourceURL: String
    let canonicalKey: String
    let title: String
    let author: String
    let durationSeconds: Int?
    let thumbnailURL: URL?
    let platform: MediaPlatform
    let formats: [MediaFormatOption]

    var videoFormats: [MediaFormatOption] {
        formats.filter { $0.kind == .video }
    }

    var audioFormats: [MediaFormatOption] {
        formats.filter { $0.kind == .audio }
    }

    var formattedDuration: String? {
        guard let total = durationSeconds, total > 0 else { return nil }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}

struct DownloadRecord: Identifiable, Codable, Equatable {
    let id: UUID
    let sourceURL: String
    let canonicalKey: String
    var title: String
    var author: String
    var platform: MediaPlatform
    var kind: MediaKind
    var qualityLabel: String
    var fileExtension: String
    var thumbnailURLString: String?
    var streamURLString: String
    var audioStreamURLString: String?
    var isHLS: Bool
    var httpHeaders: [String: String]

    var status: DownloadStatus
    var progress: Double
    var downloadedBytes: Int64
    var totalBytes: Int64
    var speedBytesPerSecond: Double
    var etaSeconds: Int?
    var errorMessage: String?

    /// Relative filename inside Documents/NazzelOne/Media/
    var localFileName: String?
    var createdAt: Date
    var completedAt: Date?

    var formattedFileSize: String {
        let bytes = totalBytes > 0 ? totalBytes : downloadedBytes
        guard bytes > 0 else { return "—" }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var formattedSpeed: String {
        guard speedBytesPerSecond > 0 else { return "" }
        let str = ByteCountFormatter.string(fromByteCount: Int64(speedBytesPerSecond), countStyle: .file)
        return "\(str)/s"
    }

    var formattedETA: String {
        guard let eta = etaSeconds, eta > 0 else { return "" }
        if eta < 60 { return "\(eta)s" }
        let m = eta / 60
        let s = eta % 60
        return String(format: "%dm %02ds", m, s)
    }
}

struct AppNotificationItem: Identifiable, Codable, Equatable {
    let id: UUID
    let title: String
    let body: String
    let isError: Bool
    let createdAt: Date
    var isRead: Bool
}

enum AppThemeMode: String, Codable, CaseIterable {
    case system
    case light
    case dark
}

enum AppLanguage: String, Codable, CaseIterable {
    case ar
    case en
}

enum DefaultQualityPreference: String, Codable, CaseIterable {
    case best = "best"
    case p1080 = "1080p"
    case p720 = "720p"
    case p480 = "480p"
    case p360 = "360p"

    var targetHeight: Int {
        switch self {
        case .best: return 2160
        case .p1080: return 1080
        case .p720: return 720
        case .p480: return 480
        case .p360: return 360
        }
    }
}

struct AppSettings: Codable, Equatable {
    var themeMode: AppThemeMode = .system
    var language: AppLanguage = .ar
    var defaultQuality: DefaultQualityPreference = .p720
    var audioOnlyDefault: Bool = false
    var autoSaveToPhotos: Bool = false
    var concurrencyLimit: Int = 2
    var notificationsEnabled: Bool = true
}

enum DownloadFilterTab: CaseIterable {
    case all, active, completed, failed
}

enum LibraryFilterTab: CaseIterable {
    case all, video, audio
}

enum LibrarySortMode: CaseIterable {
    case newest, name, size
}
