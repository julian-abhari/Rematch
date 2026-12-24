//
//  GameRepository.swift
//  Rematch
//
//  Global game catalog repository protocol
//

import Foundation

/// Errors shared by both repository implementations (parity).
enum GameRepositoryError: LocalizedError, Equatable {
    case invalidTitle
    case titleTooLong
    case invalidGameId

    var errorDescription: String? {
        switch self {
        case .invalidTitle: "Enter a game title with at least one letter or number."
        case .titleTooLong: "Game titles can be at most \(Game.maxTitleLength) characters."
        case .invalidGameId: "That game couldn't be found."
        }
    }
}

/// Repository for game operations.
///
/// Identity model (identical in every implementation):
/// - A game's id IS its slug: `Game.slugId(from: title)` (bare slug, kind/mode are attributes).
///   "Catan", "catan!" and " CATAN " are the same game whatever the kind.
/// - `getOrCreateGame` returns the existing game untouched when the slug exists, otherwise the created game
///   with its real id. Empty slugs ("!!!") and titles over `Game.maxTitleLength` are rejected.
/// - Library = `users/{uid}/games/{gameId}` (addedAt, favorite, hidden, houseRules). "My Games" = library ∪ games
///   referenced by the user's matches. `addToLibrary` never overwrites an existing entry; `updateHouseRules`
///   touches only `houseRules`.
protocol GameRepository {
    /// Get or create a game by title (transactional - returns existing if the slug matches)
    func getOrCreateGame(title: String, kind: GameKind, mode: GameMode, createdBy: String) async throws -> Game
    
    /// Get a game by ID
    func getGame(id: String) async throws -> Game?
    
    /// Search games by title prefix (typeahead)
    func searchGames(query: String, limit: Int) async throws -> [Game]
    
    /// One page of the whole public catalog, ordered by `titleLower`. Pass the last game of the previous page as `after`.
    func listGames(after: Game?, limit: Int) async throws -> [Game]
    
    /// Get user's library games (games they've added or customized)
    func getLibraryGames(uid: String) async throws -> [Game]
    
    /// Add a game to user's library (creates personal entry)
    func addToLibrary(uid: String, gameId: String) async throws
    
    /// Get user's private house rules for a game
    func getHouseRules(uid: String, gameId: String) async throws -> String?
    
    /// Update user's house rules for a game
    func updateHouseRules(uid: String, gameId: String, houseRules: String?) async throws
    
    /// Take a game off the user's My Games, even one with logged matches. House rules are kept;
    /// `addToLibrary` brings it back.
    func removeFromLibrary(uid: String, gameId: String) async throws
    
    /// nil = no library entry, true = shown in My Games, false = removed by the user
    func libraryState(uid: String, gameId: String) async throws -> Bool?
    
    /// Check if a game is in user's library
    func isInLibrary(uid: String, gameId: String) async throws -> Bool
    
    /// Listen to library games changes (live updates)
    func observeLibraryGames(uid: String) -> AsyncStream<[Game]>
    
    /// Fetch many catalog games by id in one batched pass (missing ids are skipped). Result is sorted by title.
    func getGames(ids: [String]) async throws -> [Game]

    /// Get user's "My Games" - union of library games and games from the given (already fetched) matches
    func getMyGames(uid: String, matches: [Match]) async throws -> [Game]
    
    /// Save a game's title, type and mode (any signed-in user). The id never changes.
    func updateGame(_ game: Game) async throws

    /// Delete a catalog game (admins only, enforced by the rules)
    func deleteGame(id: String) async throws

    /// Update game cover photo path
    func setCoverPath(gameId: String, path: String) async throws
}

extension GameRepository {
    /// Convenience that fetches the user's matches itself. Prefer `getMyGames(uid:matches:)` when matches are already loaded.
    func getMyGames(uid: String, matchRepository: MatchRepository) async throws -> [Game] {
        let matches = try await matchRepository.getMatches(for: uid)
        return try await getMyGames(uid: uid, matches: matches)
    }
}

/// Shared input validation so both implementations accept and reject exactly the same titles.
enum GameTitle {
    /// Returns (display title with collapsed whitespace, slug id). Throws for empty slugs / over-long titles.
    static func normalize(_ title: String) throws -> (title: String, id: String) {
        let collapsed = title.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let id = Game.slugId(from: collapsed)
        guard !id.isEmpty else { throw GameRepositoryError.invalidTitle }
        guard collapsed.count <= Game.maxTitleLength else { throw GameRepositoryError.titleTooLong }
        return (collapsed, id)
    }

    /// Canonical list order shared by both implementations (case-insensitive title, then id).
    static func sort(_ games: [Game]) -> [Game] {
        games.sorted {
            let c = $0.title.localizedCaseInsensitiveCompare($1.title)
            return c == .orderedSame ? $0.id < $1.id : c == .orderedAscending
        }
    }
}
