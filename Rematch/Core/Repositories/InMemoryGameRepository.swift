//
//  InMemoryGameRepository.swift
//  Rematch
//
//  In-memory implementation of GameRepository for previews and tests
//

import Foundation

/// In-memory game repository with realistic seed data
final class InMemoryGameRepository: GameRepository {
    private var games: [String: Game] = [:]
    private var userLibraries: [String: Set<String>] = [:] // uid -> gameId set
    private var userHouseRules: [String: String] = [:] // "uid_gameId" -> rules
    
    init() {
        seedData()
    }
    
    private func seedData() {
        // Seed global catalog games
        let chess = Game(
            id: "chess",
            title: "Chess",
            kind: .board,
            mode: .versus,
            createdBy: "user_raptor_001",
            createdAt: Date().addingTimeInterval(-86400 * 60)
        )
        
        let marioKart = Game(
            id: "mario-kart",
            title: "Mario Kart 8 Deluxe",
            kind: .video,
            mode: .versus,
            createdBy: "user_tricera_002",
            createdAt: Date().addingTimeInterval(-86400 * 50)
        )
        
        let catan = Game(
            id: "catan",
            title: "Catan",
            kind: .board,
            mode: .versus,
            createdBy: "user_raptor_001",
            createdAt: Date().addingTimeInterval(-86400 * 45)
        )
        
        let stardewValley = Game(
            id: "stardew-valley",
            title: "Stardew Valley",
            kind: .video,
            mode: .coop,
            createdBy: "user_raptor_001",
            createdAt: Date().addingTimeInterval(-86400 * 40)
        )
        
        games[chess.id] = chess
        games[marioKart.id] = marioKart
        games[catan.id] = catan
        games[stardewValley.id] = stardewValley
        
        // Seed user libraries
        userLibraries["user_raptor_001"] = [chess.id, marioKart.id, catan.id, stardewValley.id]
        userLibraries["user_tricera_002"] = [chess.id, marioKart.id]
        
        // Seed house rules
        userHouseRules["user_raptor_001_chess"] = "No castling on first move"
        userHouseRules["user_raptor_001_mario-kart"] = "Blue shell limit: 1 per race"
    }
    
    func getOrCreateGame(title: String, kind: GameKind, mode: GameMode, createdBy: String) async throws -> Game {
        let slugId = Game.slugId(from: title)
        
        // Check if exists
        if let existing = games[slugId] {
            return existing
        }
        
        // Create new
        let game = Game(
            id: slugId,
            title: title,
            kind: kind,
            mode: mode,
            createdBy: createdBy,
            createdAt: Date()
        )
        
        games[slugId] = game
        return game
    }
    
    func getGame(id: String) async throws -> Game? {
        games[id]
    }
    
    func searchGames(query: String, limit: Int) async throws -> [Game] {
        let lowerQuery = query.lowercased()
        return games.values
            .filter { $0.titleLower.hasPrefix(lowerQuery) }
            .prefix(limit)
            .sorted { $0.title < $1.title }
    }
    
    func getLibraryGames(uid: String) async throws -> [Game] {
        let gameIds = userLibraries[uid] ?? []
        return gameIds.compactMap { games[$0] }
    }
    
    func addToLibrary(uid: String, gameId: String) async throws {
        if userLibraries[uid] == nil {
            userLibraries[uid] = []
        }
        userLibraries[uid]?.insert(gameId)
    }
    
    func getHouseRules(uid: String, gameId: String) async throws -> String? {
        userHouseRules["\(uid)_\(gameId)"]
    }
    
    func updateHouseRules(uid: String, gameId: String, houseRules: String?) async throws {
        if houseRules == nil {
            userHouseRules.removeValue(forKey: "\(uid)_\(gameId)")
        } else {
            userHouseRules["\(uid)_\(gameId)"] = houseRules
        }
    }
    
    func isInLibrary(uid: String, gameId: String) async throws -> Bool {
        userLibraries[uid]?.contains(gameId) ?? false
    }
    
    func observeLibraryGames(uid: String) -> AsyncStream<[Game]> {
        AsyncStream { continuation in
            Task {
                if let games = try? await self.getLibraryGames(uid: uid) {
                    continuation.yield(games)
                }
                continuation.finish()
            }
        }
    }
    
    func getMyGames(uid: String, matchRepository: MatchRepository) async throws -> [Game] {
        // Get library games
        let libraryGames = try await getLibraryGames(uid: uid)
        
        // Get user's matches and extract game IDs (mock implementation)
        // In a real in-memory repo, we'd need match data - for now return library games
        let matches = try await matchRepository.getMatches(for: uid)
        let matchGameIds = Set(matches.compactMap { $0.gameId })
        
        // Fetch global games for match game IDs (excluding those already in library)
        let libraryGameIds = Set(libraryGames.map { $0.id })
        var games: [Game] = libraryGames
        
        for gameId in matchGameIds {
            if !libraryGameIds.contains(gameId) {
                if let game = try? await getGame(id: gameId) {
                    games.append(game)
                }
            }
        }
        
        return games.sorted { $0.title < $1.title }
    }
    
    func setCoverPath(gameId: String, path: String) async throws {
        if var game = games[gameId] {
            game.coverPhotoPath = path
            games[gameId] = game
        }
    }
}
