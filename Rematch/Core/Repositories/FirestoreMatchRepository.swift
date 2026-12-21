//
//  FirestoreMatchRepository.swift
//  Rematch
//
//  Firestore implementation of MatchRepository (M2+)
//

import Foundation
import FirebaseCore
import FirebaseFirestore

/// Firestore implementation of MatchRepository
final class FirestoreMatchRepository: MatchRepository {
    private let db = Firestore.firestore()
    
    init() {}
    
    // TODO(M2): Implement full Firestore match repository
    
    func createMatch(_ match: Match) async throws {
        throw FirestoreRepositoryError.notImplemented("MatchRepository")
    }
    
    func getMatch(id: String) async throws -> Match? {
        throw FirestoreRepositoryError.notImplemented("MatchRepository")
    }
    
    func updateMatch(_ match: Match) async throws {
        throw FirestoreRepositoryError.notImplemented("MatchRepository")
    }
    
    func deleteMatch(id: String) async throws {
        throw FirestoreRepositoryError.notImplemented("MatchRepository")
    }
    
    func getMatches(for uid: String) async throws -> [Match] {
        throw FirestoreRepositoryError.notImplemented("MatchRepository")
    }
    
    func getMatches(for uid: String, gameId: String) async throws -> [Match] {
        throw FirestoreRepositoryError.notImplemented("MatchRepository")
    }
    
    func getMatches(for uid: String, with friendUid: String) async throws -> [Match] {
        throw FirestoreRepositoryError.notImplemented("MatchRepository")
    }
    
    func getMatches(forTournamentId tournamentId: String, round: Int) async throws -> [Match] {
        throw FirestoreRepositoryError.notImplemented("MatchRepository")
    }
    
    func getFriendsFeed(for uid: String, limit: Int) async throws -> [Match] {
        throw FirestoreRepositoryError.notImplemented("MatchRepository")
    }
    
    func observeMatches(for uid: String) -> AsyncStream<[Match]> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }
    
    func observeFriendsFeed(for uid: String) -> AsyncStream<[Match]> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }
}
