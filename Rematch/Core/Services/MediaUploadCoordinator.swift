//
//  MediaUploadCoordinator.swift
//  Rematch
//
//  Upload orchestration for match media. Uploads run only AFTER the match doc exists
//  (Storage rules require it). Each item has its own Task so it can be cancelled and retried;
//  the match id is remembered so Retry works without the caller.
//

import Foundation
import Combine

/// Upload state for a single media item
enum MediaUploadState: Equatable {
    case queued
    case uploading(progress: Double)
    case failed(String)
    case cancelled
    case done(path: String, thumbPath: String?)

    var isActive: Bool {
        switch self {
        case .queued, .uploading: true
        default: false
        }
    }

    var isRetryable: Bool {
        switch self {
        case .failed, .cancelled: true
        default: false
        }
    }
}

/// Media item awaiting upload
struct PendingUploadItem: Identifiable {
    let id = UUID()
    let url: URL
    let type: PendingMediaItem.MediaType
    var state: MediaUploadState = .queued
}

@MainActor
final class MediaUploadCoordinator: ObservableObject {
    @Published private(set) var pendingItems: [PendingUploadItem] = []

    private var tasks: [UUID: Task<Void, Never>] = [:]
    private var matchId: String?
    private var storage: StorageService?

    /// Delete the temp copy of a file once it is uploaded (picker copies live in tmp).
    var deletesSourceFilesWhenDone = true

    // MARK: - Derived state

    /// Total progress across all items (0...1)
    var overallProgress: Double {
        guard !pendingItems.isEmpty else { return 1 }
        let sum = pendingItems.reduce(0.0) { total, item in
            switch item.state {
            case .uploading(let p): total + p
            case .done: total + 1
            default: total
            }
        }
        return sum / Double(pendingItems.count)
    }

    var isUploading: Bool { pendingItems.contains { $0.state.isActive } }
    var isComplete: Bool { !isUploading }
    var hasFailures: Bool { pendingItems.contains { $0.state.isRetryable } }
    var doneCount: Int { pendingItems.filter { if case .done = $0.state { true } else { false } }.count }

    // MARK: - Queue

    func addItems(_ items: [PendingMediaItem]) {
        for item in items { pendingItems.append(PendingUploadItem(url: item.url, type: item.type)) }
    }

    /// Start all queued uploads for a match (call AFTER the match doc exists). Returns when they settle.
    func startUploads(forMatchId matchId: String, storageService: StorageService) async {
        self.matchId = matchId
        self.storage = storageService
        let ids = pendingItems.filter { $0.state == .queued }.map(\.id)
        for id in ids { launch(id) }
        // Wait for everything launched so far to settle
        let running = ids.compactMap { tasks[$0] }
        for task in running { await task.value }
    }

    /// Retry one failed/cancelled item (match id is remembered).
    func retry(_ id: UUID) {
        guard let item = pendingItems.first(where: { $0.id == id }), item.state.isRetryable else { return }
        setState(id, .queued)
        launch(id)
    }

    /// Retry every failed/cancelled item and wait for them to settle.
    func retryFailed(storageService: StorageService? = nil) async {
        if let storageService { storage = storageService }
        let ids = pendingItems.filter { $0.state.isRetryable }.map(\.id)
        for id in ids { retry(id) }
        for task in ids.compactMap({ tasks[$0] }) { await task.value }
    }

    /// Cancel one item. Cancels the underlying Firebase task; the item can be retried.
    func cancelUpload(_ id: UUID) {
        tasks[id]?.cancel()
        if let item = pendingItems.first(where: { $0.id == id }), item.state.isActive {
            setState(id, .cancelled)
        }
    }

    func cancelAll() {
        for item in pendingItems where item.state.isActive { cancelUpload(item.id) }
    }

    /// Remove an item that is not uploading.
    func remove(_ id: UUID) {
        guard let item = pendingItems.first(where: { $0.id == id }), !item.state.isActive else { return }
        pendingItems.removeAll { $0.id == id }
    }

    func getSuccessfulUploads() -> [MediaItem] {
        pendingItems.compactMap { item in
            guard case .done(let path, let thumbPath) = item.state else { return nil }
            return MediaItem(type: item.type == .photo ? .photo : .video, path: path, thumbPath: thumbPath)
        }
    }

    func clearCompleted() {
        pendingItems.removeAll { if case .done = $0.state { true } else { false } }
    }

    // MARK: - Internals

    private func launch(_ id: UUID) {
        guard tasks[id] == nil, let matchId, let storage,
              let item = pendingItems.first(where: { $0.id == id }) else { return }
        setState(id, .uploading(progress: 0))
        tasks[id] = Task { [weak self] in
            let result: Result<(path: String, thumbPath: String?), Error>
            do {
                let handler: UploadProgressHandler = { progress in
                    Task { @MainActor [weak self] in self?.progressed(id, progress) }
                }
                result = .success(try await storage.uploadMatchMedia(url: item.url, matchId: matchId, progress: handler))
            } catch {
                result = .failure(error)
            }
            self?.finished(id, result)
        }
    }

    private func progressed(_ id: UUID, _ value: Double) {
        // Ignore late progress after cancel/fail/done
        guard case .uploading = pendingItems.first(where: { $0.id == id })?.state else { return }
        setState(id, .uploading(progress: min(max(value, 0), 1)))
    }

    private func finished(_ id: UUID, _ result: Result<(path: String, thumbPath: String?), Error>) {
        tasks[id] = nil
        switch result {
        case .success(let uploaded):
            setState(id, .done(path: uploaded.path, thumbPath: uploaded.thumbPath))
            if deletesSourceFilesWhenDone, let item = pendingItems.first(where: { $0.id == id }) {
                try? FileManager.default.removeItem(at: item.url)
            }
        case .failure(let error):
            if error is CancellationError || (error as? StorageError).map({ if case .videoExportCancelled = $0 { true } else { false } }) == true {
                setState(id, .cancelled)
            } else {
                setState(id, .failed(error.localizedDescription))
            }
        }
    }

    private func setState(_ id: UUID, _ state: MediaUploadState) {
        if let index = pendingItems.firstIndex(where: { $0.id == id }) { pendingItems[index].state = state }
    }
}
