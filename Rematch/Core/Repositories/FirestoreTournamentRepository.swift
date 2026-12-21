//
//  FirestoreTournamentRepository.swift
//  Rematch
//
//  Firestore implementation of TournamentRepository
//

import Foundation
import FirebaseCore
import FirebaseFirestore

final class FirestoreTournamentRepository: TournamentRepository {
    private let db = Firestore.firestore()
    
    // MARK: - CRUD Operations
    
    func createTournament(_ tournament: Tournament) async throws {
        let data = try encode(tournament)
        try await db.collection("tournaments").document(tournament.id).setData(data)
    }
    
    func getTournament(id: String) async throws -> Tournament? {
        let doc = try await db.collection("tournaments").document(id).getDocument()
        guard doc.exists else { return nil }
        return try decode(doc.data()!)
    }
    
    func updateTournament(_ tournament: Tournament) async throws {
        let data = try encode(tournament)
        try await db.collection("tournaments").document(tournament.id).setData(data, merge: true)
    }
    
    func getTournaments(for uid: String) async throws -> [Tournament] {
        let snapshot = try await db.collection("tournaments")
            .whereField("participantIds", arrayContains: uid)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        
        return try snapshot.documents.compactMap { document -> Tournament? in
            try decode(document.data())
        }
    }
    
    func getTournaments(for uid: String, status: TournamentStatus) async throws -> [Tournament] {
        let snapshot = try await db.collection("tournaments")
            .whereField("participantIds", arrayContains: uid)
            .whereField("status", isEqualTo: status.rawValue)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        
        return try snapshot.documents.compactMap { document -> Tournament? in
            try decode(document.data())
        }
    }
    
    // MARK: - Tournament State Transitions
    
    func startTournament(id: String) async throws {
        guard var tournament = try await getTournament(id: id) else {
            throw TournamentError.notFound
        }
        
        guard tournament.status == .upcoming else {
            throw TournamentError.invalidState("Cannot start a \(tournament.status.rawValue) tournament")
        }
        
        let updated = TournamentEngine.startTournament(tournament)
        try await updateTournament(updated)
    }
    
    func completeTournament(id: String, winnerUids: [String]?) async throws {
        guard var tournament = try await getTournament(id: id) else {
            throw TournamentError.notFound
        }
        
        let updated = TournamentEngine.applyCountedMatch(
            to: tournament,
            matchResult: MatchResult(type: .win, winnerUids: winnerUids, progressPercent: nil, progressLabel: nil),
            gameId: ""  // Not used when calling completeTournament directly
        ).tournament
        
        try await updateTournament(updated)
    }
    
    // MARK: - Match Integration (called from MatchRepository)
    
    /// Called when a match is saved. Updates tournament if the match counts toward it.
    /// This should be called within a Firestore transaction when saving the match.
    func onMatchSaved(_ match: Match) async throws {
        guard let tournamentId = match.tournamentId else { return }
        
        // Get current tournament
        guard var tournament = try await getTournament(id: tournamentId) else { return }
        
        // Only process counted results (not progress)
        guard TournamentEngine.isCountedResult(match.result) else { return }
        
        // Apply the match result to the tournament
        let result = TournamentEngine.applyCountedMatch(
            to: tournament,
            matchResult: match.result,
            gameId: match.gameId ?? ""
        )
        
        // Update tournament if it changed
        if result.tournament.coveredGameIds != tournament.coveredGameIds ||
           result.tournament.status != tournament.status {
            try await updateTournament(result.tournament)
            
            // Handle recurring re-arm if completed
            if result.wasCompleted && tournament.recurrence != .none {
                let nextRound = TournamentEngine.rearmRecurringTournament(result.tournament)
                try await createTournament(nextRound)
            }
        }
    }
    
    /// Called when a match is deleted. Recomputes tournament coverage.
    func onMatchDeleted(tournamentId: String, matchGameId: String) async throws {
        guard let tournament = try await getTournament(id: tournamentId) else { return }
        
        // Get all counted matches for this tournament round (excluding the deleted one)
        let remainingMatches = try await getMatches(forTournamentId: tournamentId, round: tournament.round)
            .filter { $0.id != "deleted_match_placeholder" && TournamentEngine.isCountedResult($0.result) }
        
        // Recompute covered games based on remaining matches
        var updated = tournament
        let coveredGameIdsFromMatches = Set(remainingMatches.compactMap { $0.gameId })
        updated.coveredGameIds = tournament.gameIds.filter { coveredGameIdsFromMatches.contains($0) }
        
        // If tournament was completed but now has uncovered games, revert to ongoing
        if updated.status == .completed && !updated.gameIds.allSatisfy({ updated.coveredGameIds.contains($0) }) {
            updated.status = .ongoing
            updated.completedAt = nil
            if !updated.history.isEmpty {
                updated.history.removeLast()
            }
        }
        
        try await updateTournament(updated)
    }
    
    // MARK: - Observations
    
    func observeTournaments(for uid: String) -> AsyncStream<[Tournament]> {
        AsyncStream { continuation in
            let listener = db.collection("tournaments")
                .whereField("participantIds", arrayContains: uid)
                .order(by: "createdAt", descending: true)
                .addSnapshotListener { snapshot, error in
                    if let error = error {
                        print("Tournament observation error: \(error)")
                        return
                    }
                    
                    let tournaments = snapshot?.documents.compactMap { document -> Tournament? in
                        try? decode(document.data())
                    } ?? []
                    
                    continuation.yield(tournaments)
                }
            
            continuation.onTermination = { _ in
                listener.remove()
            }
        }
    }
    
    func observeTournament(id: String) -> AsyncStream<Tournament> {
        AsyncStream { continuation in
            let listener = db.collection("tournaments")
                .document(id)
                .addSnapshotListener { document, error in
                    if let error = error {
                        print("Tournament observation error: \(error)")
                        return
                    }
                    
                    if let data = document?.data() {
                        if let tournament = try? decode(data) {
                            continuation.yield(tournament)
                        }
                    }
                }
            
            continuation.onTermination = { _ in
                listener.remove()
            }
        }
    }
    
    // MARK: - Helper Methods
    
    /// Get all matches for a specific tournament round
    func getMatches(forTournamentId tournamentId: String, round: Int) async throws -> [Match] {
        let snapshot = try await db.collection("matches")
            .whereField("tournamentId", isEqualTo: tournamentId)
            .whereField("tournamentRound", isEqualTo: round)
            .order(by: "playedAt", descending: true)
            .getDocuments()
        
        return try snapshot.documents.compactMap { document -> Match? in
            try decode(document.data())
        }
    }
    
    /// Apply match change within a Firestore transaction
    /// This is the key method for Agent 1's MatchRepository to call when saving a match
    /// - Parameters:
    ///   - match: The match being saved (must have tournamentId set if it belongs to a tournament)
    ///   - matchWrite: A closure that performs the match write within the transaction
    /// - Returns: Tuple of (match write result, updated tournament if modified)
    func applyMatchChange<MatchResult>(
        match: Match,
        in matchWrite: @escaping (Firestore.WriteBatch) -> MatchResult
    ) async throws -> (matchResult: MatchResult, updatedTournament: Tournament?) {
        var matchWriteResult: MatchResult!
        var updatedTournament: Tournament? = nil
        
        try await db.runTransaction { (transaction, errorPointer) -> Void in
            // Perform the match write closure
            matchWriteResult = matchWrite(transaction)
            
            // If match has a tournament and is a counted result, update it in the same transaction
            guard let tournamentId = match.tournamentId,
                  TournamentEngine.isCountedResult(match.result),
                  let gameId = match.gameId else { return }
            
            let tournamentRef = self.db.collection("tournaments").document(tournamentId)
            let tournamentDoc = try transaction.getDocument(tournamentRef)
            
            guard var tournament = try? decode(tournamentDoc.data()!) else { return }
            
            let result = TournamentEngine.applyCountedMatch(
                to: tournament,
                matchResult: match.result,
                gameId: gameId
            )
            
            // Only update if something changed
            if result.tournament.coveredGameIds != tournament.coveredGameIds ||
               result.tournament.status != tournament.status {
                transaction.setData(result.tournament.toFirestore(), forDocument: tournamentRef)
                updatedTournament = result.tournament
                
                // Handle recurring re-arm if completed
                if result.wasCompleted && tournament.recurrence != .none {
                    let nextRound = TournamentEngine.rearmRecurringTournament(result.tournament)
                    try transaction.setData(nextRound.toFirestore(), forDocument: self.db.collection("tournaments").document(nextRound.id))
                }
            }
        }
        
        return (matchResult: matchWriteResult, updatedTournament: updatedTournament)
    }
    
    // MARK: - Codable Helpers
    
    private func encode(_ tournament: Tournament) throws -> [String: Any] {
        var data: [String: Any] = [
            "participantIds": tournament.participantIds,
            "title": tournament.title,
            "gameIds": tournament.gameIds,
            "coveredGameIds": tournament.coveredGameIds,
            "status": tournament.status.rawValue,
            "round": tournament.round,
            "createdBy": tournament.createdBy,
            "createdAt": Timestamp(date: tournament.createdAt)
        ]
        
        if let scheduledDate = tournament.scheduledDate {
            data["scheduledDate"] = Timestamp(date: scheduledDate)
        }
        
        if let reminderTime = tournament.reminderTime {
            data["reminderTime"] = [
                "hour": reminderTime.hour,
                "minute": reminderTime.minute
            ]
        }
        
        if let startedAt = tournament.startedAt {
            data["startedAt"] = Timestamp(date: startedAt)
        }
        
        if let completedAt = tournament.completedAt {
            data["completedAt"] = Timestamp(date: completedAt)
        }
        
        if !tournament.history.isEmpty {
            data["history"] = tournament.history.map { entry -> [String: Any] in
                var dict: [String: Any] = ["round": entry.round]
                if let completedAt = entry.completedAt {
                    dict["completedAt"] = Timestamp(date: completedAt)
                }
                if let winners = entry.winnerUids {
                    dict["winnerUids"] = winners
                }
                return dict
            }
        }
        
        return data
    }
    
    private func decode(_ data: [String: Any]) throws -> Tournament {
        let participantIds = data["participantIds"] as? [String] ?? []
        let title = data["title"] as? String ?? ""
        let gameIds = data["gameIds"] as? [String] ?? []
        let coveredGameIds = data["coveredGameIds"] as? [String] ?? []
        let statusRaw = data["status"] as? String ?? "upcoming"
        let round = data["round"] as? Int ?? 1
        let createdBy = data["createdBy"] as? String ?? ""
        let createdAt = (data["createdAt"] as? Timestamp)?.dateValue() ?? Date()
        
        var scheduledDate: Date?
        if let ts = data["scheduledDate"] as? Timestamp {
            scheduledDate = ts.dateValue()
        }
        
        var reminderTime: ReminderTime?
        if let rtDict = data["reminderTime"] as? [String: Int] {
            reminderTime = ReminderTime(hour: rtDict["hour"] ?? 0, minute: rtDict["minute"] ?? 0)
        }
        
        var startedAt: Date?
        if let ts = data["startedAt"] as? Timestamp {
            startedAt = ts.dateValue()
        }
        
        var completedAt: Date?
        if let ts = data["completedAt"] as? Timestamp {
            completedAt = ts.dateValue()
        }
        
        var history: [TournamentHistoryEntry] = []
        if let historyArray = data["history"] as? [[String: Any]] {
            history = historyArray.compactMap { entryDict -> TournamentHistoryEntry? in
                let entryRound = entryDict["round"] as? Int ?? 1
                let entryCompletedAt = (entryDict["completedAt"] as? Timestamp)?.dateValue() ?? Date()
                let entryWinnerUids = entryDict["winnerUids"] as? [String]
                return TournamentHistoryEntry(
                    round: entryRound,
                    completedAt: entryCompletedAt,
                    winnerUids: entryWinnerUids
                )
            }
        }
        
        return Tournament(
            id: data["id"] as? String ?? "",
            participantIds: participantIds,
            title: title,
            gameIds: gameIds,
            coveredGameIds: coveredGameIds,
            status: TournamentStatus(rawValue: statusRaw) ?? .upcoming,
            scheduledDate: scheduledDate,
            recurrence: Recurrence(rawValue: data["recurrence"] as? String ?? "none") ?? .none,
            reminderTime: reminderTime,
            round: round,
            history: history,
            createdBy: createdBy,
            createdAt: createdAt
        )
    }
    
    private func createEmptyResult<T>() -> T {
        // This is a placeholder - in practice, the return type would be optional
        // or we'd use a different pattern for transaction results
        return nil as! T
    }
}

// MARK: - Error Types

enum TournamentError: LocalizedError {
    case notFound
    case invalidState(String)
    
    var errorDescription: String? {
        switch self {
        case .notFound:
            return "Tournament not found"
        case .invalidState(let message):
            return message
        }
    }
}

// MARK: - Firestore Convertible Extension

extension Tournament {
    func toFirestore() -> [String: Any] {
        var data: [String: Any] = [
            "participantIds": self.participantIds,
            "title": self.title,
            "gameIds": self.gameIds,
            "coveredGameIds": self.coveredGameIds,
            "status": self.status.rawValue,
            "round": self.round,
            "createdBy": self.createdBy,
            "createdAt": Timestamp(date: self.createdAt)
        ]
        
        if let scheduledDate = self.scheduledDate {
            data["scheduledDate"] = Timestamp(date: scheduledDate)
        }
        
        if let reminderTime = self.reminderTime {
            data["reminderTime"] = [
                "hour": reminderTime.hour,
                "minute": reminderTime.minute
            ]
        }
        
        if let startedAt = self.startedAt {
            data["startedAt"] = Timestamp(date: startedAt)
        }
        
        if let completedAt = self.completedAt {
            data["completedAt"] = Timestamp(date: completedAt)
        }
        
        if !self.history.isEmpty {
            data["history"] = self.history.map { entry -> [String: Any] in
                var dict: [String: Any] = ["round": entry.round]
                if let completedAt = entry.completedAt {
                    dict["completedAt"] = Timestamp(date: completedAt)
                }
                if let winners = entry.winnerUids {
                    dict["winnerUids"] = winners
                }
                return dict
            }
        }
        
        if self.recurrence != .none {
            data["recurrence"] = self.recurrence.rawValue
        }
        
        return data
    }
}
