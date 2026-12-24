//
//  ImagePipeline.swift
//  Rematch
//
//  Shared image pipeline: in-memory cache + disk cache + in-flight de-duplication.
//  Images are downsampled with ImageIO (never decoded at full size) off the main thread.
//  Bytes come from the injected StorageService, so views never touch Firebase directly and
//  in-memory/preview mode works.
//

import Foundation
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// ImageIO helpers (no UIKit decode of the full-size bitmap).
enum ImageDownsampler {
    /// Downsampled UIImage whose longest side is at most `maxPixel` pixels. EXIF orientation applied.
    static func image(from data: Data, maxPixel: CGFloat) -> UIImage? {
        let options: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithData(data as CFData, options as CFDictionary) else { return nil }
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    /// Re-encodes as JPEG at a bounded size. Metadata (EXIF/GPS) is not copied.
    static func jpegData(from data: Data, maxPixel: Int, quality: CGFloat) -> Data? {
        guard let image = image(from: data, maxPixel: CGFloat(maxPixel)) else { return nil }
        return image.jpegData(compressionQuality: quality)
    }
}

enum ImagePipelineError: LocalizedError {
    case notConfigured
    case invalidImageData

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Image loading is not ready yet"
        case .invalidImageData: "Invalid image data"
        }
    }
}

final class ImagePipeline: @unchecked Sendable {
    static let shared = ImagePipeline()

    private let memoryCache = NSCache<NSString, UIImage>()
    private let diskCacheURL: URL
    private let lock = NSLock()
    private var storage: StorageService?
    private var inFlight: [String: Task<UIImage, Error>] = [:]

    private init() {
        memoryCache.countLimit = 150
        memoryCache.totalCostLimit = 64 * 1024 * 1024
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        diskCacheURL = caches.appendingPathComponent("ImagePipeline", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskCacheURL, withIntermediateDirectories: true)
        let dir = diskCacheURL
        DispatchQueue.global(qos: .utility).async { Self.sweep(directory: dir) }
    }

    /// Drops cached files older than 30 days, then oldest-first until the cache is under 150 MB.
    static func sweep(directory: URL, maxAge: TimeInterval = 30 * 86_400, maxBytes: Int = 150 * 1024 * 1024) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: keys) else { return }
        var entries: [(url: URL, date: Date, size: Int)] = files.compactMap { url in
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
            return (url, v.contentModificationDate ?? .distantPast, v.fileSize ?? 0)
        }
        let cutoff = Date().addingTimeInterval(-maxAge)
        for e in entries where e.date < cutoff { try? FileManager.default.removeItem(at: e.url) }
        entries = entries.filter { $0.date >= cutoff }.sorted { $0.date < $1.date }
        var total = entries.reduce(0) { $0 + $1.size }
        for e in entries where total > maxBytes {
            try? FileManager.default.removeItem(at: e.url)
            total -= e.size
        }
    }

    /// Set once by `AppEnvironment` so the pipeline reads bytes through the app's StorageService.
    func configure(storage: StorageService) {
        lock.lock(); defer { lock.unlock() }
        self.storage = storage
    }

    /// Cached image whose longest side is at most `maxPixel` pixels.
    func image(path: String, maxPixel: CGFloat = 800) async throws -> UIImage {
        // Bucket sizes so a thumb and a slightly different request share one cache entry
        let bucket = maxPixel <= 480 ? 480 : (maxPixel <= 1200 ? 1200 : 2400)
        let maxPixel = CGFloat(bucket)
        let key = "\(path)#\(bucket)"
        if let hit = memoryCache.object(forKey: key as NSString) { return hit }

        lock.lock()
        let existing = inFlight[key]
        let service = storage
        lock.unlock()
        if let existing { return try await existing.value }

        guard let service else { throw ImagePipelineError.notConfigured }
        let task = Task<UIImage, Error> { [self] in
            if let disk = loadFromDisk(key: key) {
                memoryCache.setObject(disk, forKey: key as NSString, cost: Self.cost(disk))
                return disk
            }
            let data = try await service.downloadData(path: path)
            try Task.checkCancellation()
            guard let image = ImageDownsampler.image(from: data, maxPixel: maxPixel) else {
                throw ImagePipelineError.invalidImageData
            }
            memoryCache.setObject(image, forKey: key as NSString, cost: Self.cost(image))
            saveToDisk(image, key: key)
            return image
        }
        lock.lock(); inFlight[key] = task; lock.unlock()
        defer { lock.lock(); inFlight[key] = nil; lock.unlock() }
        return try await task.value
    }

    /// Downloads a Storage path (e.g. a video) to a temp file and returns its URL.
    func file(path: String) async throws -> URL {
        lock.lock(); let service = storage; lock.unlock()
        guard let service else { throw ImagePipelineError.notConfigured }
        return try await service.downloadFile(path: path)
    }

    /// Streaming URL for video playback (see `StorageService.playbackURL`).
    func playbackURL(path: String) async throws -> URL {
        lock.lock(); let service = storage; lock.unlock()
        guard let service else { throw ImagePipelineError.notConfigured }
        return try await service.playbackURL(path: path)
    }

    /// Compatibility shim for callers that think in points.
    func loadImage(from path: String, size: CGSize? = nil) async throws -> UIImage {
        let side = size.map { max($0.width, $0.height) } ?? 2048
        return try await image(path: path, maxPixel: side)
    }

    func prefetchImage(from path: String, size: CGSize? = nil) {
        Task(priority: .utility) { _ = try? await loadImage(from: path, size: size) }
    }

    /// Forget a path whose bytes were replaced in place (game covers).
    func invalidate(path: String) {
        for bucket in [480, 1200, 2400] {
            let key = "\(path)#\(bucket)"
            memoryCache.removeObject(forKey: key as NSString)
            try? FileManager.default.removeItem(at: fileURL(key))
        }
    }

    func clearMemoryCache() { memoryCache.removeAllObjects() }

    func clearDiskCache() {
        try? FileManager.default.removeItem(at: diskCacheURL)
        try? FileManager.default.createDirectory(at: diskCacheURL, withIntermediateDirectories: true)
    }

    // MARK: - Disk cache

    private static func cost(_ image: UIImage) -> Int {
        Int(image.size.width * image.scale * image.size.height * image.scale * 4)
    }

    private func fileURL(_ key: String) -> URL {
        let safe = key.map { $0.isLetter || $0.isNumber || $0 == "." ? String($0) : "_" }.joined()
        return diskCacheURL.appendingPathComponent(safe + ".jpg")
    }

    private func loadFromDisk(key: String) -> UIImage? {
        guard let data = try? Data(contentsOf: fileURL(key), options: .mappedIfSafe) else { return nil }
        return UIImage(data: data)
    }

    private func saveToDisk(_ image: UIImage, key: String) {
        guard let data = image.jpegData(compressionQuality: 0.85) else { return }
        try? data.write(to: fileURL(key), options: .atomic)
    }
}
