//
//  FirestoreGameRepository.swift
//  Rematch
//
//  Firestore implementation of GameRepository (M2+)
//

import Foundation
import FirebaseCore
import FirebaseFirestore

/// Firestore implementation of GameRepository
final class FirestoreGameRepository: GameRepository {
    private let db = Firestore.firestore()
    
    init() {}
    
    // TODO(M2): Implement full Firestore game repository
    
    func getOrCreateGame(title: String, kind: GameKind, mode: GameMode, createdBy: String) async throws -> Game {
        throw FirestoreRepositoryError.notImplemented("GameRepository")
    }
    
    func getGame(id: String) async throws -> Game? {
        throw FirestoreRepositoryError.notImplemented("GameRepository")
    }
    
    func searchGames(query: String, limit: Int) async throws -> [Game] {
        throw FirestoreRepositoryError.notImplemented("GameRepository")
    }
    
    func getLibraryGames(uid: String) async throws -> [Game] {
        throw FirestoreRepositoryError.notImplemented("GameRepository")
    }
    
    func addToLibrary(uid: String, gameId: String) async throws {
        throw FirestoreRepositoryError.notImplemented("GameRepository")
    }
    
    func getHouseRules(uid: String, gameId: String) async throws -> String? {
        throw FirestoreRepositoryError.notImplemented("GameRepository")
    }
    
    func updateHouseRules(uid: String, gameId: String, houseRules: String?) async throws {
        throw FirestoreRepositoryError.notImplemented("GameRepository")
    }
    
    func isInLibrary(uid: String, gameId: String) async throws -> Bool {
        throw FirestoreRepositoryError.notImplemented("GameRepository")
    }
    
    func observeLibraryGames(uid: String) -> AsyncStream<[Game]> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }
}

enum FirestoreRepositoryError: Error, LocalizedError {
    case notImplemented(String)
    
    var errorDescription: String? {
        "TODO(\(self)): Firestore \(self) implementation pending"
    }
}
