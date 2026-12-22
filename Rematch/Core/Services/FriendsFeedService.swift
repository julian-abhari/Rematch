//
//  FriendsFeedService.swift
//  Rematch
//
//  Pure function for fetching friends feed - chunked array-contains-any queries
//

import Foundation

/// Friends feed entry with enriched data
struct FriendFeedEntry: Identifiable {
    var id: String  // Match ID
    var match: Match
    var primaryActorName: String  // Name of the main player (for display like "Shawn beat Alex")
    var primaryActorAvatar: AvatarConfig
    var secondaryActorName: String?  // Optional second player name
    var primaryActorId: String = ""
    var secondaryActorId: String?
    
    init(match: Match, primaryActorName: String, primaryActorAvatar: AvatarConfig, secondaryActorName: String?,
         primaryActorId: String = "", secondaryActorId: String? = nil) {
        self.primaryActorId = primaryActorId
        self.secondaryActorId = secondaryActorId
        self.id = match.id
        self.match = match
        self.primaryActorName = primaryActorName
        self.primaryActorAvatar = primaryActorAvatar
        self.secondaryActorName = secondaryActorName
    }
}

/// Service for fetching friends feed - pure functions over closures
enum FriendsFeedService {
    
    /// Fetch chunk of matches for given friend IDs (uses array-contains-any)
    typealias FetchChunk = @Sendable ([String]) async throws -> [Match]
    
    /// Maximum chunk size for array-contains-any queries (Firestore limit)
    static let maxChunkSize = 30
    
    /// Fetch all friends feed matches, chunking friendIds if necessary
    /// - Parameters:
    ///   - friendIds: List of friend UIDs to fetch matches for
    ///   - currentUserId: Current user's UID (to exclude their own matches)
    ///   - fetchChunk: Closure that performs the actual Firestore query
    /// - Returns: Sorted list of matches (by playedAt descending), excluding user's own matches
    static func fetchFriendsFeed(
        friendIds: [String],
        currentUserId: String,
        limit: Int? = nil,
        fetchChunk: @escaping FetchChunk
    ) async throws -> [Match] {
        // Chunk friendIds into groups of maxChunkSize
        let chunks = chunkArray(friendIds, size: maxChunkSize)
        
        // Fetch all chunks in parallel
        let results = try await withThrowingTaskGroup(of: [Match].self) { group in
            for chunk in chunks {
                group.addTask {
                    try await fetchChunk(chunk)
                }
            }
            
            var allMatches: [Match] = []
            for try await matches in group {
                allMatches.append(contentsOf: matches)
            }
            return allMatches
        }
        
        // Dedupe by id (a match between friends in different chunks is returned by both queries),
        // then drop matches the current user is in.
        var seen = Set<String>()
        let filtered = results.filter { !$0.participantIds.contains(currentUserId) && seen.insert($0.id).inserted }
        
        // Sort by playedAt descending, THEN limit (so the cut never drops newer matches from a later chunk)
        let sorted = filtered.sorted { $0.playedAt > $1.playedAt }
        if let limit { return Array(sorted.prefix(limit)) }
        return sorted
    }

    /// Merge per-chunk snapshots (live listeners): dedupe, drop own matches, sort newest first.
    static func merge(chunks: [[Match]], currentUserId: String, limit: Int? = nil) -> [Match] {
        var seen = Set<String>()
        let all = chunks.flatMap { $0 }.filter { !$0.participantIds.contains(currentUserId) && seen.insert($0.id).inserted }
        let sorted = all.sorted { $0.playedAt > $1.playedAt }
        if let limit { return Array(sorted.prefix(limit)) }
        return sorted
    }

    /// Per-chunk query limit: over-fetch because the user's own matches are dropped client-side.
    static func chunkQueryLimit(for limit: Int) -> Int { min(max(limit * 3, 60), 150) }
    
    /// Chunk an array into smaller arrays of specified size
    static func chunkArray<T>(_ array: [T], size: Int) -> [[T]] {
        guard !array.isEmpty else { return [] }
        
        var chunks: [[T]] = []
        var remaining = array
        
        while !remaining.isEmpty {
            let chunkSize = min(size, remaining.count)
            chunks.append(Array(remaining.prefix(chunkSize)))
            remaining.removeFirst(chunkSize)
        }
        
        return chunks
    }
    
    /// Enrich feed entries with actor information for display
    /// - Parameters:
    ///   - matches: Raw match list from feed query
    ///   - userNames: Closure to fetch user display name by UID
    ///   - userAvatars: Closure to fetch user avatar config by UID
    /// - Returns: Enriched feed entries ready for display
    static func enrichFeedEntries(
        matches: [Match],
        currentUserId: String = "",
        userNames: @escaping @Sendable (String) async throws -> String,
        userAvatars: @escaping @Sendable (String) async throws -> AvatarConfig
    ) async throws -> [FriendFeedEntry] {
        // Batch profile lookups: each distinct uid is fetched exactly once (in parallel).
        let uids = Set(matches.flatMap(\.participantIds)).subtracting([currentUserId])
        var profiles: [String: (name: String, avatar: AvatarConfig)] = [:]
        await withTaskGroup(of: (String, String, AvatarConfig)?.self) { group in
            for uid in uids {
                group.addTask {
                    guard let name = try? await userNames(uid), let avatar = try? await userAvatars(uid) else { return nil }
                    return (uid, name, avatar)
                }
            }
            for await result in group {
                if let (uid, name, avatar) = result { profiles[uid] = (name, avatar) }
            }
        }
        
        var entries: [FriendFeedEntry] = []
        for match in matches {
            let participantUids = match.participantIds.filter { $0 != currentUserId }
            guard let firstUid = participantUids.first else { continue }
            
            let primaryUid: String
            if match.result.type == .win, let winner = match.result.winnerUids?.first, participantUids.contains(winner) {
                primaryUid = winner
            } else {
                primaryUid = firstUid
            }
            let secondaryUid = participantUids.first { $0 != primaryUid }
            guard let primary = profiles[primaryUid] else { continue }
            
            entries.append(FriendFeedEntry(
                match: match,
                primaryActorName: primary.name,
                primaryActorAvatar: primary.avatar,
                secondaryActorName: secondaryUid.flatMap { profiles[$0]?.name },
                primaryActorId: primaryUid,
                secondaryActorId: secondaryUid
            ))
        }
        return entries
    }
    
    /// Format a friend feed entry for display (e.g., "Shawn beat Alex at Catan")
    static func formatFeedRowText(_ entry: FriendFeedEntry) -> String {
        switch entry.match.result.type {
        case .win:
            let game = entry.match.gameTitle ?? "a game"
            if let secondary = entry.secondaryActorName,
               let winners = entry.match.result.winnerUids,
               let secondaryId = entry.secondaryActorId, winners.contains(secondaryId), !winners.contains(entry.primaryActorId) {
                return "\(secondary) beat \(entry.primaryActorName) at \(game)"
            }
            if let secondary = entry.secondaryActorName {
                return "\(entry.primaryActorName) beat \(secondary) at \(game)"
            }
            return "\(entry.primaryActorName) won at \(game)"
        case .draw:
            if let secondary = entry.secondaryActorName {
                return "\(entry.primaryActorName) drew with \(secondary) at \(entry.match.gameTitle ?? "a game")"
            }
            return "\(entry.primaryActorName) drew at \(entry.match.gameTitle ?? "a game")"
        case .coopWin:
            return "\(entry.primaryActorName) and friends won \(entry.match.gameTitle ?? "a game")"
        case .coopLoss:
            return "\(entry.primaryActorName) and friends lost \(entry.match.gameTitle ?? "a game")"
        case .progress:
            return "\(entry.primaryActorName) made progress in \(entry.match.gameTitle ?? "a game")"
        }
    }
}
