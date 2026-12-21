//
//  ImagePipeline.swift
//  Rematch
//
//  Shared image pipeline with in-memory cache, disk cache, and downsampling
//

import Foundation
import UIKit
import FirebaseStorage

/// Image pipeline with caching and downsampling
final class ImagePipeline {
    static let shared = ImagePipeline()
    
    private let memoryCache: NSCache<NSString, UIImage>
    private let diskCacheURL: URL
    private let imageQueue = DispatchQueue(label: "com.rematch.imagepipeline", qos: .userInitiated)
    private var inFlightTasks: [String: Task<UIImage, Error>] = [:]
    
    private init() {
        memoryCache = NSCache<NSString, UIImage>()
        memoryCache.countLimit = 100
        memoryCache.totalCostLimit = 50 * 1024 * 1024 // 50MB
        
        let cachesURL = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        diskCacheURL = cachesURL.appendingPathComponent("ImagePipeline", isDirectory: true)
        
        // Create disk cache directory
        try? FileManager.default.createDirectory(at: diskCacheURL, withIntermediateDirectories: true)
    }
    
    /// Download and cache image from storage path
    func loadImage(from path: String, size: CGSize? = nil) async throws -> UIImage {
        let cacheKey = "\(path)_\(size.map { "\($0.width)x\($0.height)" } ?? "full")" as NSString
        
        // Check memory cache first
        if let cached = memoryCache.object(forKey: cacheKey) {
            return cached
        }
        
        // Check for in-flight task
        if let task = inFlightTasks[cacheKey as String] {
            return try await task.value
        }
        
        // Create new download task
        let task = Task<UIImage, Error> { [self] in
            try await downloadAndProcessImage(path: path, size: size, cacheKey: cacheKey as String)
        }
        
        inFlightTasks[cacheKey as String] = task
        
        defer {
            inFlightTasks.removeValue(forKey: cacheKey as String)
        }
        
        do {
            let image = try await task.value
            return image
        } catch {
            throw error
        }
    }
    
    private func downloadAndProcessImage(path: String, size: CGSize?, cacheKey: String) async throws -> UIImage {
        // Check disk cache first
        if let cached = loadFromDisk(cacheKey: cacheKey) {
            memoryCache.setObject(cached, forKey: cacheKey as NSString)
            return cached
        }
        
        // Download from Firebase Storage
        let storageRef = Storage.storage().reference().child(path)
        
        // Get download URL for efficient streaming
        let downloadURL = try await storageRef.downloadURL()
        
        // Download image data
        let (data, _) = try await URLSession.shared.data(from: downloadURL)
        
        // Process image (downsample if size specified)
        let processedImage = try processImageData(data, targetSize: size)
        
        // Cache in memory and disk
        memoryCache.setObject(processedImage, forKey: cacheKey as NSString)
        saveToDisk(image: processedImage, cacheKey: cacheKey)
        
        return processedImage
    }
    
    private func processImageData(_ data: Data, targetSize: CGSize?) throws -> UIImage {
        guard let sourceImage = UIImage(data: data) else {
            throw ImagePipelineError.invalidImageData
        }
        
        guard let targetSize = targetSize else {
            return sourceImage
        }
        
        // Downsample using CGImageSource for efficiency
        return downsampleImage(sourceImage, targetSize: targetSize)
    }
    
    private func downsampleImage(_ image: UIImage, targetSize: CGSize) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0 // Use scale of 1 for cache (pixel dimensions)
        
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        
        return renderer.image { context in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
    
    private func loadFromDisk(cacheKey: String) -> UIImage? {
        let fileURL = diskCacheURL.appendingPathComponent(cacheKey)
        
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return nil
        }
        
        guard let data = FileManager.default.contents(atPath: fileURL.path),
              let image = UIImage(data: data) else {
            return nil
        }
        
        return image
    }
    
    private func saveToDisk(image: UIImage, cacheKey: String) {
        imageQueue.async { [self] in
            guard let data = image.jpegData(compressionQuality: 0.8) else {
                return
            }
            
            let fileURL = diskCacheURL.appendingPathComponent(cacheKey)
            
            // Ignore errors - disk cache is optional
            try? data.write(to: fileURL)
        }
    }
    
    /// Prefetch image (non-blocking, caches for later use)
    func prefetchImage(from path: String, size: CGSize? = nil) {
        Task {
            _ = try? await loadImage(from: path, size: size)
        }
    }
    
    /// Clear memory cache
    func clearMemoryCache() {
        memoryCache.removeAllObjects()
    }
    
    /// Clear disk cache
    func clearDiskCache() {
        try? FileManager.default.removeItem(at: diskCacheURL)
        try? FileManager.default.createDirectory(at: diskCacheURL, withIntermediateDirectories: true)
    }
}

enum ImagePipelineError: LocalizedError {
    case invalidImageData
    
    var errorDescription: String? {
        "Invalid image data"
    }
}
