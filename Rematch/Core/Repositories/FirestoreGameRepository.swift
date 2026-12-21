//
//  FirestoreGameRepository.swift
//  Rematch
//
//  Firebase Firestore implementation of GameRepository
//

import Foundation
import FirebaseFirestore

final class FirestoreGameRepository: GameRepository {
    private let db = Firestore.firestore()
    
    // MARK: - Public API
    
    /// Get or create a game by title (transactional - returns existing if slug matches)
    /// Handles kind-suffix collision: same title with different kind gets suffix like -board or -video
    func getOrCreateGame(title: String, kind: GameKind, mode: GameMode, createdBy: String) async throws -> Game {
        let baseSlug = Game.slugId(from: title)
        let gameId = slugWithKindSuffix(baseSlug: baseSlug, kind: kind)
        
        return try await withCheckedThrowingContinuation { continuation in
            db.runTransaction({ (transaction, errorPointer) -> Any? in
                let gameDocRef = self.db.collection("games").document(gameId)
                
                do {
                    let docSnapshot = try transaction.getDocument(gameDocRef)
                    
                    if docSnapshot.exists {
                        // Return existing game
                        let data = docSnapshot.data()
                        let game = Game(
                            id: data?["id"] as? String ?? gameId,
                            title: data?["title"] as? String ?? "",
                            kind: GameKind(rawValue: data?["kind"] as? String ?? "video") ?? .video,
                            mode: GameMode(rawValue: data?["mode"] as? String ?? "versus") ?? .versus,
                            coverPhotoPath: data?["coverPhotoPath"] as? String,
                            createdBy: data?["createdBy"] as? String ?? "",
                            createdAt: (data?["createdAt"] as? Timestamp)?.dateValue() ?? Date()
                        )
                        
                        // Encode game data for transaction
                        var gameData: [String: Any] = [
                            "id": gameId,
                            "title": game.title,
                            "titleLower": game.title.lowercased(),
                            "kind": game.kind.rawValue,
                            "mode": game.mode.rawValue,
                            "createdBy": game.createdBy,
                            "createdAt": FieldValue.serverTimestamp()
                        ]
                        
                        if let coverPath = game.coverPhotoPath {
                            gameData["coverPhotoPath"] = coverPath
                        }
                        
                        transaction.setData(gameData, forDocument: gameDocRef)
                        return game
                    } else {
                        // Create new game in transaction
                        let game = Game(
                            title: title,
                            kind: kind,
                            mode: mode,
                            coverPhotoPath: nil,
                            createdBy: createdBy,
                            createdAt: Date()
                        )
                        
                        var gameData: [String: Any] = [
                            "id": gameId,
                            "title": title,
                            "titleLower": title.lowercased(),
                            "kind": kind.rawValue,
                            "mode": mode.rawValue,
                            "createdBy": createdBy,
                            "createdAt": FieldValue.serverTimestamp()
                        ]
                        
                        if let coverPath = game.coverPhotoPath {
                            gameData["coverPhotoPath"] = coverPath
                        }
                        
                        transaction.setData(gameData, forDocument: gameDocRef)
                        return game
                    }
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }) { game, error in
                if let error = error {
                    continuation.resume(throwing: error)
                } else if let game = game as? Game {
                    continuation.resume(returning: game)
                } else {
                    continuation.resume(throwing: NSError(domain: "Rematch", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unknown error in getOrCreateGame"]))
                }
            }
        }
    }
    
    /// Generate slug ID with kind suffix to handle collisions (e.g., catan-board, catan-video)
    private func slugWithKindSuffix(baseSlug: String, kind: GameKind) -> String {
        let suffix = "-\(kind.rawValue)"
        return baseSlug + suffix
    }
    
    /// Get a game by ID
    func getGame(id: String) async throws -> Game? {
        let docRef = db.collection("games").document(id)
        let snapshot = try await docRef.getDocument()
        
        guard snapshot.exists else { return nil }
        
        let data = snapshot.data()!
        return Game(
            id: data["id"] as? String ?? id,
            title: data["title"] as? String ?? "",
            kind: GameKind(rawValue: data["kind"] as? String ?? "video") ?? .video,
            mode: GameMode(rawValue: data["mode"] as? String ?? "versus") ?? .versus,
            coverPhotoPath: data["coverPhotoPath"] as? String,
            createdBy: data["createdBy"] as? String ?? "",
            createdAt: (data["createdAt"] as? Timestamp)?.dateValue() ?? Date()
        )
    }
    
    /// Search games by title prefix (typeahead)
    func searchGames(query: String, limit: Int) async throws -> [Game] {
        guard !query.isEmpty else { return [] }
        
        let lowerQuery = query.lowercased()
        let prefixEnd = String(lowerQuery.prefix(1)) + "\u{F8FF}"
        
        let snapshot = try await db.collection("games")
            .whereField("titleLower", isGreaterThanOrEqualTo: lowerQuery)
            .whereField("titleLower", isLessThan: prefixEnd)
            .order(by: "titleLower")
            .limit(to: limit)
            .getDocuments()
        
        return snapshot.documents.compactMap { document in
            let data = document.data()
            return Game(
                id: data["id"] as? String ?? document.documentID,
                title: data["title"] as? String ?? "",
                kind: GameKind(rawValue: data["kind"] as? String ?? "video") ?? .video,
                mode: GameMode(rawValue: data["mode"] as? String ?? "versus") ?? .versus,
                coverPhotoPath: data["coverPhotoPath"] as? String,
                createdBy: data["createdBy"] as? String ?? "",
                createdAt: (data["createdAt"] as? Timestamp)?.dateValue() ?? Date()
            )
        }
    }
    
    /// Get user's library games (games they've added or customized)
    func getLibraryGames(uid: String) async throws -> [Game] {
        let snapshot = try await db.collection("users")
            .document(uid)
            .collection("games")
            .getDocuments()
        
        let gameIds = snapshot.documents.compactMap { $0.documentID }
        
        // Fetch global game details for each library entry
        var games: [Game] = []
        for gameId in gameIds {
            if let game = try? await getGame(id: gameId) {
                games.append(game)
            }
        }
        
        return games.sorted { $0.title < $1.title }
    }
    
    /// Add a game to user's library (creates personal entry)
    func addToLibrary(uid: String, gameId: String) async throws {
        let libraryRef = db.collection("users").document(uid).collection("games").document(gameId)
        
        try await libraryRef.setData([
            "addedAt": FieldValue.serverTimestamp(),
            "favorite": false,
            "hidden": false
        ])
    }
    
    /// Get user's private house rules for a game
    func getHouseRules(uid: String, gameId: String) async throws -> String? {
        let docRef = db.collection("users").document(uid).collection("games").document(gameId)
        let snapshot = try await docRef.getDocument()
        
        guard snapshot.exists else { return nil }
        
        return snapshot.data()?["houseRules"] as? String
    }
    
    /// Update user's house rules for a game (creates library doc if needed)
    func updateHouseRules(uid: String, gameId: String, houseRules: String?) async throws {
        let libraryRef = db.collection("users").document(uid).collection("games").document(gameId)
        
        if let rules = houseRules {
            try await libraryRef.setData([
                "houseRules": rules,
                "addedAt": FieldValue.serverTimestamp(),
                "favorite": false,
                "hidden": false
            ], merge: true)
        } else {
            // Delete house rules field if nil
            try await libraryRef.updateData([
                "houseRules": FieldValue.delete()
            ])
        }
    }
    
    /// Check if a game is in user's library
    func isInLibrary(uid: String, gameId: String) async throws -> Bool {
        let docRef = db.collection("users").document(uid).collection("games").document(gameId)
        let snapshot = try await docRef.getDocument()
        return snapshot.exists
    }
    
    /// Listen to library games changes (live updates)
    func observeLibraryGames(uid: String) -> AsyncStream<[Game]> {
        AsyncStream { continuation in
            let listener = db.collection("users")
                .document(uid)
                .collection("games")
                .addSnapshotListener { snapshot, error in
                    guard let documents = snapshot?.documents else {
                        continuation.finish()
                        return
                    }
                    
                    Task {
                        let gameIds = documents.compactMap { $0.documentID }
                        var games: [Game] = []
                        
                        for gameId in gameIds {
                            if let game = try? await self.getGame(id: gameId) {
                                games.append(game)
                            }
                        }
                        
                        continuation.yield(games.sorted { $0.title < $1.title })
                    }
                }
            
            continuation.onTermination = { _ in
                listener.remove()
            }
        }
    }
    
    /// Get user's "My Games" - union of library games and games from their matches
    func getMyGames(uid: String, matchRepository: MatchRepository) async throws -> [Game] {
        // Get library games
        let libraryGames = try await getLibraryGames(uid: uid)
        
        // Get user's matches and extract game IDs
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
}
