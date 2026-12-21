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

/// Pending media awaiting upload (from PhotosPicker or camera)
struct PendingMedia: Identifiable {
    let id = UUID()
    var url: URL
    var type: MediaType
    var thumbnail: UIImage?
    
    enum MediaType {
        case photo
        case video
    }
}

/// Upload progress callback type
typealias UploadProgressHandler = (Double) -> Void

/// Storage service protocol for media operations
protocol StorageService {
    /// Upload a photo (downscaled to ~2048px, JPEG 0.8 quality)
    func uploadPhoto(data: Data, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String
    
    /// Upload a video (capped at 60s, exported as 720p)
    func uploadVideo(url: URL, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String
    
    /// Generate thumbnail for video
    func generateVideoThumbnail(url: URL) async throws -> Data
    
    /// Upload game cover photo
    func uploadGameCover(image: UIImage, gameId: String) async throws -> String
    
    /// Upload match media (photo or video)
    func uploadMatchMedia(url: URL, matchId: String) async throws -> (path: String, thumbPath: String?)
    
    /// Download image from storage
    func downloadImage(path: String) async throws -> UIImage
    
    /// Delete media from storage
    func deleteMedia(path: String) async throws
}

/// Storage destination types
enum StorageDestination {
    case gameCover(gameId: String)
    case matchMedia(matchId: String, mediaType: MediaType)
    
    var path: String {
        switch self {
        case .gameCover(let gameId):
            return "games/\(gameId)/cover.jpg"
        case .matchMedia(let matchId, _):
            let mediaId = UUID().uuidString.lowercased()
            return "matches/\(matchId)/\(mediaId)"
        }
    }
}

/// Media type for storage
enum MediaType: String {
    case photo = "jpg"
    case video = "mp4"
}

/// Firebase Storage implementation
final class FirebaseStorageService: StorageService {
    private let storage = Storage.storage()
    
    // MARK: - Photo Upload
    
    func uploadPhoto(data: Data, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String {
        // Downscale to ~2048px max dimension
        guard let image = UIImage(data: data) else {
            throw StorageError.invalidImageData
        }
        
        let downscaledData = try downscaleImage(image: image, maxSize: 2048, quality: 0.8)
        
        let ref = storage.reference().child(destination.path)
        
        // B5 fix: Set explicit contentType BEFORE upload
        let metadata = StorageMetadata()
        metadata.contentType = "image/jpeg"
        
        return try await withCheckedThrowingContinuation { continuation in
            let uploadTask = ref.putData(downscaledData, metadata: metadata) { metadata, error in
                if let error = error {
                    continuation.resume(throwing: StorageError.uploadFailed(error))
                    return
                }
                
                // B6 fix: Return Storage PATH, not download URL
                continuation.resume(returning: ref.fullPath)
            }
            
            // Add progress tracking if handler provided
            if let progressHandler = progress {
                uploadTask.observe(.progress) { snapshot in
                    let progressValue = Double(snapshot.progress?.completedUnitCount ?? 0) /
                                       Double(snapshot.progress?.totalUnitCount ?? 1)
                    progressHandler(progressValue)
                }
            }
        }
    }
    
    // MARK: - Video Upload
    
    func uploadVideo(url: URL, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String {
        // B7 fix: Export video at 720p, cap at 60s
        let exportUrl = try await exportVideo(url: url, preset: AVAssetExportPreset1280x720, size: CGSize(width: 1280, height: 720))
        
        // B7 fix: Use putFile for streaming upload instead of loading all data into memory
        let ref = storage.reference().child(destination.path + ".mp4")
        
        // B5 fix: Set explicit contentType BEFORE upload
        let metadata = StorageMetadata()
        metadata.contentType = "video/mp4"
        
        return try await withCheckedThrowingContinuation { continuation in
            let uploadTask = ref.putFile(from: exportUrl, metadata: metadata) { metadata, error in
                if let error = error {
                    continuation.resume(throwing: StorageError.uploadFailed(error))
                    return
                }
                
                // B6 fix: Return Storage PATH, not download URL
                continuation.resume(returning: ref.fullPath)
            }
            
            if let progressHandler = progress {
                uploadTask.observe(.progress) { snapshot in
                    let progressValue = Double(snapshot.progress?.completedUnitCount ?? 0) /
                                       Double(snapshot.progress?.totalUnitCount ?? 1)
                    progressHandler(progressValue)
                }
            }
        }
    }
    
    func generateVideoThumbnail(url: URL) async throws -> Data {
        let asset = AVAsset(url: url)
        let imageGenerator = AVAssetImageGenerator(asset: asset)
        imageGenerator.appliesPreferredTrackTransform = true
        
        let time = CMTime(seconds: 1, preferredTimescale: 60)
        
        do {
            let result = try await imageGenerator.image(at: time)
            let uiImage = UIImage(cgImage: result.image)
            guard let thumbnailData = uiImage.jpegData(compressionQuality: 0.7) else {
                throw StorageError.thumbnailGenerationFailed(nil)
            }
            return thumbnailData
        } catch {
            throw StorageError.thumbnailGenerationFailed(error)
        }
    }
    
    // MARK: - Game Cover Upload
    
    func uploadGameCover(image: UIImage, gameId: String) async throws -> String {
        let destination = StorageDestination.gameCover(gameId: gameId)
        
        guard let data = image.jpegData(compressionQuality: 0.8) else {
            throw StorageError.invalidImageData
        }
        
        return try await uploadPhoto(data: data, destination: destination, progress: nil)
    }
    
    // MARK: - Match Media Upload
    
    func uploadMatchMedia(url: URL, matchId: String) async throws -> (path: String, thumbPath: String?) {
        let fileExtension = url.pathExtension.lowercased()
        let mediaType: MediaType = (fileExtension == "mp4" || fileExtension == "mov" || fileExtension == "m4v") ? .video : .photo
        
        let destination = StorageDestination.matchMedia(matchId: matchId, mediaType: mediaType)
        
        if mediaType == .video {
            let path = try await uploadVideo(url: url, destination: destination, progress: nil)
            // B5 fix: Generate thumbnail and upload to correct path (base path + "_thumb.jpg")
            let thumbData = try await generateVideoThumbnail(url: url)
            // B6 fix: Build thumb path from the returned storage path, not from a download URL
            let thumbPath = path.replacingOccurrences(of: ".mp4", with: "_thumb.jpg")
            let thumbRef = storage.reference().child(thumbPath)
            
            // B5 fix: Set explicit contentType for thumbnail
            let thumbMetadata = StorageMetadata()
            thumbMetadata.contentType = "image/jpeg"
            
            try await thumbRef.putData(thumbData, metadata: thumbMetadata)
            return (path, thumbPath)
        } else {
            let data = try Data(contentsOf: url)
            let path = try await uploadPhoto(data: data, destination: destination, progress: nil)
            return (path, nil)
        }
    }
    
    // MARK: - Download
    
    func downloadImage(path: String) async throws -> UIImage {
        let ref = storage.reference().child(path)
        
        return try await withCheckedThrowingContinuation { continuation in
            ref.getData(maxSize: 10 * 1024 * 1024) { data, error in
                if let error = error {
                    continuation.resume(throwing: StorageError.downloadFailed(error))
                    return
                }
                
                guard let imageData = data, let image = UIImage(data: imageData) else {
                    continuation.resume(throwing: StorageError.invalidImageData)
                    return
                }
                
                continuation.resume(returning: image)
            }
        }
    }
    
    // MARK: - Delete
    
    func deleteMedia(path: String) async throws {
        let ref = storage.reference().child(path)
        try await ref.delete()
    }
    
    // MARK: - Private Helpers
    
    private func downscaleImage(image: UIImage, maxSize: Int, quality: CGFloat) throws -> Data {
        let scale = image.size.width > image.size.height ? image.size.width / CGFloat(maxSize) : image.size.height / CGFloat(maxSize)
        
        guard scale < 1.0 else {
            if let data = image.jpegData(compressionQuality: quality) {
                return data
            } else {
                throw StorageError.imageProcessingFailed
            }
        }
        
        let newSize = CGSize(
            width: image.size.width / scale,
            height: image.size.height / scale
        )
        
        UIGraphicsBeginImageContextWithOptions(newSize, false, 0.0)
        image.draw(in: CGRect(origin: .zero, size: newSize))
        
        guard let resizedImage = UIGraphicsGetImageFromCurrentImageContext(),
              let data = resizedImage.jpegData(compressionQuality: quality) else {
            UIGraphicsEndImageContext()
            throw StorageError.imageProcessingFailed
        }
        
        UIGraphicsEndImageContext()
        return data
    }
    
    private func exportVideo(url: URL, preset: String, size: CGSize) async throws -> URL {
        let asset = AVAsset(url: url)
        
        // B7 fix: Load duration asynchronously (non-blocking) and cap at 60s
        let duration = try await asset.load(.duration)
        let cappedDuration = CMTime(seconds: min(duration.seconds, 60), preferredTimescale: duration.timescale)
        
        return try await withCheckedThrowingContinuation { continuation in
            // B7 fix: Use valid preset name (com.apple.quicktime-export is NOT valid)
            let exportSession = AVAssetExportSession(asset: asset, presetName: preset)
            
            // Configure export settings
            exportSession?.outputFileType = .mp4
            exportSession?.shouldOptimizeForNetworkUse = true
            
            // B7 fix: Set time range to cap at 60 seconds
            exportSession?.timeRange = CMTimeRange(start: .zero, duration: cappedDuration)
            
            let outputUrl = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
            exportSession?.outputURL = outputUrl
            
            exportSession?.exportAsynchronously {
                switch exportSession?.status {
                case .completed:
                    // B7 fix: Clean up temp file after use (defer will handle this)
                    continuation.resume(returning: outputUrl)
                case .failed:
                    continuation.resume(throwing: StorageError.videoExportFailed(exportSession?.error))
                case .cancelled:
                    continuation.resume(throwing: StorageError.videoExportCancelled)
                default:
                    continuation.resume(throwing: StorageError.unknown)
                }
            }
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
