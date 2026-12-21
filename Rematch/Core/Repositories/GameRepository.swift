//
//  GameRepository.swift
//  Rematch
//
//  Global game catalog repository protocol
//

import Foundation

/// Repository for game operations
protocol GameRepository {
    /// Get or create a game by title (transactional - returns existing if title matches)
    func getOrCreateGame(title: String, kind: GameKind, mode: GameMode, createdBy: String) async throws -> Game
    
    /// Get a game by ID
    func getGame(id: String) async throws -> Game?
    
    /// Search games by title prefix (typeahead)
    func searchGames(query: String, limit: Int) async throws -> [Game]
    
    /// Get user's library games (games they've added or customized)
    func getLibraryGames(uid: String) async throws -> [Game]
    
    /// Add a game to user's library (creates personal entry)
    func addToLibrary(uid: String, gameId: String) async throws
    
    /// Get user's private house rules for a game
    func getHouseRules(uid: String, gameId: String) async throws -> String?
    
    /// Update user's house rules for a game
    func updateHouseRules(uid: String, gameId: String, houseRules: String?) async throws
    
    /// Check if a game is in user's library
    func isInLibrary(uid: String, gameId: String) async throws -> Bool
    
    /// Listen to library games changes (live updates)
    func observeLibraryGames(uid: String) -> AsyncStream<[Game]>
    
    /// Get user's "My Games" - union of library games and games from their matches
    func getMyGames(uid: String, matchRepository: MatchRepository) async throws -> [Game]
    
    /// Update game cover photo path (creator only, allowed by storage rules)
    func setCoverPath(gameId: String, path: String) async throws
}
