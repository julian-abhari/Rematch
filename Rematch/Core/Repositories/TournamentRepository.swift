//
//  TournamentRepository.swift
//  Rematch
//
//  Tournament operations repository protocol
//

import Foundation

/// Repository for tournament operations
protocol TournamentRepository {
    /// Create a new tournament
    func createTournament(_ tournament: Tournament) async throws
    
    /// Get a tournament by ID
    func getTournament(id: String) async throws -> Tournament?
    
    /// Update a tournament
    func updateTournament(_ tournament: Tournament) async throws
    
    /// Get all tournaments for a user
    func getTournaments(for uid: String) async throws -> [Tournament]
    
    /// Get tournaments by status for a user
    func getTournaments(for uid: String, status: TournamentStatus) async throws -> [Tournament]
    
    /// Start an upcoming tournament (sets status to ongoing)
    func startTournament(id: String) async throws
    
    /// Complete a tournament (sets status to completed, adds history entry)
    func completeTournament(id: String, winnerUids: [String]?) async throws
    
    /// Handle match transaction hook - update tournament when a counted match is saved
    func onMatchSaved(_ match: Match) async throws
    
    /// Handle match deletion - recompute tournament coverage
    func onMatchDeleted(matchId: String, gameId: String?) async throws
    
    /// Listen to user's tournaments (live updates)
    func observeTournaments(for uid: String) -> AsyncStream<[Tournament]>
    
    /// Listen to specific tournament changes (live updates)
    func observeTournament(id: String) -> AsyncStream<Tournament>
}
