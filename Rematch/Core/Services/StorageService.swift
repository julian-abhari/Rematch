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

    /// Upload game cover photo from the ORIGINAL picked bytes (downsampled + re-encoded exactly once).
    /// Returns `games/{gameId}/cover.jpg`. Idempotent: if the cover object already exists (earlier partial failure and
    /// create-only storage rules) the existing path is returned so the caller can still write `coverPhotoPath`.
    func uploadGameCover(data: Data, gameId: String) async throws -> String

    /// Upload match media (photo or video). Cancelling the calling Task cancels the upload.
    func uploadMatchMedia(url: URL, matchId: String, progress: UploadProgressHandler?) async throws -> (path: String, thumbPath: String?)

    /// Download raw bytes for a Storage path
    func downloadData(path: String) async throws -> Data

    /// Download a Storage path to a temp file (videos, sharing). The caller deletes it.
    func downloadFile(path: String) async throws -> URL

    /// URL suitable for AVPlayer. Firebase returns a streaming download URL (no full download first);
    /// the default (in-memory) falls back to a temp file.
    func playbackURL(path: String) async throws -> URL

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

    func playbackURL(path: String) async throws -> URL { try await downloadFile(path: path) }

    /// True for paths of video files.
    static func isVideoPath(_ path: String) -> Bool { path.lowercased().hasSuffix(".mp4") }
}

enum StorageLimits {
    /// Export size cap for videos (storage.rules reject >= 60 MB); stay under it so footage is trimmed, not rejected.
    static let maxVideoBytes = 55 * 1024 * 1024
    /// Videos longer than this are truncated on export.
    static let maxVideoSeconds = 60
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

    /// Thumbnail path for a photo or video destination (`x.mp4`/`x.jpg` -> `x_thumb.jpg`)
    var thumbPath: String { StorageDestination.thumbPath(forMediaPath: path) }

    static func thumbPath(forMediaPath path: String) -> String {
        if path.hasSuffix(".mp4") { return String(path.dropLast(4)) + "_thumb.jpg" }
        if path.hasSuffix(".jpg") && !path.hasSuffix("_thumb.jpg") { return String(path.dropLast(4)) + "_thumb.jpg" }
        return path
    }

    /// Longest side of the small thumbnail uploaded next to every photo/video.
    static let thumbMaxPixel = 400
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

    func uploadGameCover(data: Data, gameId: String) async throws -> String {
        let destination = StorageDestination.gameCover(gameId: gameId)
        do {
            return try await uploadPhoto(data: data, destination: destination, progress: nil)
        } catch let error as StorageError {
            // Cover objects are create-only: a retry after a partial failure is "unauthorized" even though the
            // object is there. Adopt the existing object instead of failing forever.
            if case .uploadFailed(let underlying) = error, (underlying as NSError?)?.code == StorageErrorCode.unauthorized.rawValue,
               (try? await storage.reference().child(destination.path).getMetadata()) != nil {
                return destination.path
            }
            throw error
        }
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
            let destination = StorageDestination.matchMedia(matchId: matchId, mediaType: .photo)
            let path = try await uploadPhoto(data: data, destination: destination, progress: progress.map { p in { p($0 * 0.95) } })
            // Small thumbnail so grids/tiles don't download the full 2048 px JPEG. Best effort.
            var thumbPath: String?
            if let thumb = ImageDownsampler.jpegData(from: data, maxPixel: StorageDestination.thumbMaxPixel, quality: 0.7) {
                let meta = StorageMetadata()
                meta.contentType = "image/jpeg"
                let ref = storage.reference().child(destination.thumbPath)
                if (try? await perform(progress: nil) { ref.putData(thumb, metadata: meta, completion: $0) }) != nil {
                    thumbPath = destination.thumbPath
                }
            }
            progress?(1)
            return (path, thumbPath)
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

    func playbackURL(path: String) async throws -> URL {
        do { return try await storage.reference().child(path).downloadURL() }
        catch { throw StorageError.downloadFailed(error) }
    }

    func deleteMedia(path: String) async throws {
        try await storage.reference().child(path).delete()
    }

    // MARK: - Video export

    private func exportVideo(url: URL) async throws -> URL {
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration)
        let capped = CMTime(seconds: min(duration.seconds, Double(StorageLimits.maxVideoSeconds)), preferredTimescale: 600)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPreset1280x720) else {
            throw StorageError.videoExportFailed(nil)
        }
        let outputUrl = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        session.outputURL = outputUrl
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true
        session.timeRange = CMTimeRange(start: .zero, duration: capped)
        session.metadataItemFilter = .forSharing()
        // storage.rules cap uploads at 60 MB; stay safely under so busy footage is trimmed instead of rejected.
        session.fileLengthLimit = Int64(StorageLimits.maxVideoBytes)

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
            return "That image couldn't be read."
        case .uploadFailed(let error):
            return "Upload failed. " + StorageError.reason(for: error) + " Try again."
        case .downloadFailed(let error):
            return StorageError.reason(for: error)
        case .thumbnailGenerationFailed:
            return "Couldn't make a preview for that video."
        case .imageProcessingFailed:
            return "Image processing failed."
        case .videoExportFailed:
            return "That video couldn't be prepared. Try a shorter clip."
        case .videoExportCancelled:
            return "Video export cancelled."
        case .unknown:
            return "Something went wrong with that file."
        }
    }

    /// Friendly one-sentence reason for a Firebase Storage / URL error.
    static func reason(for error: Error?) -> String {
        guard let ns = error as NSError? else { return "Something went wrong." }
        if ns.domain == NSURLErrorDomain {
            switch ns.code {
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorTimedOut, NSURLErrorDataNotAllowed:
                return "No connection."
            default: break
            }
        }
        switch ns.code {
        case StorageErrorCode.objectNotFound.rawValue: return "This media isn't available anymore."
        case StorageErrorCode.unauthorized.rawValue, StorageErrorCode.unauthenticated.rawValue: return "You don't have access to this media."
        case StorageErrorCode.retryLimitExceeded.rawValue: return "No connection."
        case StorageErrorCode.quotaExceeded.rawValue: return "Storage is full right now."
        default: return "Something went wrong."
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
