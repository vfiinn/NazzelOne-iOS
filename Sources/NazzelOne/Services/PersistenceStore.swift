import Foundation

final class PersistenceStore {
    static let shared = PersistenceStore()

    private let fileManager = FileManager.default
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    let rootDirectory: URL
    let mediaDirectory: URL
    let tempDirectory: URL
    private let recordsURL: URL
    private let notificationsURL: URL
    private let settingsURL: URL

    private init() {
        let docs = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        rootDirectory = docs.appendingPathComponent("NazzelOne", isDirectory: true)
        mediaDirectory = rootDirectory.appendingPathComponent("Media", isDirectory: true)
        tempDirectory = fileManager.temporaryDirectory.appendingPathComponent("NazzelOneTemp", isDirectory: true)
        recordsURL = rootDirectory.appendingPathComponent("downloads.json")
        notificationsURL = rootDirectory.appendingPathComponent("notifications.json")
        settingsURL = rootDirectory.appendingPathComponent("settings.json")

        try? fileManager.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: mediaDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
    }

    func localFileURL(for fileName: String) -> URL {
        mediaDirectory.appendingPathComponent(fileName)
    }

    func uniqueMediaFileURL(baseName: String, ext: String) -> URL {
        let sanitized = sanitizeFileName(baseName)
        let cleanExt = ext.trimmingCharacters(in: CharacterSet(charactersIn: ".")).isEmpty ? "mp4" : ext
        var candidate = mediaDirectory.appendingPathComponent("\(sanitized).\(cleanExt)")
        var counter = 2
        while fileManager.fileExists(atPath: candidate.path) {
            candidate = mediaDirectory.appendingPathComponent("\(sanitized) (\(counter)).\(cleanExt)")
            counter += 1
        }
        return candidate
    }

    func sanitizeFileName(_ raw: String) -> String {
        let illegal = CharacterSet(charactersIn: "/\\:?%*|\"<>#\n\r\t")
        let parts = raw.components(separatedBy: illegal).filter { !$0.isEmpty }
        let joined = parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmed = String(joined.prefix(80))
        return trimmed.isEmpty ? "Nazzel_\(Int(Date().timeIntervalSince1970))" : trimmed
    }

    func loadRecords() -> [DownloadRecord] {
        guard let data = try? Data(contentsOf: recordsURL),
              let items = try? decoder.decode([DownloadRecord].self, from: data) else {
            return []
        }
        return items
    }

    func saveRecords(_ records: [DownloadRecord]) {
        if let data = try? encoder.encode(records) {
            try? data.write(to: recordsURL, options: [.atomic])
        }
    }

    func loadNotifications() -> [AppNotificationItem] {
        guard let data = try? Data(contentsOf: notificationsURL),
              let items = try? decoder.decode([AppNotificationItem].self, from: data) else {
            return []
        }
        return items
    }

    func saveNotifications(_ items: [AppNotificationItem]) {
        if let data = try? encoder.encode(items) {
            try? data.write(to: notificationsURL, options: [.atomic])
        }
    }

    func loadSettings() -> AppSettings {
        guard let data = try? Data(contentsOf: settingsURL),
              let settings = try? decoder.decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return settings
    }

    func saveSettings(_ settings: AppSettings) {
        if let data = try? encoder.encode(settings) {
            try? data.write(to: settingsURL, options: [.atomic])
        }
    }

    func fileSize(for fileName: String) -> Int64 {
        let url = localFileURL(for: fileName)
        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values?.fileSize ?? 0)
    }

    func deleteMediaFile(named fileName: String) {
        let url = localFileURL(for: fileName)
        try? fileManager.removeItem(at: url)
    }

    func availableDiskSpaceString() -> String {
        let values = try? rootDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let bytes = values?.volumeAvailableCapacityForImportantUsage {
            return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
        return "—"
    }

    func cleanTempCache() {
        if let contents = try? fileManager.contentsOfDirectory(at: tempDirectory, includingPropertiesForKeys: nil) {
            for url in contents {
                try? fileManager.removeItem(at: url)
            }
        }
        URLCache.shared.removeAllCachedResponses()
    }
}
