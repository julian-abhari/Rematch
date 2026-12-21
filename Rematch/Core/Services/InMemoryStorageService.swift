//
//  InMemoryStorageService.swift
//  Rematch
//
//  In-memory implementation of StorageService for previews and tests
//

import Foundation
import UIKit

/// In-memory storage service for previews and tests
final class InMemoryStorageService: StorageService {
    private var storedMedia: [String: MediaData] = [:]
    
    struct MediaData {
        let data: Data
        let type: String
        let thumbnail: Data?
    }
    
    func uploadPhoto(data: Data, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String {
        let path = destination.path
        storedMedia[path] = MediaData(data: data, type: "image/jpeg", thumbnail: nil)
        progress?(1.0)
        return "memory://\(path)"
    }
    
    func uploadVideo(url: URL, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String {
        let path = destination.path + ".mp4"
        
        // Simulate video processing
        if let data = try? Data(contentsOf: url) {
            storedMedia[path] = MediaData(data: data, type: "video/mp4", thumbnail: nil)
        }
        
        progress?(1.0)
        return "memory://\(path)"
    }
    
    func generateVideoThumbnail(url: URL) async throws -> Data {
        // Return a placeholder thumbnail
        let placeholder = UIImage.imageWithColor(.gray)
        return placeholder.jpegData(compressionQuality: 0.7) ?? Data()
    }
    
    func uploadGameCover(image: UIImage, gameId: String) async throws -> String {
        let destination = StorageDestination.gameCover(gameId: gameId)
        
        guard let data = image.jpegData(compressionQuality: 0.8) else {
            throw StorageError.invalidImageData
        }
        
        return try await uploadPhoto(data: data, destination: destination, progress: nil)
    }
    
    func uploadMatchMedia(url: URL, matchId: String) async throws -> (path: String, thumbPath: String?) {
        let fileExtension = url.pathExtension.lowercased()
        let mediaType: MediaType = (fileExtension == "mp4" || fileExtension == "mov" || fileExtension == "m4v") ? .video : .photo
        
        let destination = StorageDestination.matchMedia(matchId: matchId, mediaType: mediaType)
        
        if mediaType == .video {
            let path = try await uploadVideo(url: url, destination: destination, progress: nil)
            let thumbPath = "memory://\(path.replacingOccurrences(of: ".mp4", with: "_thumb.jpg"))"
            return (path, thumbPath)
        } else {
            let data = try Data(contentsOf: url)
            let path = try await uploadPhoto(data: data, destination: destination, progress: nil)
            return (path, nil)
        }
    }
    
    func downloadImage(path: String) async throws -> UIImage {
        guard let media = storedMedia[path] else {
            throw StorageError.downloadFailed(NSError(domain: "InMemoryStorage", code: 404))
        }
        
        guard let image = UIImage(data: media.data) else {
            throw StorageError.invalidImageData
        }
        
        return image
    }
    
    func deleteMedia(path: String) async throws {
        storedMedia.removeValue(forKey: path)
    }
}
