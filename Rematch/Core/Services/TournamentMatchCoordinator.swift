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
    
    /// Call this from the match save/edit/delete path to update tournament state.
    /// This is IDEMPOTENT: calling it multiple times with the same match produces the same result.
    /// 
    /// DESIGN: Query for matches happens OUTSIDE the transaction (client SDK doesn't allow queries inside).
    /// We compute tournament state from ALL counted matches, then do a simple document update inside.
    /// - Parameters:
    ///   - match: The match being saved/deleted
    ///   - isDelete: Whether this is a delete operation (for recompute logic)
    /// - Returns: The updated tournament if match belongs to a tournament, nil otherwise
    func updateTournamentOnMatchChange(
        match: Match,
        isDelete: Bool = false
    ) async throws -> Tournament? {
        guard let tournamentId = match.tournamentId,
              let gameId = match.gameId,
              TournamentEngine.isCountedResult(match.result),
              let round = match.tournamentRound else {
            return nil
        }
        
        // STEP 1: OUTSIDE transaction - Fetch ALL counted matches for this tournament round
        // This is allowed (queries work outside transactions)
        let allMatchesSnapshot = try await db.collection("matches")
            .whereField("tournamentId", isEqualTo: tournamentId)
            .whereField("tournamentRound", isEqualTo: round)
            .getDocuments()
        
        // Compute which games are covered from ALL counted matches (idempotent)
        let coveredFromMatches = Set(allMatchesSnapshot.documents.compactMap { document -> String? in
            let d = document.data()
            guard let resultDict = d["result"] as? [String: Any],
                  let typeRaw = resultDict["type"] as? String,
                  let resultType = MatchResult.Kind(rawValue: typeRaw),
                  TournamentEngine.isCountedResult(MatchResult(type: resultType, winnerUids: nil, progressPercent: nil, progressLabel: nil)),
                  let gid = d["gameId"] as? String else { return nil }
            return gid
        })
        
        // STEP 2: Get current tournament state
        let tournamentRef = db.collection("tournaments").document(tournamentId)
        let tournamentDoc = try await tournamentRef.getDocument()
        
        guard tournamentDoc.exists,
              let data = tournamentDoc.data(),
              var tournament = try? decodeTournament(data, documentId: tournamentDoc.documentID) else {
            return nil
        }
        
        // STEP 3: Compute new state purely from ALL counted matches (idempotent recompute)
        let oldCoveredGameIds = tournament.coveredGameIds
        let oldStatus = tournament.status
        
        // Fetch ALL counted matches for this round to compute proper winner determination
        let allCountedMatches = allMatchesSnapshot.documents.compactMap { document -> Match? in
            guard let data = document.data(),
                  let resultDict = data["result"] as? [String: Any],
                  let typeRaw = resultDict["type"] as? String,
                  let resultType = MatchResult.Kind(rawValue: typeRaw),
                  TournamentEngine.isCountedResult(MatchResult(type: resultType, winnerUids: nil, progressPercent: nil, progressLabel: nil)),
                  let gameId = data["gameId"] as? String else { return nil }
            
            // Reconstruct match for winner determination
            let participantIds = data["participantIds"] as? [String] ?? []
            return Match(
                id: document.documentID,
                participantIds: participantIds,
                mode: .versus,  // Default - would need proper mode field in match schema
                result: MatchResult(type: resultType, winnerUids: nil, progressPercent: nil, progressLabel: nil),
                createdBy: "",
                tournamentId: tournamentId,
                tournamentRound: round,
                gameId: gameId
            )
        }
        
        // Use the proper winner determination from ALL counted matches
        let updateResult = TournamentEngine.computeTournamentState(from: allCountedMatches, for: tournament)
        tournament = updateResult.tournament
        
        let wasCompleted = updateResult.wasCompleted
        
        // Handle reversion on delete
        if !tournament.gameIds.allSatisfy { tournament.coveredGameIds.contains($0) } && 
           oldStatus == .completed && isDelete {
            // If deleting a match uncovered games, revert to ongoing
            tournament.status = .ongoing
            tournament.completedAt = nil
            if !tournament.history.isEmpty {
                tournament.history.removeLast()
            }
        }
        
        // STEP 4: INSIDE transaction - Just update the document (no queries allowed inside)
        // This is safe: client SDK allows getDocument and setData/updateData in transactions
        if oldCoveredGameIds != tournament.coveredGameIds || oldStatus != tournament.status {
            try await db.runTransaction { transaction, errorPointer in
                // Get the current document (allowed inside transaction)
                let currentDoc = try? transaction.getDocument(tournamentRef)
                
                // Check if anything actually changed on the server (optimistic concurrency)
                if let currentDoc = currentDoc,
                   let currentData = currentDoc.data(),
                   let currentCovered = currentData["coveredGameIds"] as? [String],
                   let currentStatus = currentData["status"] as? String,
                   currentCovered.sorted() == tournament.coveredGameIds.sorted() &&
                   currentStatus == tournament.status.rawValue {
                    // No change needed - someone else already made this update (idempotent)
                    return nil
                }
                
                // Write the updated tournament data
                var tournamentData = try? self.encodeTournament(tournament)
                guard var tournamentData = tournamentData else {
                    errorPointer?.pointee = NSError(domain: "TournamentMatchCoordinator", code: 500, userInfo: [NSLocalizedDescriptionKey: "Failed to encode tournament"])
                    return nil
                }
                tournamentData["id"] = tournament.id.isEmpty ? tournamentRef.documentID : tournament.id
                transaction.setData(tournamentData, forDocument: tournamentRef)
                
                // Handle recurring re-arm if just completed (only on completion, not on re-compute)
                if wasCompleted && tournament.recurrence != .none {
                    let nextRound = TournamentEngine.rearmRecurringTournament(tournament)
                    var nextData = try? self.encodeTournament(nextRound)
                    guard var nextData = nextData else { return nil }
                    nextData["id"] = nextRound.id
                    let nextRef = self.db.collection("tournaments").document(nextRound.id)
                    transaction.setData(nextData, forDocument: nextRef)
                }
                return nil
            }
        }
        
        return tournament
    }
    
    /// Decode tournament from Firestore data (uses document ID)
    private func decodeTournament(_ data: [String: Any], documentId: String) throws -> Tournament {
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
            id: documentId,  // Use the actual document ID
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
    private func encodeTournament(_ tournament: Tournament) throws -> [String: Any] {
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

}
