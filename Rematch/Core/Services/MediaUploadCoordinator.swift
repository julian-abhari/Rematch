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
import UIKit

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

    /// Videos are exported/compressed before any bytes move; the first ~5% of progress is that stage.
    /// UI shows "Preparing video…" while this is true.
    var isPreparing: Bool {
        guard type == .video, case .uploading(let p) = state else { return false }
        return p < 0.05
    }
}

@MainActor
final class MediaUploadCoordinator: ObservableObject {
    @Published private(set) var pendingItems: [PendingUploadItem] = []

    private var tasks: [UUID: Task<Void, Never>] = [:]
    /// Current attempt number per item. A finished task only applies if it is still the current attempt
    /// (fixes Retry-while-cancelling leaving the item stuck in `.queued`).
    private var attempts: [UUID: Int] = [:]
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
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
        // A cancelled attempt may still be winding down; supersede it instead of waiting for it.
        tasks[id]?.cancel()
        tasks[id] = nil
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

    // MARK: - Lifecycle (dismiss / abandon)

    /// Number of items that finished uploading but whose media has not been attached by the caller yet.
    var unattachedCount: Int { doneCount }

    /// Suspends until every launched upload has settled (done / failed / cancelled).
    func waitUntilSettled() async {
        while true {
            let running = Array(tasks.values)
            if running.isEmpty { return }
            for task in running { await task.value }
        }
    }

    /// Call when the owning sheet is dismissed while uploads are running (match doc already exists).
    /// The coordinator keeps itself alive (via `MediaUploadRegistry`), lets the uploads finish, then calls `attach`
    /// with the successfully uploaded items (the caller appends them to the match, e.g. via `updateMatch`), then deletes
    /// temp files of anything that did not upload. Nothing is orphaned and nothing the user already saw as "done" is lost.
    func continueInBackground(attach: @escaping @MainActor ([MediaItem]) async -> Void) {
        MediaUploadRegistry.shared.adopt(self, attach: attach)
    }

    /// Cancel everything, delete temp source files, and delete uploaded-but-not-attached objects from Storage.
    /// Use for an explicit "discard" (e.g. the match was never created or was deleted mid-upload).
    func cancelAndCleanUp(storage cleanupStorage: StorageService?) async {
        cancelAll()
        await waitUntilSettled()
        if let cleanupStorage {
            await MediaCleanup.delete(getSuccessfulUploads(), storage: cleanupStorage)
        }
        discardSourceFiles()
        pendingItems.removeAll()
    }

    /// Delete the temp copies of every item that has not finished (finished ones are already removed).
    func discardSourceFiles() {
        for item in pendingItems { try? FileManager.default.removeItem(at: item.url) }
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
        let attempt = (attempts[id] ?? 0) + 1
        attempts[id] = attempt
        beginBackgroundExecutionIfNeeded()
        setState(id, .uploading(progress: 0))
        tasks[id] = Task { [weak self] in
            let result: Result<(path: String, thumbPath: String?), Error>
            do {
                let handler: UploadProgressHandler = { progress in
                    Task { @MainActor [weak self] in self?.progressed(id, attempt: attempt, progress) }
                }
                result = .success(try await storage.uploadMatchMedia(url: item.url, matchId: matchId, progress: handler))
            } catch {
                result = .failure(error)
            }
            self?.finished(id, attempt: attempt, result)
        }
    }

    private func progressed(_ id: UUID, attempt: Int, _ value: Double) {
        // Ignore late progress after cancel/fail/done or from a superseded attempt
        guard attempts[id] == attempt, case .uploading = pendingItems.first(where: { $0.id == id })?.state else { return }
        setState(id, .uploading(progress: min(max(value, 0), 1)))
    }

    private func finished(_ id: UUID, attempt: Int, _ result: Result<(path: String, thumbPath: String?), Error>) {
        guard attempts[id] == attempt else {
            // Superseded by a retry. If this stale attempt still managed to upload, remove its object.
            if case .success(let uploaded) = result, let storage {
                Task { await MediaCleanup.delete(paths: [uploaded.path, uploaded.thumbPath].compactMap { $0 }, storage: storage) }
            }
            return
        }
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
        endBackgroundExecutionIfIdle()
    }

    // MARK: - Background execution (a few extra seconds when the app is backgrounded mid-upload)

    private func beginBackgroundExecutionIfNeeded() {
        guard backgroundTask == .invalid else { return }
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "MediaUpload") { [weak self] in
            // Time is up: cancel so items become retryable instead of silently dying.
            Task { @MainActor in
                self?.cancelAll()
                self?.endBackgroundExecutionIfIdle(force: true)
            }
        }
    }

    private func endBackgroundExecutionIfIdle(force: Bool = false) {
        guard backgroundTask != .invalid, force || !isUploading else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func setState(_ id: UUID, _ state: MediaUploadState) {
        if let index = pendingItems.firstIndex(where: { $0.id == id }) { pendingItems[index].state = state }
    }
}

/// Keeps coordinators alive after their sheet is dismissed so uploads finish and attach (see `continueInBackground`).
@MainActor
final class MediaUploadRegistry {
    static let shared = MediaUploadRegistry()
    private var adopted: [ObjectIdentifier: MediaUploadCoordinator] = [:]
    /// Settles when the last adopted session finished (used by self-checks).
    private(set) var activeCount = 0

    func adopt(_ coordinator: MediaUploadCoordinator, attach: @escaping @MainActor ([MediaItem]) async -> Void) {
        let key = ObjectIdentifier(coordinator)
        guard adopted[key] == nil else { return }
        adopted[key] = coordinator
        activeCount += 1
        Task { [weak self] in
            await coordinator.waitUntilSettled()
            let items = coordinator.getSuccessfulUploads()
            if !items.isEmpty { await attach(items) }
            coordinator.discardSourceFiles()   // failed/cancelled leftovers
            self?.adopted[key] = nil
            self?.activeCount -= 1
        }
    }

    /// Await all adopted sessions (diagnostics/tests).
    func waitForAll() async {
        while activeCount > 0 { try? await Task.sleep(for: .milliseconds(20)) }
    }
}
