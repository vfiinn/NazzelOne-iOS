import AVFoundation
import Foundation
import Photos

enum AVMediaError: LocalizedError {
    case missingTracks
    case exportSessionCreationFailed
    case exportFailed(String)
    case photosPermissionDenied

    var errorDescription: String? {
        switch self {
        case .missingTracks:
            return "Source media contains no playable tracks."
        case .exportSessionCreationFailed:
            return "Could not initialize AVAssetExportSession."
        case .exportFailed(let reason):
            return reason
        case .photosPermissionDenied:
            return "Photo Library permission was denied."
        }
    }
}

final class AVMediaProcessor {
    static let shared = AVMediaProcessor()
    private init() {}

    /// Losslessly muxes a separate video MP4 file and audio M4A file into a single MP4 on-device.
    func muxVideoAndAudio(videoURL: URL, audioURL: URL, outputURL: URL) async throws {
        let videoAsset = AVURLAsset(url: videoURL)
        let audioAsset = AVURLAsset(url: audioURL)

        let composition = AVMutableComposition()

        let videoTracks = try await videoAsset.loadTracks(withMediaType: .video)
        let audioTracks = try await audioAsset.loadTracks(withMediaType: .audio)
        guard let sourceVideo = videoTracks.first, let sourceAudio = audioTracks.first else {
            throw AVMediaError.missingTracks
        }

        let videoDuration = try await videoAsset.load(.duration)
        let audioDuration = try await audioAsset.load(.duration)
        let targetDuration = CMTimeMinimum(videoDuration, audioDuration)
        let timeRange = CMTimeRange(start: .zero, duration: targetDuration)

        if let compVideo = composition.addMutableTrack(
            withMediaType: .video,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) {
            try compVideo.insertTimeRange(timeRange, of: sourceVideo, at: .zero)
            let preferredTransform = try await sourceVideo.load(.preferredTransform)
            compVideo.preferredTransform = preferredTransform
        }

        if let compAudio = composition.addMutableTrack(
            withMediaType: .audio,
            preferredTrackID: kCMPersistentTrackID_Invalid
        ) {
            try compAudio.insertTimeRange(timeRange, of: sourceAudio, at: .zero)
        }

        try? FileManager.default.removeItem(at: outputURL)

        do {
            try await runExport(
                asset: composition,
                presetName: AVAssetExportPresetPassthrough,
                outputFileType: .mp4,
                outputURL: outputURL
            )
        } catch {
            try? FileManager.default.removeItem(at: outputURL)
            try await runExport(
                asset: composition,
                presetName: AVAssetExportPresetHighestQuality,
                outputFileType: .mp4,
                outputURL: outputURL
            )
        }
    }

    /// Extracts pure audio (.m4a) from a downloaded video file on-device.
    func extractAudioToM4A(sourceURL: URL, outputURL: URL) async throws {
        let asset = AVURLAsset(url: sourceURL)
        try? FileManager.default.removeItem(at: outputURL)
        try await runExport(
            asset: asset,
            presetName: AVAssetExportPresetAppleM4A,
            outputFileType: .m4a,
            outputURL: outputURL
        )
    }

    /// Downloads and converts an HLS (.m3u8) stream into a local MP4 file on-device.
    func exportHLSStream(
        hlsURL: URL,
        headers: [String: String],
        outputURL: URL,
        progressHandler: @escaping (Double) -> Void
    ) async throws {
        let options: [String: Any] = headers.isEmpty ? [:] : ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let asset = AVURLAsset(url: hlsURL, options: options)
        try? FileManager.default.removeItem(at: outputURL)

        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw AVMediaError.exportSessionCreationFailed
        }
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true

        let progressTask = Task {
            while !Task.isCancelled {
                progressHandler(Double(session.progress))
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
        defer { progressTask.cancel() }

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously {
                continuation.resume()
            }
        }

        switch session.status {
        case .completed:
            progressHandler(1.0)
        case .failed:
            throw AVMediaError.exportFailed(session.error?.localizedDescription ?? "HLS export failed")
        case .cancelled:
            throw CancellationError()
        default:
            throw AVMediaError.exportFailed("Unexpected export state")
        }
    }

    /// Saves a local video file directly to the iPhone Photos app.
    func saveVideoToPhotos(fileURL: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw AVMediaError.photosPermissionDenied
        }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            PHPhotoLibrary.shared().performChanges({
                PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
            }, completionHandler: { success, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if success {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: AVMediaError.exportFailed("Failed to save to Photos"))
                }
            })
        }
    }

    private func runExport(
        asset: AVAsset,
        presetName: String,
        outputFileType: AVFileType,
        outputURL: URL
    ) async throws {
        guard let session = AVAssetExportSession(asset: asset, presetName: presetName) else {
            throw AVMediaError.exportSessionCreationFailed
        }
        session.outputURL = outputURL
        session.outputFileType = outputFileType
        session.shouldOptimizeForNetworkUse = true

        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            session.exportAsynchronously {
                continuation.resume()
            }
        }

        switch session.status {
        case .completed:
            return
        case .failed:
            throw AVMediaError.exportFailed(session.error?.localizedDescription ?? "Export failed")
        case .cancelled:
            throw CancellationError()
        default:
            throw AVMediaError.exportFailed("Unexpected export state")
        }
    }
}
