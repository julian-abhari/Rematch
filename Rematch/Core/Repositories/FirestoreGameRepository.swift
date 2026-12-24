//
//  FirestoreGameRepository.swift
//  Rematch
//
//  Firebase Firestore implementation of GameRepository.
//  Semantics are identical to InMemoryGameRepository (see GameRepository.swift and GameRepositoryParity).
//

import Foundation
import FirebaseFirestore

final class FirestoreGameRepository: GameRepository {
    private let db = Firestore.firestore()

    // MARK: - Decoding

    private static func game(from data: [String: Any], fallbackId: String) -> Game {
        Game(
            id: data["id"] as? String ?? fallbackId,
            title: data["title"] as? String ?? "",
            kind: GameKind(rawValue: data["kind"] as? String ?? "video") ?? .video,
            mode: GameMode(rawValue: data["mode"] as? String ?? "versus") ?? .versus,
            coverPhotoPath: data["coverPhotoPath"] as? String,
            createdBy: data["createdBy"] as? String ?? "",
            createdAt: (data["createdAt"] as? Timestamp)?.dateValue() ?? Date()
        )
    }

    private func libraryRef(_ uid: String, _ gameId: String) throws -> DocumentReference {
        guard !uid.isEmpty, !gameId.isEmpty else { throw GameRepositoryError.invalidGameId }
        return db.collection("users").document(uid).collection("games").document(gameId)
    }

    // MARK: - Catalog

    /// Get or create a game. The doc id is the bare slug of the title; kind and mode are attributes.
    /// An existing game is returned untouched (rules only let the creator change `coverPhotoPath`).
    func getOrCreateGame(title: String, kind: GameKind, mode: GameMode, createdBy: String) async throws -> Game {
        let (cleanTitle, gameId) = try GameTitle.normalize(title)
        let gameRef = db.collection("games").document(gameId)

        return try await withCheckedThrowingContinuation { continuation in
            db.runTransaction({ (transaction, errorPointer) -> Any? in
                do {
                    let snapshot = try transaction.getDocument(gameRef)
                    if snapshot.exists, let data = snapshot.data() {
                        return Self.game(from: data, fallbackId: gameId)
                    }
                    // Create. The returned game carries its REAL id (the old code returned id == "").
                    let game = Game(id: gameId, title: cleanTitle, kind: kind, mode: mode, createdBy: createdBy, createdAt: Date())
                    transaction.setData([
                        "id": gameId,
                        "title": cleanTitle,
                        "titleLower": game.titleLower,
                        "kind": kind.rawValue,
                        "mode": mode.rawValue,
                        "createdBy": createdBy,
                        "createdAt": FieldValue.serverTimestamp()
                    ], forDocument: gameRef)
                    return game
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let game = result as? Game {
                    continuation.resume(returning: game)
                } else {
                    continuation.resume(throwing: NSError(domain: "Rematch", code: 1, userInfo: [NSLocalizedDescriptionKey: "Unknown error in getOrCreateGame"]))
                }
            }
        }
    }

    func getGame(id: String) async throws -> Game? {
        guard !id.isEmpty else { return nil }
        let snapshot = try await db.collection("games").document(id).getDocument()
        guard snapshot.exists, let data = snapshot.data() else { return nil }
        return Self.game(from: data, fallbackId: id)
    }

    /// Batched fetch: `whereField(documentID, in:)` in chunks of 30, chunks in parallel.
    func getGames(ids: [String]) async throws -> [Game] {
        let unique = Array(Set(ids.filter { !$0.isEmpty }))
        guard !unique.isEmpty else { return [] }
        let chunks = stride(from: 0, to: unique.count, by: 30).map { Array(unique[$0..<min($0 + 30, unique.count)]) }
        let games = try await withThrowingTaskGroup(of: [Game].self) { group in
            for chunk in chunks {
                group.addTask {
                    let snapshot = try await self.db.collection("games").whereField(FieldPath.documentID(), in: chunk).getDocuments()
                    return snapshot.documents.map { Self.game(from: $0.data(), fallbackId: $0.documentID) }
                }
            }
            var all: [Game] = []
            for try await part in group { all += part }
            return all
        }
        return GameTitle.sort(games)
    }

    /// Prefix search on the lowercased title.
    func searchGames(query: String, limit: Int) async throws -> [Game] {
        let lower = query.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !lower.isEmpty else { return [] }
        let snapshot = try await db.collection("games")
            .whereField("titleLower", isGreaterThanOrEqualTo: lower)
            .whereField("titleLower", isLessThan: lower + "\u{F8FF}")
            .order(by: "titleLower")
            .limit(to: limit)
            .getDocuments()
        return snapshot.documents.map { Self.game(from: $0.data(), fallbackId: $0.documentID) }
    }

    func listGames(after: Game?, limit: Int) async throws -> [Game] {
        var query = db.collection("games").order(by: "titleLower")
        if let after { query = query.start(after: [after.titleLower]) }
        let snapshot = try await query.limit(to: limit).getDocuments()
        return snapshot.documents.map { Self.game(from: $0.data(), fallbackId: $0.documentID) }
    }

    // MARK: - Library

    func getLibraryGames(uid: String) async throws -> [Game] {
        let snapshot = try await db.collection("users").document(uid).collection("games").getDocuments()
        return try await getGames(ids: snapshot.documents.filter { !Self.isHidden($0.data()) }.map(\.documentID))
    }

    /// Creates the library entry only if it does not exist. An existing entry (house rules, favorite) is never touched.
    func addToLibrary(uid: String, gameId: String) async throws {
        let ref = try libraryRef(uid, gameId)
        let existing = try await ref.getDocument()
        if existing.exists {
            // Re-adding a removed game only clears the flag; house rules and favorite stay.
            if Self.isHidden(existing.data()) { try await ref.updateData(["hidden": false]) }
            return
        }
        try await ref.setData(["addedAt": FieldValue.serverTimestamp(), "favorite": false, "hidden": false], merge: true)
    }

    func getHouseRules(uid: String, gameId: String) async throws -> String? {
        let snapshot = try await libraryRef(uid, gameId).getDocument()
        guard snapshot.exists else { return nil }
        return snapshot.data()?["houseRules"] as? String
    }

    /// Writes ONLY `houseRules`. The entry is created (with defaults) when missing; clearing rules on a missing entry is a no-op.
    func updateHouseRules(uid: String, gameId: String, houseRules: String?) async throws {
        let ref = try libraryRef(uid, gameId)
        let existing = try await ref.getDocument()
        if existing.exists {
            try await ref.updateData(["houseRules": houseRules.map { $0 as Any } ?? FieldValue.delete()])
        } else if let houseRules {
            try await ref.setData(["houseRules": houseRules, "addedAt": FieldValue.serverTimestamp(), "favorite": false, "hidden": false])
        }
    }

    func isInLibrary(uid: String, gameId: String) async throws -> Bool {
        guard !gameId.isEmpty else { return false }
        return try await libraryState(uid: uid, gameId: gameId) == true
    }

    func libraryState(uid: String, gameId: String) async throws -> Bool? {
        let snapshot = try await libraryRef(uid, gameId).getDocument()
        return snapshot.exists ? !Self.isHidden(snapshot.data()) : nil
    }

    func removeFromLibrary(uid: String, gameId: String) async throws {
        let ref = try libraryRef(uid, gameId)
        if try await ref.getDocument().exists {
            try await ref.updateData(["hidden": true])
        } else {
            try await ref.setData(["addedAt": FieldValue.serverTimestamp(), "favorite": false, "hidden": true])
        }
    }

    private static func isHidden(_ data: [String: Any]?) -> Bool { data?["hidden"] as? Bool == true }

    /// Live library. Snapshots are processed strictly in order by one consumer task (the old code spawned a Task per
    /// snapshot, so results could arrive out of order); a failed fetch keeps the previous list instead of dropping games.
    func observeLibraryGames(uid: String) -> AsyncStream<[Game]> {
        AsyncStream { continuation in
            let (idStream, idContinuation) = AsyncStream<[String]>.makeStream(bufferingPolicy: .bufferingNewest(1))
            let listener = db.collection("users").document(uid).collection("games")
                .addSnapshotListener { snapshot, error in
                    guard let documents = snapshot?.documents else {
                        if error != nil { idContinuation.finish() }
                        return
                    }
                    idContinuation.yield(documents.filter { !Self.isHidden($0.data()) }.map(\.documentID))
                }
            let consumer = Task {
                for await ids in idStream {
                    if let games = try? await self.getGames(ids: ids) { continuation.yield(games) }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                listener.remove()
                idContinuation.finish()
                consumer.cancel()
            }
        }
    }

    /// Library ∪ games referenced by the given matches, fetched in one batched pass.
    func getMyGames(uid: String, matches: [Match]) async throws -> [Game] {
        let snapshot = try await db.collection("users").document(uid).collection("games").getDocuments()
        let hidden = Set(snapshot.documents.filter { Self.isHidden($0.data()) }.map(\.documentID))
        let ids = Set(snapshot.documents.map(\.documentID)).union(matches.compactMap(\.gameId)).subtracting(hidden)
        return try await getGames(ids: Array(ids))
    }

    func updateGame(_ game: Game) async throws {
        let (title, _) = try GameTitle.normalize(game.title)
        try await db.collection("games").document(game.id).updateData([
            "title": title, "titleLower": title.lowercased(), "kind": game.kind.rawValue, "mode": game.mode.rawValue
        ])
    }

    func deleteGame(id: String) async throws {
        guard !id.isEmpty else { throw GameRepositoryError.invalidGameId }
        try await db.collection("games").document(id).delete()
    }

    /// Cover path is always `games/{id}/cover.jpg` (see StorageDestination.gameCover).
    func setCoverPath(gameId: String, path: String) async throws {
        guard !gameId.isEmpty else { throw GameRepositoryError.invalidGameId }
        try await db.collection("games").document(gameId).updateData(["coverPhotoPath": path])
    }
}
