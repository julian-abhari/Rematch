//
//  MatchRepository.swift
//  Rematch
//
//  Match operations repository protocol
//

import Foundation

/// Repository for match operations
protocol MatchRepository {
    /// Create a new match
    func createMatch(_ match: Match) async throws
    
    /// Get a match by ID
    func getMatch(id: String) async throws -> Match?
    
    /// Update a match (participants can edit)
    func updateMatch(_ match: Match) async throws
    
    /// Delete a match (participants can delete)
    func deleteMatch(id: String) async throws
    
    /// Get all matches for a user (ordered by playedAt desc)
    func getMatches(for uid: String) async throws -> [Match]
    
    /// Get matches filtered by game and user
    func getMatches(for uid: String, gameId: String) async throws -> [Match]
    
    /// Get matches with a specific friend (head-to-head)
    func getMatches(for uid: String, with friendUid: String) async throws -> [Match]
    
    /// Get matches for a tournament round
    func getMatches(forTournamentId tournamentId: String, round: Int) async throws -> [Match]
    
    /// Get friends feed (matches among friends, excluding user's own matches)
    func getFriendsFeed(for uid: String, limit: Int) async throws -> [Match]
    
    /// Listen to user's matches (live updates)
    func observeMatches(for uid: String) -> AsyncStream<[Match]>
    
    /// Listen to friends feed (live updates)
    func observeFriendsFeed(for uid: String) -> AsyncStream<[Match]>
}
