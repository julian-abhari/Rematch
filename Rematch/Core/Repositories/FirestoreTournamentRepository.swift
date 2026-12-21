//
//  FirestoreTournamentRepository.swift
//  Rematch
//
//  Firestore implementation of TournamentRepository (M5+)
//

import Foundation
import FirebaseCore
import FirebaseFirestore

/// Firestore implementation of TournamentRepository
final class FirestoreTournamentRepository: TournamentRepository {
    private let db = Firestore.firestore()
    
    init() {}
    
    // TODO(M5): Implement full Firestore tournament repository
    
    func createTournament(_ tournament: Tournament) async throws {
        throw FirestoreRepositoryError.notImplemented("TournamentRepository")
    }
    
    func getTournament(id: String) async throws -> Tournament? {
        throw FirestoreRepositoryError.notImplemented("TournamentRepository")
    }
    
    func updateTournament(_ tournament: Tournament) async throws {
        throw FirestoreRepositoryError.notImplemented("TournamentRepository")
    }
    
    func getTournaments(for uid: String) async throws -> [Tournament] {
        throw FirestoreRepositoryError.notImplemented("TournamentRepository")
    }
    
    func getTournaments(for uid: String, status: TournamentStatus) async throws -> [Tournament] {
        throw FirestoreRepositoryError.notImplemented("TournamentRepository")
    }
    
    func startTournament(id: String) async throws {
        throw FirestoreRepositoryError.notImplemented("TournamentRepository")
    }
    
    func completeTournament(id: String, winnerUids: [String]?) async throws {
        throw FirestoreRepositoryError.notImplemented("TournamentRepository")
    }
    
    func onMatchSaved(_ match: Match) async throws {
        throw FirestoreRepositoryError.notImplemented("TournamentRepository")
    }
    
    func onMatchDeleted(matchId: String, gameId: String?) async throws {
        throw FirestoreRepositoryError.notImplemented("TournamentRepository")
    }
    
    func observeTournaments(for uid: String) -> AsyncStream<[Tournament]> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }
    
    func observeTournament(id: String) -> AsyncStream<Tournament> {
        AsyncStream { continuation in
            continuation.finish()
        }
    }
}
