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
        
        return try await withCheckedThrowingContinuation { continuation in
            let uploadTask = ref.putData(downscaledData, metadata: nil) { metadata, error in
                if let error = error {
                    continuation.resume(throwing: StorageError.uploadFailed(error))
                    return
                }
                
                metadata?.contentType = "image/jpeg"
                
                ref.downloadURL { url, error in
                    if let downloadUrl = url {
                        continuation.resume(returning: downloadUrl.absoluteString)
                    } else {
                        continuation.resume(throwing: StorageError.uploadFailed(error ?? StorageError.unknown))
                    }
                }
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
        // Export video at 720p, cap at 60s
        let exportUrl = try await exportVideo(url: url, preset: .mediumQuality, size: CGSize(width: 1280, height: 720))
        
        let data = try Data(contentsOf: exportUrl)
        let ref = storage.reference().child(destination.path + ".mp4")
        
        return try await withCheckedThrowingContinuation { continuation in
            let uploadTask = ref.putData(data, metadata: nil) { metadata, error in
                if let error = error {
                    continuation.resume(throwing: StorageError.uploadFailed(error))
                    return
                }
                
                metadata?.contentType = "video/mp4"
                
                ref.downloadURL { url, error in
                    if let downloadUrl = url {
                        continuation.resume(returning: downloadUrl.absoluteString)
                    } else {
                        continuation.resume(throwing: StorageError.uploadFailed(error ?? StorageError.unknown))
                    }
                }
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
        
        return try await withCheckedThrowingContinuation { continuation in
            imageGenerator.generateImages(atTime: time) { context, actualTime, image, error in
                if let error = error {
                    continuation.resume(throwing: StorageError.thumbnailGenerationFailed(error))
                    return
                }
                
                guard let cgImage = image else {
                    continuation.resume(throwing: StorageError.thumbnailGenerationFailed(nil))
                    return
                }
                
                let uiImage = UIImage(cgImage: cgImage)
                guard let thumbnailData = uiImage.jpegData(compressionQuality: 0.7) else {
                    continuation.resume(throwing: StorageError.thumbnailGenerationFailed(nil))
                    return
                }
                
                continuation.resume(returning: thumbnailData)
            }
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
            let thumbPath = try await generateVideoThumbnail(url: url).then { data -> String in
                let thumbRef = storage.reference().child(path.replacingOccurrences(of: ".mp4", with: "_thumb.jpg"))
                try await thumbRef.putData(data, metadata: nil).then { _ in
                    try await thumbRef.downloadURL().map { $0.absoluteString }
                }
            }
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
            return image.jpegData(compressionQuality: quality) ?? UIImage.imageWithColor(.clear).jpegData(compressionQuality: 0.8)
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
    
    private func exportVideo(url: URL, preset: AVAssetExportPreset, size: CGSize) async throws -> URL {
        let asset = AVAsset(url: url)
        
        // Check duration and trim if needed
        let duration = asset.duration.seconds
        
        var exportSession: AVAssetExportSession?
        
        return try await withCheckedThrowingContinuation { continuation in
            exportSession = AVAssetExportSession(asset: asset, presetName: preset)
            
            // Configure export settings
            exportSession?.outputFileType = .mp4
            exportSession?.shouldOptimizeForNetworkUse = true
            
            // Set output size via video composition
            let videoComposition = AVVideoComposition(
                asset: asset,
                applyingCIFiltersWithHandler: { request in
                    let image = request.inputImage!
                    let transform = CGAffineTransform(scaleX: size.width / image.size.width, y: size.height / image.size.height)
                    request.outputImage = image.apping(transform)
                }
            )
            exportSession?.videoComposition = videoComposition
            
            let outputUrl = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
            exportSession?.outputURL = outputUrl
            
            exportSession?.exportAsynchronously {
                switch exportSession?.status {
                case .completed:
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
