//
//  InMemoryGameRepository.swift
//  Rematch
//
//  In-memory implementation of GameRepository for previews and tests
//

import Foundation

/// In-memory game repository with realistic seed data. Mirrors `FirestoreGameRepository` semantics exactly
/// (bare-slug ids, merge-safe library, same validation/ordering); see `GameRepositoryParity`.
final class InMemoryGameRepository: GameRepository, @unchecked Sendable {
    /// One `users/{uid}/games/{gameId}` document.
    private struct LibraryEntry {
        var addedAt = Date()
        var favorite = false
        var hidden = false
        var houseRules: String?
    }

    private let lock = NSLock()
    private var games: [String: Game] = [:]
    private var libraries: [String: [String: LibraryEntry]] = [:] // uid -> gameId -> entry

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
        for id in [chess.id, marioKart.id, catan.id, stardewValley.id] { libraries["user_raptor_001", default: [:]][id] = LibraryEntry() }
        for id in [chess.id, marioKart.id] { libraries["user_tricera_002", default: [:]][id] = LibraryEntry() }

        // Seed house rules
        libraries["user_raptor_001"]?[chess.id]?.houseRules = "No castling on first move"
        libraries["user_raptor_001"]?[marioKart.id]?.houseRules = "Blue shell limit: 1 per race"
    }

    func getOrCreateGame(title: String, kind: GameKind, mode: GameMode, createdBy: String) async throws -> Game {
        let (clean, id) = try GameTitle.normalize(title)
        lock.lock(); defer { lock.unlock() }
        if let existing = games[id] { return existing }
        let game = Game(id: id, title: clean, kind: kind, mode: mode, createdBy: createdBy, createdAt: Date())
        games[id] = game
        return game
    }

    func getGame(id: String) async throws -> Game? {
        lock.lock(); defer { lock.unlock() }
        return games[id]
    }

    func getGames(ids: [String]) async throws -> [Game] {
        lock.lock(); defer { lock.unlock() }
        return GameTitle.sort(Set(ids).compactMap { games[$0] })
    }

    func searchGames(query: String, limit: Int) async throws -> [Game] {
        let lower = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.isEmpty else { return [] }
        lock.lock(); defer { lock.unlock() }
        let hits = games.values.filter { $0.titleLower.hasPrefix(lower) }.sorted { $0.titleLower < $1.titleLower }
        return Array(hits.prefix(limit))
    }

    func listGames(after: Game?, limit: Int) async throws -> [Game] {
        lock.lock(); defer { lock.unlock() }
        let sorted = games.values.sorted { $0.titleLower < $1.titleLower }
        let rest = after.map { last in sorted.filter { $0.titleLower > last.titleLower } } ?? sorted
        return Array(rest.prefix(limit))
    }

    func getLibraryGames(uid: String) async throws -> [Game] {
        lock.lock(); defer { lock.unlock() }
        return GameTitle.sort((libraries[uid] ?? [:]).filter { !$0.value.hidden }.keys.compactMap { games[$0] })
    }

    func addToLibrary(uid: String, gameId: String) async throws {
        guard !gameId.isEmpty else { throw GameRepositoryError.invalidGameId }
        lock.lock(); defer { lock.unlock() }
        // Merge-safe: an existing entry (house rules, favorite) is never overwritten.
        if libraries[uid]?[gameId] == nil { libraries[uid, default: [:]][gameId] = LibraryEntry() }
        libraries[uid]?[gameId]?.hidden = false
    }

    func getHouseRules(uid: String, gameId: String) async throws -> String? {
        lock.lock(); defer { lock.unlock() }
        return libraries[uid]?[gameId]?.houseRules
    }

    func updateHouseRules(uid: String, gameId: String, houseRules: String?) async throws {
        guard !gameId.isEmpty else { throw GameRepositoryError.invalidGameId }
        lock.lock(); defer { lock.unlock() }
        if var entry = libraries[uid]?[gameId] {
            entry.houseRules = houseRules
            libraries[uid]?[gameId] = entry
        } else if let houseRules {
            // Writing rules creates the library entry (like Firestore's set-with-merge); clearing a missing one is a no-op.
            libraries[uid, default: [:]][gameId] = LibraryEntry(houseRules: houseRules)
        }
    }

    func isInLibrary(uid: String, gameId: String) async throws -> Bool {
        lock.lock(); defer { lock.unlock() }
        return libraries[uid]?[gameId].map { !$0.hidden } ?? false
    }

    func libraryState(uid: String, gameId: String) async throws -> Bool? {
        lock.lock(); defer { lock.unlock() }
        return libraries[uid]?[gameId].map { !$0.hidden }
    }

    func removeFromLibrary(uid: String, gameId: String) async throws {
        guard !gameId.isEmpty else { throw GameRepositoryError.invalidGameId }
        lock.lock(); defer { lock.unlock() }
        libraries[uid, default: [:]][gameId, default: LibraryEntry()].hidden = true
    }

    func observeLibraryGames(uid: String) -> AsyncStream<[Game]> {
        AsyncStream { continuation in
            Task {
                if let games = try? await self.getLibraryGames(uid: uid) { continuation.yield(games) }
                continuation.finish()
            }
        }
    }

    func getMyGames(uid: String, matches: [Match]) async throws -> [Game] {
        let libraryIds = lockedLibraryIds(uid)
        let ids = libraryIds.union(matches.compactMap(\.gameId)).subtracting(lockedHiddenIds(uid))
        return try await getGames(ids: Array(ids))
    }

    func updateGame(_ game: Game) async throws {
        let (title, _) = try GameTitle.normalize(game.title)
        lock.lock(); defer { lock.unlock() }
        guard var stored = games[game.id] else { throw GameRepositoryError.invalidGameId }
        stored.title = title
        stored.titleLower = title.lowercased()
        stored.kind = game.kind
        stored.mode = game.mode
        games[game.id] = stored
    }

    func deleteGame(id: String) async throws {
        guard !id.isEmpty else { throw GameRepositoryError.invalidGameId }
        lock.lock(); defer { lock.unlock() }
        games[id] = nil
    }

    func setCoverPath(gameId: String, path: String) async throws {
        lock.lock(); defer { lock.unlock() }
        if var game = games[gameId] {
            game.coverPhotoPath = path
            games[gameId] = game
        }
    }

    private func lockedHiddenIds(_ uid: String) -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        return Set((libraries[uid] ?? [:]).filter { $0.value.hidden }.keys)
    }

    private func lockedLibraryIds(_ uid: String) -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        return Set((libraries[uid] ?? [:]).keys)
    }
}
