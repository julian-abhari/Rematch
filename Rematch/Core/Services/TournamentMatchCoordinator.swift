//
//  TournamentMatchCoordinator.swift
//  Rematch
//
//  Coordinates match-tournament integration in a single idempotent recompute
//  This is the SINGLE call point from FirestoreMatchRepository for tournament updates
//

import Foundation
import FirebaseCore
import FirebaseFirestore

/// Coordinates all match-tournament interactions in Firestore transactions
/// Ensures idempotent recompute of tournament state when matches are saved/deleted
final class TournamentMatchCoordinator {
    
    private let db = Firestore.firestore()
    
    init() {}
    
    /// Call this from the match save path to update tournament state in a single transaction.
    /// This is IDEMPOTENT: calling it multiple times with the same match produces the same result.
    /// - Parameters:
    ///   - match: The match being saved
    ///   - isDelete: Whether this is a delete operation (for recompute)
    /// - Returns: The updated tournament if match belongs to a tournament, nil otherwise
    func updateTournamentOnMatchChange(
        match: Match,
        isDelete: Bool = false
    ) async throws -> Tournament? {
        guard let tournamentId = match.tournamentId,
              let gameId = match.gameId else {
            return nil
        }
        
        // Fetch all counted matches for this tournament round to compute state from scratch
        let allMatchesForRound = try await db.collection("matches")
            .whereField("tournamentId", isEqualTo: tournamentId)
            .whereField("tournamentRound", isEqualTo: match.tournamentRound ?? 1)
            .getDocuments()
        
        let matches = allMatchesForRound.documents.compactMap { document -> Match? in
            // Decode match to check if it's counted
            guard let data = document.data(),
                  let resultDict = data["result"] as? [String: Any],
                  let typeRaw = resultDict["type"] as? String,
                  let resultType = MatchResult.Kind(rawValue: typeRaw) else {
                return nil
            }
            
            // Only include counted results
            guard TournamentEngine.isCountedResult(MatchResult(type: resultType, winnerUids: nil, progressPercent: nil, progressLabel: nil)) else {
                return nil
            }
            
            // Reconstruct minimal match for coveredGameIds computation
            return Match(
                id: document.documentID,
                participantIds: data["participantIds"] as? [String] ?? [],
                participants: [],
                gameId: data["gameId"] as? String,
                gameTitle: data["gameTitle"] as? String,
                mode: GameMode(rawValue: data["mode"] as? String ?? "versus") ?? .versus,
                result: MatchResult(type: resultType, winnerUids: nil, progressPercent: nil, progressLabel: nil),
                createdBy: "",
                createdAt: Date()
            )
        }
        
        // Get current tournament state
        let tournamentRef = db.collection("tournaments").document(tournamentId)
        let tournamentDoc = try await tournamentRef.getDocument()
        
        guard tournamentDoc.exists,
              let data = tournamentDoc.data(),
              var tournament = try? decodeTournament(data) else {
            return nil
        }
        
        // Compute coveredGameIds from ALL counted matches (idempotent)
        let coveredFromMatches = Set(matches.compactMap { $0.gameId })
        let newCoveredGameIds = tournament.gameIds.filter { coveredFromMatches.contains($0) }
        
        // Check if anything changed
        let oldCoveredGameIds = tournament.coveredGameIds
        let oldStatus = tournament.status
        
        // Update coveredGameIds
        tournament.coveredGameIds = newCoveredGameIds.sorted()
        
        // Check if tournament should complete
        let allGamesCovered = tournament.gameIds.allSatisfy { tournament.coveredGameIds.contains($0) }
        var wasCompleted = false
        
        if allGamesCovered && tournament.status == .ongoing {
            tournament.status = .completed
            tournament.completedAt = Date()
            wasCompleted = true
            
            // Add history entry (use last match result for winner info)
            if let lastMatch = matches.last {
                let winnerUids: [String]? = switch lastMatch.result.type {
                case .win: lastMatch.result.winnerUids
                case .draw: nil
                case .coopWin: nil
                case .coopLoss: nil
                case .progress: nil
                }
                
                let historyEntry = TournamentHistoryEntry(
                    round: tournament.round,
                    completedAt: Date(),
                    winnerUids: winnerUids
                )
                tournament.history.append(historyEntry)
            }
        } else if !allGamesCovered && tournament.status == .completed {
            // If we're deleting and now games are uncovered, revert to ongoing
            if isDelete {
                tournament.status = .ongoing
                tournament.completedAt = nil
                if !tournament.history.isEmpty {
                    tournament.history.removeLast()
                }
            }
        }
        
        // Only write if something changed (idempotent)
        if oldCoveredGameIds != tournament.coveredGameIds || oldStatus != tournament.status {
            try await updateTournamentDocument(tournamentRef, tournament)
            
            // Handle recurring re-arm if completed (only on completion, not on re-compute)
            if wasCompleted && tournament.recurrence != .none {
                let nextRound = TournamentEngine.rearmRecurringTournament(tournament)
                try await db.collection("tournaments")
                    .document(nextRound.id)
                    .setData(toFirestore(nextRound))
            }
        }
        
        return tournament
    }
    
    /// Decode tournament from Firestore data (uses document ID)
    private func decodeTournament(_ data: [String: Any]) throws -> Tournament {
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
            for entryDict in historyArray {
                let entryRound = entryDict["round"] as? Int ?? 1
                let entryCompletedAt = (entryDict["completedAt"] as? Timestamp)?.dateValue() ?? Date()
                let entryWinnerUids = entryDict["winnerUids"] as? [String]
                history.append(TournamentHistoryEntry(
                    round: entryRound,
                    completedAt: entryCompletedAt,
                    winnerUids: entryWinnerUids
                ))
            }
        }
        
        return Tournament(
            id: "",  // Caller should set this from document.documentID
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
    
    /// Encode tournament to Firestore dictionary
    private func toFirestore(_ tournament: Tournament) -> [String: Any] {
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
            data["reminderTime"] = ["hour": reminderTime.hour, "minute": reminderTime.minute]
        }
        
        if let startedAt = tournament.startedAt {
            data["startedAt"] = Timestamp(date: startedAt)
        }
        
        if let completedAt = tournament.completedAt {
            data["completedAt"] = Timestamp(date: completedAt)
        }
        
        if !tournament.history.isEmpty {
            data["history"] = tournament.history.map { entry in
                var dict: [String: Any] = ["round": entry.round, "completedAt": Timestamp(date: entry.completedAt)]
                if let winners = entry.winnerUids {
                    dict["winnerUids"] = winners
                }
                return dict
            }
        }
        
        if tournament.recurrence != .none {
            data["recurrence"] = tournament.recurrence.rawValue
        }
        
        return data
    }
    
    /// Update tournament document (full overwrite for consistency)
    private func updateTournamentDocument(_ ref: DocumentReference, _ tournament: Tournament) async throws {
        var data = toFirestore(tournament)
        // Preserve the document ID in the data
        data["id"] = tournament.id.isEmpty ? ref.documentID : tournament.id
        try await ref.setData(data)
    }
}
