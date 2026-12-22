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
    
    /// Edit a tournament's mutable fields (title, date, recurrence, reminder time; games only while upcoming).
    /// Progress fields (coverage, status, history) are never written here; they come from recompute.
    func updateTournament(_ tournament: Tournament) async throws
    
    /// Delete a tournament (any participant). Callers also cancel its local reminders.
    func deleteTournament(id: String) async throws
    
    /// Get all tournaments for a user
    func getTournaments(for uid: String) async throws -> [Tournament]
    
    /// Get tournaments by status for a user
    func getTournaments(for uid: String, status: TournamentStatus) async throws -> [Tournament]
    
    /// Start an upcoming tournament (sets status to ongoing, then recomputes: a tournament that
    /// already has matches for all its games completes right away).
    func startTournament(id: String) async throws
    
    /// Complete a tournament (sets status to completed, adds history entry)
    func completeTournament(id: String, winnerUids: [String]?) async throws
    
    /// Handle match transaction hook - update tournament when a counted match is saved
    func onMatchSaved(_ match: Match) async throws
    
    /// Handle match deletion - recompute tournament coverage
    func onMatchDeleted(matchId: String, gameId: String?) async throws
    
    /// Listen to user's tournaments (live updates). The stream THROWS on a listener error
    /// (permission denied, offline without cache) so the UI can show an error state instead of "empty".
    func observeTournaments(for uid: String) -> AsyncThrowingStream<[Tournament], Error>
    
    /// Listen to specific tournament changes (live updates). Throws on listener errors.
    func observeTournament(id: String) -> AsyncThrowingStream<Tournament, Error>
}

extension TournamentRepository {
    /// Ongoing tournaments `uid` plays in whose game list contains `gameId`.
    /// Used by NewMatchSheet to offer "Counts toward <tournament>" (PRD §3).
    func activeTournaments(containing gameId: String, for uid: String) async throws -> [Tournament] {
        try await getTournaments(for: uid, status: .ongoing)
            .filter { $0.gameIds.contains(gameId) && $0.participantIds.contains(uid) }
    }
}

/// Helpers for NewMatchSheet's "Counts toward <tournament>" row (see TournamentCountsToggle).
enum TournamentCountsOption {
    /// Ongoing tournaments that can take this match: `uid` plays in them, the game is in the list,
    /// and every player of the match is a participant (a friend outside the tournament cannot count).
    static func candidates(repository: TournamentRepository, gameId: String, uid: String,
                           matchParticipantIds: [String]) async -> [Tournament] {
        let ongoing = (try? await repository.activeTournaments(containing: gameId, for: uid)) ?? []
        return eligible(ongoing, matchParticipantIds: matchParticipantIds)
    }
    
    static func eligible(_ tournaments: [Tournament], matchParticipantIds: [String]) -> [Tournament] {
        tournaments.filter { Set(matchParticipantIds).isSubset(of: Set($0.participantIds)) }
    }
}

