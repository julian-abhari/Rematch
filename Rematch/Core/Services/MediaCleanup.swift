//
//  MediaCleanup.swift
//  Rematch
//
//  Best-effort deletion of Storage objects that belong to media the app no longer references.
//  Storage rules authorize `matches/{id}/*` only while the match document exists, so cleanup for a deleted
//  match MUST run BEFORE the match doc is deleted (see `deleteMatchAndMedia`).
//

import Foundation

enum MediaCleanup {
    /// All Storage paths referenced by media items (file + thumbnail).
    static func paths(for media: [MediaItem]) -> [String] {
        media.flatMap { item -> [String] in
            var out = [item.path]
            if let thumb = item.thumbPath { out.append(thumb) }
            return out
        }
    }

    /// Deletes objects, ignoring individual failures (already gone, offline). Returns the number deleted.
    @discardableResult
    static func delete(paths: [String], storage: StorageService) async -> Int {
        var deleted = 0
        for path in Set(paths) where !path.isEmpty {
            if (try? await storage.deleteMedia(path: path)) != nil { deleted += 1 }
        }
        return deleted
    }

    @discardableResult
    static func delete(_ media: [MediaItem], storage: StorageService) async -> Int {
        await delete(paths: paths(for: media), storage: storage)
    }

    /// Deletes the match's media from Storage first (rules need the match doc to exist), then the match.
    /// If the match delete throws, the media is already gone; callers show the error and the match keeps broken tiles
    /// until the retry succeeds, which is the safer order (the opposite order orphans billed, unreachable files forever).
    static func deleteMatchAndMedia(_ match: Match, matchRepository: MatchRepository, storage: StorageService) async throws {
        await delete(match.media, storage: storage)
        try await matchRepository.deleteMatch(id: match.id)
    }
}
