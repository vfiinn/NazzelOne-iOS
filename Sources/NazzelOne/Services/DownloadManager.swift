import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class DownloadManager: NSObject, ObservableObject {
    static let shared = DownloadManager()

    @Published var records: [DownloadRecord] = []
    @Published var notifications: [AppNotificationItem] = []
    @Published var settings: AppSettings {
        didSet {
            store.saveSettings(settings)
            pumpQueue()
        }
    }
    @Published var toastMessage: String?

    private let store = PersistenceStore.shared
    private var urlSession: URLSession!

    private var activeTasks: [UUID: URLSessionDownloadTask] = [:]
    private var taskToRecordID: [Int: UUID] = [:]
    private var resumeDataMap: [UUID: Data] = [:]
    private var activeHLSTasks: [UUID: Task<Void, Never>] = [:]
    private var speedTrackers: [UUID: (lastBytes: Int64, lastTime: Date)] = [:]

    var l10n: L10n {
        L10n(isArabic: settings.language == .ar)
    }

    var unreadNotificationsCount: Int {
        notifications.filter { !$0.isRead }.count
    }

    var activeDownloads: [DownloadRecord] {
        records.filter { $0.status == .downloading || $0.status == .queued || $0.status == .processing }
    }

    var completedDownloads: [DownloadRecord] {
        records.filter { $0.status == .completed }
    }

    var completedVideosCount: Int {
        completedDownloads.filter { $0.kind == .video }.count
    }

    var completedAudiosCount: Int {
        completedDownloads.filter { $0.kind == .audio }.count
    }

    private override init() {
        self.settings = PersistenceStore.shared.loadSettings()
        super.init()

        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 6
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 3600
        self.urlSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)

        var loaded = store.loadRecords()
        // Any download interrupted when app closed becomes paused/retryable cleanly
        for idx in loaded.indices {
            if loaded[idx].status == .downloading || loaded[idx].status == .queued || loaded[idx].status == .processing {
                loaded[idx].status = .paused
                loaded[idx].speedBytesPerSecond = 0
                loaded[idx].etaSeconds = nil
            }
        }
        self.records = loaded
        self.notifications = store.loadNotifications()
        requestNotificationPermissionIfNeeded()
    }

    func showToast(_ message: String) {
        toastMessage = message
        Task {
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            if toastMessage == message {
                toastMessage = nil
            }
        }
    }

    func findExistingCompletedDownload(for canonicalKey: String) -> DownloadRecord? {
        records.first {
            $0.canonicalKey == canonicalKey &&
            $0.status == .completed &&
            $0.localFileName != nil &&
            FileManager.default.fileExists(atPath: store.localFileURL(for: $0.localFileName!).path)
        }
    }

    func fileURL(for record: DownloadRecord) -> URL? {
        guard let name = record.localFileName else { return nil }
        let url = store.localFileURL(for: name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    @discardableResult
    func enqueue(media: AnalyzedMedia, format: MediaFormatOption) -> DownloadRecord {
        let record = DownloadRecord(
            id: UUID(),
            sourceURL: media.sourceURL,
            canonicalKey: media.canonicalKey,
            title: media.title,
            author: media.author,
            platform: media.platform,
            kind: format.kind,
            qualityLabel: format.label,
            fileExtension: format.fileExtension,
            thumbnailURLString: media.thumbnailURL?.absoluteString,
            streamURLString: format.streamURL.absoluteString,
            audioStreamURLString: format.audioStreamURL?.absoluteString,
            isHLS: format.isHLS,
            httpHeaders: format.httpHeaders,
            status: .queued,
            progress: 0,
            downloadedBytes: 0,
            totalBytes: format.estimatedBytes ?? 0,
            speedBytesPerSecond: 0,
            etaSeconds: nil,
            errorMessage: nil,
            localFileName: nil,
            createdAt: Date(),
            completedAt: nil
        )

        records.insert(record, at: 0)
        persistRecords()
        addNotification(title: l10n.statusDownloading, body: record.title, isError: false)
        pumpQueue()
        return record
    }

    func pauseDownload(id: UUID) {
        if let hlsTask = activeHLSTasks.removeValue(forKey: id) {
            hlsTask.cancel()
        }
        if let task = activeTasks.removeValue(forKey: id) {
            taskToRecordID.removeValue(forKey: task.taskIdentifier)
            task.cancel { [weak self] data in
                Task { @MainActor in
                    if let data { self?.resumeDataMap[id] = data }
                }
            }
        }
        speedTrackers.removeValue(forKey: id)
        updateRecord(id: id) { rec in
            rec.status = .paused
            rec.speedBytesPerSecond = 0
            rec.etaSeconds = nil
        }
        pumpQueue()
    }

    func resumeOrRetryDownload(id: UUID) {
        updateRecord(id: id) { rec in
            rec.status = .queued
            rec.errorMessage = nil
        }
        pumpQueue()
    }

    func cancelDownload(id: UUID) {
        if let hlsTask = activeHLSTasks.removeValue(forKey: id) {
            hlsTask.cancel()
        }
        if let task = activeTasks.removeValue(forKey: id) {
            taskToRecordID.removeValue(forKey: task.taskIdentifier)
            task.cancel()
        }
        resumeDataMap.removeValue(forKey: id)
        speedTrackers.removeValue(forKey: id)
        updateRecord(id: id) { rec in
            rec.status = .failed
            rec.speedBytesPerSecond = 0
            rec.etaSeconds = nil
            rec.errorMessage = l10n.actionCancel
        }
        pumpQueue()
    }

    func deleteRecord(id: UUID, deleteFile: Bool) {
        if let hlsTask = activeHLSTasks.removeValue(forKey: id) {
            hlsTask.cancel()
        }
        if let task = activeTasks.removeValue(forKey: id) {
            taskToRecordID.removeValue(forKey: task.taskIdentifier)
            task.cancel()
        }
        resumeDataMap.removeValue(forKey: id)
        speedTrackers.removeValue(forKey: id)

        if deleteFile, let rec = records.first(where: { $0.id == id }), let name = rec.localFileName {
            store.deleteMediaFile(named: name)
        }
        records.removeAll { $0.id == id }
        persistRecords()
        pumpQueue()
    }

    func markAllNotificationsRead() {
        for idx in notifications.indices {
            notifications[idx].isRead = true
        }
        store.saveNotifications(notifications)
    }

    func clearNotifications() {
        notifications.removeAll()
        store.saveNotifications(notifications)
    }

    func saveToPhotos(record: DownloadRecord) {
        guard let url = fileURL(for: record) else { return }
        Task {
            do {
                try await AVMediaProcessor.shared.saveVideoToPhotos(fileURL: url)
                showToast(l10n.savedToPhotosSuccess)
            } catch {
                showToast(error.localizedDescription)
            }
        }
    }

    // MARK: - Queue Scheduler

    private func pumpQueue() {
        let limit = max(1, min(5, settings.concurrencyLimit))
        let runningCount = activeTasks.count + activeHLSTasks.count
        guard runningCount < limit else { return }

        let slots = limit - runningCount
        let queued = records.filter { $0.status == .queued }.suffix(slots)

        for rec in queued {
            startDownload(for: rec)
        }
    }

    private func startDownload(for record: DownloadRecord) {
        guard let streamURL = URL(string: record.streamURLString) else {
            markFailed(id: record.id, message: l10n.errorInvalidUrl)
            return
        }

        if record.isHLS {
            startHLSDownload(record: record, hlsURL: streamURL)
            return
        }

        updateRecord(id: record.id) { rec in
            rec.status = .downloading
            rec.errorMessage = nil
        }
        speedTrackers[record.id] = (record.downloadedBytes, Date())

        let task: URLSessionDownloadTask
        if let resumeData = resumeDataMap.removeValue(forKey: record.id) {
            task = urlSession.downloadTask(withResumeData: resumeData)
        } else {
            var request = URLRequest(url: streamURL)
            for (k, v) in record.httpHeaders {
                request.setValue(v, forHTTPHeaderField: k)
            }
            task = urlSession.downloadTask(with: request)
        }

        activeTasks[record.id] = task
        taskToRecordID[task.taskIdentifier] = record.id
        task.resume()
    }

    private func startHLSDownload(record: DownloadRecord, hlsURL: URL) {
        updateRecord(id: record.id) { rec in
            rec.status = .downloading
            rec.errorMessage = nil
        }

        let id = record.id
        let destination = store.uniqueMediaFileURL(baseName: record.title, ext: "mp4")
        let headers = record.httpHeaders

        let hlsTask = Task {
            do {
                try await AVMediaProcessor.shared.exportHLSStream(
                    hlsURL: hlsURL,
                    headers: headers,
                    outputURL: destination
                ) { [weak self] progress in
                    Task { @MainActor in
                        self?.updateRecord(id: id) { rec in
                            rec.progress = min(max(progress, 0), 1)
                        }
                    }
                }
                await finishRecordSuccess(id: id, finalURL: destination)
            } catch is CancellationError {
                // Handled by pause/cancel
            } catch {
                markFailed(id: id, message: error.localizedDescription)
            }
            activeHLSTasks.removeValue(forKey: id)
            pumpQueue()
        }
        activeHLSTasks[id] = hlsTask
    }

    // MARK: - Post-processing & Completion

    private func handlePrimaryDownloadFinished(recordID: UUID, tempFileURL: URL) {
        let stagedURL = tempFileURL

        Task { @MainActor in
            guard let record = self.records.first(where: { $0.id == recordID }) else {
                try? FileManager.default.removeItem(at: stagedURL)
                return
            }

            let destination = self.store.uniqueMediaFileURL(baseName: record.title, ext: record.fileExtension)

            // Case 1: High-res YouTube adaptive video requiring separate audio download + AVFoundation muxing
            if let audioStr = record.audioStreamURLString, let audioStreamURL = URL(string: audioStr) {
                self.updateRecord(id: recordID) { rec in
                    rec.status = .processing
                    rec.progress = 0.92
                    rec.speedBytesPerSecond = 0
                    rec.etaSeconds = nil
                }

                do {
                    var audioReq = URLRequest(url: audioStreamURL)
                    for (k, v) in record.httpHeaders {
                        audioReq.setValue(v, forHTTPHeaderField: k)
                    }
                    let (audioTemp, _) = try await URLSession.shared.download(for: audioReq)
                    let stagedAudio = self.store.tempDirectory.appendingPathComponent("\(recordID.uuidString)_audio.m4a")
                    try? FileManager.default.removeItem(at: stagedAudio)
                    try FileManager.default.moveItem(at: audioTemp, to: stagedAudio)

                    let stagedVideo = self.store.tempDirectory.appendingPathComponent("\(recordID.uuidString)_video.mp4")
                    try? FileManager.default.removeItem(at: stagedVideo)
                    try FileManager.default.moveItem(at: stagedURL, to: stagedVideo)

                    try await AVMediaProcessor.shared.muxVideoAndAudio(
                        videoURL: stagedVideo,
                        audioURL: stagedAudio,
                        outputURL: destination
                    )

                    try? FileManager.default.removeItem(at: stagedVideo)
                    try? FileManager.default.removeItem(at: stagedAudio)

                    await self.finishRecordSuccess(id: recordID, finalURL: destination)
                } catch {
                    try? FileManager.default.removeItem(at: stagedURL)
                    self.markFailed(id: recordID, message: error.localizedDescription)
                }
                return
            }

            // Case 2: Extract audio-only (.m4a) from video stream
            if record.kind == .audio && record.fileExtension.lowercased() == "m4a" &&
                (record.streamURLString.lowercased().contains(".mp4") || record.platform == .instagram || record.platform == .direct) {
                self.updateRecord(id: recordID) { rec in
                    rec.status = .processing
                    rec.progress = 0.95
                }
                let stagedVideo = self.store.tempDirectory.appendingPathComponent("\(recordID.uuidString)_src.mp4")
                try? FileManager.default.removeItem(at: stagedVideo)
                try? FileManager.default.moveItem(at: stagedURL, to: stagedVideo)

                do {
                    try await AVMediaProcessor.shared.extractAudioToM4A(sourceURL: stagedVideo, outputURL: destination)
                    try? FileManager.default.removeItem(at: stagedVideo)
                    await self.finishRecordSuccess(id: recordID, finalURL: destination)
                } catch {
                    // Fallback: move original file if already audio container
                    try? FileManager.default.moveItem(at: stagedVideo, to: destination)
                    await self.finishRecordSuccess(id: recordID, finalURL: destination)
                }
                return
            }

            // Case 3: Direct file save
            do {
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.moveItem(at: stagedURL, to: destination)
                await self.finishRecordSuccess(id: recordID, finalURL: destination)
            } catch {
                try? FileManager.default.removeItem(at: stagedURL)
                self.markFailed(id: recordID, message: error.localizedDescription)
            }
        }
    }

    private func finishRecordSuccess(id: UUID, finalURL: URL) async {
        let finalSize = store.fileSize(for: finalURL.lastPathComponent)
        var title = ""
        var kind: MediaKind = .video

        updateRecord(id: id) { rec in
            rec.status = .completed
            rec.progress = 1.0
            rec.localFileName = finalURL.lastPathComponent
            if finalSize > 0 {
                rec.totalBytes = finalSize
                rec.downloadedBytes = finalSize
            }
            rec.speedBytesPerSecond = 0
            rec.etaSeconds = nil
            rec.completedAt = Date()
            title = rec.title
            kind = rec.kind
        }

        if settings.autoSaveToPhotos && kind == .video {
            try? await AVMediaProcessor.shared.saveVideoToPhotos(fileURL: finalURL)
        }

        addNotification(title: l10n.statusCompleted, body: title, isError: false)
        sendSystemNotification(title: l10n.statusCompleted, body: title)
        pumpQueue()
    }

    private func markFailed(id: UUID, message: String) {
        var title = ""
        updateRecord(id: id) { rec in
            rec.status = .failed
            rec.speedBytesPerSecond = 0
            rec.etaSeconds = nil
            rec.errorMessage = message
            title = rec.title
        }
        addNotification(title: l10n.statusFailed, body: "\(title) — \(message)", isError: true)
        sendSystemNotification(title: l10n.statusFailed, body: title)
        pumpQueue()
    }

    private func updateRecord(id: UUID, mutate: (inout DownloadRecord) -> Void) {
        guard let idx = records.firstIndex(where: { $0.id == id }) else { return }
        mutate(&records[idx])
        persistRecords()
    }

    private func persistRecords() {
        store.saveRecords(records)
    }

    private func addNotification(title: String, body: String, isError: Bool) {
        let item = AppNotificationItem(
            id: UUID(),
            title: title,
            body: body,
            isError: isError,
            createdAt: Date(),
            isRead: false
        )
        notifications.insert(item, at: 0)
        if notifications.count > 60 {
            notifications = Array(notifications.prefix(60))
        }
        store.saveNotifications(notifications)
    }

    private func requestNotificationPermissionIfNeeded() {
        guard settings.notificationsEnabled else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    private func sendSystemNotification(title: String, body: String) {
        guard settings.notificationsEnabled else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(req)
    }
}

// MARK: - URLSessionDownloadDelegate

extension DownloadManager: URLSessionDownloadDelegate {
    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let taskID = downloadTask.taskIdentifier
        Task { @MainActor in
            guard let recordID = self.taskToRecordID[taskID] else { return }

            let now = Date()
            var speed: Double = 0
            var eta: Int?

            if let tracker = self.speedTrackers[recordID] {
                let dt = now.timeIntervalSince(tracker.lastTime)
                if dt < 0.25 && totalBytesWritten != totalBytesExpectedToWrite {
                    return // Throttle UI updates to ~4 fps
                }
                if dt > 0 {
                    speed = Double(max(0, totalBytesWritten - tracker.lastBytes)) / dt
                }
                self.speedTrackers[recordID] = (totalBytesWritten, now)
            } else {
                self.speedTrackers[recordID] = (totalBytesWritten, now)
            }

            if totalBytesExpectedToWrite > 0 && speed > 100 {
                let remaining = Double(max(0, totalBytesExpectedToWrite - totalBytesWritten))
                eta = Int(remaining / speed)
            }

            guard let idx = self.records.firstIndex(where: { $0.id == recordID }) else { return }
            self.records[idx].downloadedBytes = totalBytesWritten
            if totalBytesExpectedToWrite > 0 {
                self.records[idx].totalBytes = totalBytesExpectedToWrite
                let hasMux = self.records[idx].audioStreamURLString != nil
                let rawProgress = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
                self.records[idx].progress = hasMux ? min(0.90, rawProgress * 0.90) : min(1.0, rawProgress)
            }
            self.records[idx].speedBytesPerSecond = speed
            self.records[idx].etaSeconds = eta
        }
    }

    nonisolated func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let taskID = downloadTask.taskIdentifier
        // Copy synchronously before URLSession cleans up `location`!
        let tempCopy = PersistenceStore.shared.tempDirectory.appendingPathComponent("dl_\(taskID)_\(UUID().uuidString).tmp")
        try? FileManager.default.removeItem(at: tempCopy)
        let copiedOK = (try? FileManager.default.copyItem(at: location, to: tempCopy)) != nil

        Task { @MainActor in
            guard let recordID = self.taskToRecordID.removeValue(forKey: taskID) else {
                try? FileManager.default.removeItem(at: tempCopy)
                return
            }
            self.activeTasks.removeValue(forKey: recordID)
            self.speedTrackers.removeValue(forKey: recordID)

            guard copiedOK else {
                self.markFailed(id: recordID, message: "Failed to stage downloaded file")
                return
            }
            self.handlePrimaryDownloadFinished(recordID: recordID, tempFileURL: tempCopy)
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return // Intentional pause/cancel
        }
        let taskID = task.taskIdentifier
        let message = error.localizedDescription
        Task { @MainActor in
            guard let recordID = self.taskToRecordID.removeValue(forKey: taskID) else { return }
            self.activeTasks.removeValue(forKey: recordID)
            self.speedTrackers.removeValue(forKey: recordID)
            self.markFailed(id: recordID, message: message)
        }
    }
}
