//
//  InMemoryStorageService.swift
//  Rematch
//
//  In-memory StorageService for previews, tests, and `-useInMemory`. Simulates progress and
//  honors Task cancellation so the upload UI (progress, cancel, retry) can be exercised offline.
//

import Foundation
import UIKit

final class InMemoryStorageService: StorageService, @unchecked Sendable {
    private let lock = NSLock()
    private var files: [String: Data] = [:]

    /// Fail the next N uploads (lets previews/self-checks exercise Retry).
    var failNextUploads = 0
    /// Per-step delay used to simulate network progress.
    var stepDelay: Duration = .milliseconds(120)

    private func store(_ data: Data, at path: String) {
        lock.lock(); files[path] = data; lock.unlock()
    }

    private func simulate(progress: UploadProgressHandler?) async throws {
        lock.lock()
        let shouldFail = failNextUploads > 0
        if shouldFail { failNextUploads -= 1 }
        lock.unlock()
        for step in 1...5 {
            try await Task.sleep(for: stepDelay)
            progress?(Double(step) / 5)
            if shouldFail && step == 3 { throw StorageError.uploadFailed(NSError(domain: "InMemoryStorage", code: -1, userInfo: [NSLocalizedDescriptionKey: "Simulated network failure"])) }
        }
    }

    func uploadPhoto(data: Data, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String {
        guard let jpeg = ImageDownsampler.jpegData(from: data, maxPixel: 2048, quality: 0.8) else {
            throw StorageError.invalidImageData
        }
        try await simulate(progress: progress)
        store(jpeg, at: destination.path)
        return destination.path
    }

    func uploadVideo(url: URL, destination: StorageDestination, progress: UploadProgressHandler?) async throws -> String {
        try await simulate(progress: progress)
        store((try? Data(contentsOf: url, options: .mappedIfSafe)) ?? Data(), at: destination.path)
        return destination.path
    }

    func generateVideoThumbnail(url: URL) async throws -> Data {
        (try? await VideoThumbnail.jpegData(for: url))
            ?? UIImage.imageWithColor(.gray).jpegData(compressionQuality: 0.7) ?? Data()
    }

    func uploadGameCover(data: Data, gameId: String) async throws -> String {
        return try await uploadPhoto(data: data, destination: .gameCover(gameId: gameId), progress: nil)
    }

    func uploadMatchMedia(url: URL, matchId: String, progress: UploadProgressHandler?) async throws -> (path: String, thumbPath: String?) {
        let isVideo = ["mp4", "mov", "m4v"].contains(url.pathExtension.lowercased())
        if isVideo {
            let destination = StorageDestination.matchMedia(matchId: matchId, mediaType: .video)
            let path = try await uploadVideo(url: url, destination: destination, progress: progress)
            let thumb = try await generateVideoThumbnail(url: url)
            store(thumb, at: destination.thumbPath)
            return (path, destination.thumbPath)
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let destination = StorageDestination.matchMedia(matchId: matchId, mediaType: .photo)
        let path = try await uploadPhoto(data: data, destination: destination, progress: progress)
        var thumbPath: String?
        if let thumb = ImageDownsampler.jpegData(from: data, maxPixel: StorageDestination.thumbMaxPixel, quality: 0.7) {
            store(thumb, at: destination.thumbPath)
            thumbPath = destination.thumbPath
        }
        return (path, thumbPath)
    }

    func downloadData(path: String) async throws -> Data {
        lock.lock(); defer { lock.unlock() }
        guard let data = files[path] else {
            throw StorageError.downloadFailed(NSError(domain: "InMemoryStorage", code: 404))
        }
        return data
    }

    /// Test/diagnostic: does an object exist at this path?
    func contains(path: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return files[path] != nil
    }

    var storedPaths: [String] {
        lock.lock(); defer { lock.unlock() }
        return Array(files.keys)
    }

    func deleteMedia(path: String) async throws {
        lock.lock(); files[path] = nil; lock.unlock()
    }
}
