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
    
    init(match: Match, primaryActorName: String, primaryActorAvatar: AvatarConfig, secondaryActorName: String?) {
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
        
        // Filter out matches where current user is a participant
        let filtered = results.filter { !$0.participantIds.contains(currentUserId) }
        
        // Sort by playedAt descending
        return filtered.sorted { $0.playedAt > $1.playedAt }
    }
    
    /// Chunk an array into smaller arrays of specified size
    private static func chunkArray<T>(_ array: [T], size: Int) -> [[T]] {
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
        userNames: @escaping @Sendable (String) async throws -> String,
        userAvatars: @escaping @Sendable (String) async throws -> AvatarConfig
    ) async throws -> [FriendFeedEntry] {
        var entries: [FriendFeedEntry] = []
        
        for match in matches {
            // Get participant UIDs (excluding current user)
            let participantUids = match.participantIds.filter { $0 != "current_user_placeholder" }
            
            guard !participantUids.isEmpty else { continue }
            
            // Primary actor is the first participant (or winner if available)
            let primaryUid: String
            let secondaryName: String?
            
            if match.result.type == .win, let winners = match.result.winnerUids, !winners.isEmpty {
                primaryUid = winners.first!
                secondaryName = participantUids.first { $0 != primaryUid }
            } else {
                primaryUid = participantUids.first!
                secondaryName = participantUids.count > 1 ? participantUids[1] : nil
            }
            
            // Fetch user data in parallel
            let (primaryName, primaryAvatar) = try await (
                userNames(primaryUid),
                userAvatars(primaryUid)
            )
            
            let secondaryNameResolved = secondaryName != nil ? try await userNames(secondaryName!) : nil
            
            entries.append(FriendFeedEntry(
                match: match,
                primaryActorName: primaryName,
                primaryActorAvatar: primaryAvatar,
                secondaryActorName: secondaryNameResolved
            ))
        }
        
        return entries
    }
    
    /// Format a friend feed entry for display (e.g., "Shawn beat Alex at Catan")
    static func formatFeedRowText(_ entry: FriendFeedEntry) -> String {
        let action: String
        switch entry.match.result.type {
        case .win:
            if let winners = entry.match.result.winnerUids,
               let winnerName = entry.secondaryActorName,
               winners.contains(entry.secondaryActorName!) {
                // Secondary actor won
                return "\(entry.secondaryActorName ?? "Someone") beat \(entry.primaryActorName) at \(entry.match.gameTitle ?? "a game")"
            }
            return "\(entry.primaryActorName) won at \(entry.match.gameTitle ?? "a game")"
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
