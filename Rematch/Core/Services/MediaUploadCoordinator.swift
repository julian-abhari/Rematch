//
//  MediaUploadCoordinator.swift
//  Rematch
//
//  Upload orchestration for match media - uploads happen AFTER match doc exists
//

import Foundation
import UIKit
import Combine

/// Upload state for a single media item
enum MediaUploadState {
    case queued
    case uploading(progress: Double)
    case failed(String)  // Use String for error description (Error is not Equatable)
    case done(path: String, thumbPath: String?)
    
    static func == (lhs: MediaUploadState, rhs: MediaUploadState) -> Bool {
        switch (lhs, rhs) {
        case (.queued, .queued): return true
        case (.uploading(let p1), .uploading(let p2)): return p1 == p2
        case (.failed(let e1), .failed(let e2)): return e1 == e2
        case (.done(let p1, let t1), .done(let p2, let t2)): return p1 == p2 && t1 == t2
        default: return false
        }
}

/// Media item awaiting upload
struct PendingUploadItem: Identifiable {
    let id = UUID()
    let url: URL
    let type: PendingMediaItem.MediaType
    var state: MediaUploadState = .queued
}

/// Coordinator for managing media uploads with retry and cancel support
final class MediaUploadCoordinator: ObservableObject {
    private var uploadTasks: [UUID: StorageUploadTask] = [:]
    
    /// Queue of pending uploads
    @Published var pendingItems: [PendingUploadItem] = []
    
    /// Active uploads with progress
    var activeUploads: [(id: UUID, state: MediaUploadState)] {
        pendingItems.compactMap { item in
            guard case .uploading(let progress) = item.state else { return nil }
            return (id: item.id, state: .uploading(progress: progress))
        }
    }
    
    /// Total progress across all uploads (0.0 to 1.0)
    var overallProgress: Double {
        guard !pendingItems.isEmpty else { return 1.0 }
        
        let uploadProgress = pendingItems.reduce(0.0) { total, item in
            switch item.state {
            case .queued: return total + 0.0
            case .uploading(let progress): return total + progress
            case .failed: return total + 0.0
            case .done: return total + 1.0
            }
        }
        
        return uploadProgress / Double(pendingItems.count)
    }
    
    /// Check if any uploads are in progress
    var isUploading: Bool {
        pendingItems.contains { item in
            switch item.state {
            case .queued, .uploading: return true
            case .failed, .done: return false
            }
        }
    }
    
    /// Check if all uploads are complete (done or failed)
    var isComplete: Bool {
        !isUploading
    }
    
    /// Add items to the upload queue
    func addItems(_ items: [PendingMediaItem]) {
        for item in items {
            pendingItems.append(PendingUploadItem(url: item.url, type: item.type))
        }
    }
    
    /// Start all queued uploads for a match (called AFTER match doc exists)
    func startUploads(forMatchId matchId: String, storageService: StorageService) async {
        let queuedItems = pendingItems.filter { $0.state == .queued }
        
        for item in queuedItems {
            await uploadItem(item, matchId: matchId, storageService: storageService)
        }
    }
    
    /// Upload a single item with progress tracking
    private func uploadItem(_ item: PendingUploadItem, matchId: String, storageService: StorageService) async {
        // Update state to uploading
        updateState(item.id, .uploading(progress: 0.0))
        
        do {
            let (path, thumbPath) = try await withTaskCancellationHandler {
                // Create upload task for progress tracking
                let destination: StorageDestination = .matchMedia(
                    matchId: matchId,
                    mediaType: item.type == .video ? .video : .photo
                )
                
                if item.type == .video {
                    return try await storageService.uploadVideo(
                        url: item.url,
                        destination: destination,
                        progress: { [weak self] progress in
                            self?.updateState(item.id, .uploading(progress: progress))
                        }
                    )
                } else {
                    let data = try Data(contentsOf: item.url)
                    let path = try await storageService.uploadPhoto(
                        data: data,
                        destination: destination,
                        progress: { [weak self] progress in
                            self?.updateState(item.id, .uploading(progress: progress))
                        }
                    )
                    return (path, nil)
                }
            } onCancel: {
                self.cancelUpload(item.id)
            }
            
            updateState(item.id, .done(path: path, thumbPath: thumbPath))
        } catch is CancellationError {
            // Cancelled - keep as queued for retry
            updateState(item.id, .queued)
        } catch {
            updateState(item.id, .failed(error))
        }
    }
    
    /// Retry failed uploads
    func retryFailed(storageService: StorageService) async {
        let failedItems = pendingItems.filter { 
            if case .failed = $0.state { return true }
            return false
        }
        
        for item in failedItems {
            // Reset state to queued
            updateState(item.id, .queued)
        }
        
        // Re-process as new uploads (caller should provide matchId)
    }
    
    /// Cancel a specific upload
    func cancelUpload(_ id: UUID) {
        if let index = pendingItems.firstIndex(where: { $0.id == id }) {
            // Mark as queued (can be retried) instead of failed
            pendingItems[index].state = .queued
        }
    }
    
    /// Cancel all uploads
    func cancelAll() {
        for item in pendingItems where item.state == .uploading {
            uploadTasks[item.id]?.cancel()
        }
    }
    
    /// Get successful uploads as MediaItems
    func getSuccessfulUploads() -> [MediaItem] {
        pendingItems.compactMap { item in
            switch item.state {
            case .done(let path, let thumbPath):
                return MediaItem(
                    type: item.type == .photo ? .photo : .video,
                    path: path,
                    thumbPath: thumbPath
                )
            default:
                return nil
            }
        }
    }
    
    /// Clear completed uploads from queue
    func clearCompleted() {
        pendingItems = pendingItems.filter { item in
            switch item.state {
            case .queued, .uploading, .failed: return true
            case .done: return false
            }
        }
    }
    
    private func updateState(_ id: UUID, _ state: MediaUploadState) {
        if let index = pendingItems.firstIndex(where: { $0.id == id }) {
            pendingItems[index].state = state
        }
    }
}

/// Wrapper for storage upload task with cancel support
final class StorageUploadTask {
    var isCancelled = false
    
    func cancel() {
        isCancelled = true
    }
}
