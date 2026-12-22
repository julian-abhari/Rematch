//
//  StorageService.swift
//  Rematch
//
//  Firebase Storage service for media uploads
//

import Foundation
import FirebaseStorage
import UIKit
import AVFoundation

/// Upload progress callback type (may be called from any thread)
typealias UploadProgressHandler = @Sendable (Double) -> Void

/// Storage service protocol for media operations. All paths are Storage PATHS (never download URLs).
protocol StorageService {
    /// Upload a photo (downsampled to ~2048px, JPEG 0.8, EXIF/GPS stripped)
    func uploadPhoto(data: Data, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String

    /// Upload a video (capped at 60s, exported as 720p). Returns the Storage path.
    func uploadVideo(url: URL, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String

    /// Generate a JPEG thumbnail for a video
    func generateVideoThumbnail(url: URL) async throws -> Data

    /// Upload game cover photo
    func uploadGameCover(image: UIImage, gameId: String) async throws -> String

    /// Upload match media (photo or video). Cancelling the calling Task cancels the upload.
    func uploadMatchMedia(url: URL, matchId: String, progress: UploadProgressHandler?) async throws -> (path: String, thumbPath: String?)

    /// Download raw bytes for a Storage path
    func downloadData(path: String) async throws -> Data

    /// Download a Storage path to a temp file (videos, sharing). The caller deletes it.
    func downloadFile(path: String) async throws -> URL

    /// Delete media from storage
    func deleteMedia(path: String) async throws
}

extension StorageService {
    func uploadMatchMedia(url: URL, matchId: String) async throws -> (path: String, thumbPath: String?) {
        try await uploadMatchMedia(url: url, matchId: matchId, progress: nil)
    }

    func downloadImage(path: String) async throws -> UIImage {
        let data = try await downloadData(path: path)
        guard let image = UIImage(data: data) else { throw StorageError.invalidImageData }
        return image
    }

    func downloadFile(path: String) async throws -> URL {
        let data = try await downloadData(path: path)
        let ext = (path as NSString).pathExtension
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(ext.isEmpty ? "dat" : ext)
        try data.write(to: url)
        return url
    }

    /// True for paths of video files.
    static func isVideoPath(_ path: String) -> Bool { path.lowercased().hasSuffix(".mp4") }
}

/// Storage destination types. `fileId` is fixed at creation so `path` is stable.
enum StorageDestination {
    case gameCover(gameId: String)
    case matchMedia(matchId: String, mediaType: MediaType, fileId: String = UUID().uuidString.lowercased())

    var path: String {
        switch self {
        case .gameCover(let gameId):
            return "games/\(gameId)/cover.jpg"
        case .matchMedia(let matchId, let mediaType, let fileId):
            return "matches/\(matchId)/\(fileId).\(mediaType.rawValue)"
        }
    }

    /// Thumbnail path for a video destination
    var thumbPath: String { path.replacingOccurrences(of: ".mp4", with: "_thumb.jpg") }
}

/// Media type for storage
enum MediaType: String {
    case photo = "jpg"
    case video = "mp4"
}

/// Holds a Firebase upload task so Swift concurrency cancellation can reach it.
private final class UploadTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: FirebaseStorage.StorageUploadTask?
    private var cancelled = false

    func set(_ task: FirebaseStorage.StorageUploadTask) {
        lock.lock(); defer { lock.unlock() }
        self.task = task
        if cancelled { task.cancel() }
    }

    func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
        task?.cancel()
    }
}

/// Firebase Storage implementation
final class FirebaseStorageService: StorageService {
    // Lazily resolved so nothing touches Firebase before FirebaseApp.configure()
    private var storage: Storage { Storage.storage() }

    // MARK: - Upload plumbing

    private func perform(
        progress: UploadProgressHandler?,
        start: (@escaping (StorageMetadata?, Error?) -> Void) -> FirebaseStorage.StorageUploadTask
    ) async throws {
        let box = UploadTaskBox()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let task = start { _, error in
                    if let error {
                        if (error as NSError).code == StorageErrorCode.cancelled.rawValue {
                            continuation.resume(throwing: CancellationError())
                        } else {
                            continuation.resume(throwing: StorageError.uploadFailed(error))
                        }
                    } else {
                        continuation.resume()
                    }
                }
                box.set(task)
                if let progress {
                    task.observe(.progress) { snapshot in
                        let total = max(snapshot.progress?.totalUnitCount ?? 1, 1)
                        progress(Double(snapshot.progress?.completedUnitCount ?? 0) / Double(total))
                    }
                }
            }
        } onCancel: {
            box.cancel()
        }
    }

    // MARK: - Photo Upload

    func uploadPhoto(data: Data, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String {
        // ImageIO downsample + re-encode (drops EXIF/GPS); never decodes the full-size bitmap
        guard let jpeg = ImageDownsampler.jpegData(from: data, maxPixel: 2048, quality: 0.8) else {
            throw StorageError.invalidImageData
        }
        let ref = storage.reference().child(destination.path)
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        try await perform(progress: progress) { completion in
            ref.putData(jpeg, metadata: metadata, completion: completion)
        }
        return ref.fullPath
    }

    // MARK: - Video Upload

    func uploadVideo(url: URL, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String {
        let exportUrl = try await exportVideo(url: url)
        defer { try? FileManager.default.removeItem(at: exportUrl) }
        try Task.checkCancellation()

        let ref = storage.reference().child(destination.path)
        let metadata = StorageMetadata()
        metadata.contentType = "video/mp4"
        try await perform(progress: progress) { completion in
            ref.putFile(from: exportUrl, metadata: metadata, completion: completion)
        }
        return ref.fullPath
    }

    func generateVideoThumbnail(url: URL) async throws -> Data {
        try await VideoThumbnail.jpegData(for: url)
    }

    // MARK: - Game Cover Upload

    func uploadGameCover(image: UIImage, gameId: String) async throws -> String {
        guard let data = image.jpegData(compressionQuality: 0.9) else { throw StorageError.invalidImageData }
        return try await uploadPhoto(data: data, destination: .gameCover(gameId: gameId), progress: nil)
    }

    // MARK: - Match Media Upload

    func uploadMatchMedia(url: URL, matchId: String, progress: UploadProgressHandler?) async throws -> (path: String, thumbPath: String?) {
        let ext = url.pathExtension.lowercased()
        let isVideo = ["mp4", "mov", "m4v"].contains(ext)

        if isVideo {
            let destination = StorageDestination.matchMedia(matchId: matchId, mediaType: .video)
            // Thumbnail first (small) so a video never lands without one; reserve 5% of progress for it.
            let thumbData = try? await generateVideoThumbnail(url: url)
            let path = try await uploadVideo(url: url, destination: destination, progress: progress.map { p in { p(0.05 + $0 * 0.95) } })
            var thumbPath: String?
            if let thumbData {
                let tp = destination.thumbPath
                let meta = StorageMetadata()
                meta.contentType = "image/jpeg"
                let ref = storage.reference().child(tp)
                try await perform(progress: nil) { ref.putData(thumbData, metadata: meta, completion: $0) }
                thumbPath = tp
            }
            return (path, thumbPath)
        } else {
            // Read file bytes off the main thread (we are in a nonisolated async context)
            let data = try Data(contentsOf: url, options: .mappedIfSafe)
            let path = try await uploadPhoto(data: data, destination: .matchMedia(matchId: matchId, mediaType: .photo), progress: progress)
            return (path, nil)
        }
    }

    // MARK: - Download

    func downloadData(path: String) async throws -> Data {
        do {
            return try await storage.reference().child(path).data(maxSize: 120 * 1024 * 1024)
        } catch {
            throw StorageError.downloadFailed(error)
        }
    }

    func downloadFile(path: String) async throws -> URL {
        let ext = (path as NSString).pathExtension
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(ext.isEmpty ? "dat" : ext)
        do {
            _ = try await storage.reference().child(path).writeAsync(toFile: url)
            return url
        } catch {
            throw StorageError.downloadFailed(error)
        }
    }

    func deleteMedia(path: String) async throws {
        try await storage.reference().child(path).delete()
    }

    // MARK: - Video export

    private func exportVideo(url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let capped = CMTime(seconds: min(duration.seconds, 60), preferredTimescale: 600)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else {
            throw StorageError.videoExportFailed(nil)
        }
        let outputUrl = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        session.outputURL = outputUrl
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.timeRange = CMTimeRange(start: .zero, duration: capped)
        session.metadataItemFilter = .forSharing()

        nonisolated(unsafe) let unsafeSession = session
        await withTaskCancellationHandler {
            await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
                unsafeSession.exportAsynchronously { c.resume() }
            }
        } onCancel: {
            unsafeSession.cancelExport()
        }
        switch session.status {
        case .completed:
            return outputUrl
        case .cancelled:
            try? FileManager.default.removeItem(at: outputUrl)
            throw CancellationError()
        default:
            try? FileManager.default.removeItem(at: outputUrl)
            throw StorageError.videoExportFailed(session.error)
        }
    }
}

/// Video thumbnail helper shared by the Firebase and in-memory services.
enum VideoThumbnail {
    static func jpegData(for url: URL) async throws -> Data {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 640, height: 640)
        do {
            let result = try await generator.image(at: CMTime(seconds: 0.5, preferredTimescale: 600))
            guard let data = UIImage(cgImage: result.image).jpegData(compressionQuality: 0.7) else {
                throw StorageError.thumbnailGenerationFailed(nil)
            }
            return data
        } catch let error as StorageError {
            throw error
        } catch {
            throw StorageError.thumbnailGenerationFailed(error)
        }
    }
}

// MARK: - Storage Errors

enum StorageError: LocalizedError {
    case invalidImageData
    case uploadFailed(Error?)
    case downloadFailed(Error)
    case thumbnailGenerationFailed(Error?)
    case imageProcessingFailed
    case videoExportFailed(Error?)
    case videoExportCancelled
    case unknown
    
    var errorDescription: String? {
        switch self {
        case .invalidImageData:
            return "Invalid image data"
        case .uploadFailed(let error):
            return "Upload failed: \(error?.localizedDescription ?? "Unknown error")"
        case .downloadFailed(let error):
            return "Download failed: \(error.localizedDescription)"
        case .thumbnailGenerationFailed(let error):
            return "Thumbnail generation failed: \(error?.localizedDescription ?? "Unknown error")"
        case .imageProcessingFailed:
            return "Image processing failed"
        case .videoExportFailed(let error):
            return "Video export failed: \(error?.localizedDescription ?? "Unknown error")"
        case .videoExportCancelled:
            return "Video export cancelled"
        case .unknown:
            return "Unknown storage error"
        }
    }
}

// Helper for UIImage creation in tests
extension UIImage {
    static func imageWithColor(_ color: UIColor) -> UIImage {
        let rect = CGRect(x: 0, y: 0, width: 1, height: 1)
        UIGraphicsBeginImageContext(rect.size)
        let context = UIGraphicsGetCurrentContext()!
        context.setFillColor(color.cgColor)
        context.fill(rect)
        let image = UIGraphicsGetImageFromCurrentImageContext()!
        UIGraphicsEndImageContext()
        return image
    }
}
