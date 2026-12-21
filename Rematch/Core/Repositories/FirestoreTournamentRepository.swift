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
    
    func createTournament(_ tournament: Tournament) async throws {
        let data = try encode(tournament)
        var dataWithId = data
        dataWithId["id"] = tournament.id.isEmpty ? UUID().uuidString : tournament.id
        try await db.collection("tournaments").document(dataWithId["id"] as! String).setData(dataWithId)
    }
    
    func getTournament(id: String) async throws -> Tournament? {
        let doc = try await db.collection("tournaments").document(id).getDocument()
        guard doc.exists else { return nil }
        return try decode(doc.data()!, id: doc.documentID)
    }
    
    func updateTournament(_ tournament: Tournament) async throws {
        let data = try encode(tournament)
        var dataWithId = data
        dataWithId["id"] = tournament.id
        try await db.collection("tournaments").document(tournament.id).setData(dataWithId)
    }
    
    func getTournaments(for uid: String) async throws -> [Tournament] {
        let snapshot = try await db.collection("tournaments")
            .whereField("participantIds", arrayContains: uid)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        
        return snapshot.documents.compactMap { document -> Tournament? in
            try self.decode(document.data(), id: document.documentID)
        }
    }
    
    func getTournaments(for uid: String, status: TournamentStatus) async throws -> [Tournament] {
        let snapshot = try await db.collection("tournaments")
            .whereField("participantIds", arrayContains: uid)
            .whereField("status", isEqualTo: status.rawValue)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        
        return snapshot.documents.compactMap { document -> Tournament? in
            try self.decode(document.data(), id: document.documentID)
        }
    }
    
    func startTournament(id: String) async throws {
        guard var tournament = try await getTournament(id: id) else { return }
        let updated = TournamentEngine.startTournament(tournament)
        try await updateTournament(updated)
    }
    
    func completeTournament(id: String, winnerUids: [String]?) async throws {
        guard var tournament = try await getTournament(id: id) else { return }
        
        let historyEntry = TournamentHistoryEntry(
            round: tournament.round,
            completedAt: Date(),
            winnerUids: winnerUids
        )
        
        tournament.status = .completed
        tournament.completedAt = Date()
        tournament.history.append(historyEntry)
        
        try await updateTournament(tournament)
    }
    
    func onMatchSaved(_ match: Match) async throws {
        guard let tournamentId = match.tournamentId,
              TournamentEngine.isCountedResult(match.result),
              let gameId = match.gameId else { return }
        
        // Use a Firestore transaction for idempotent update
        try await db.runTransaction { transaction, errorPointer in
            // Fetch the tournament document
            let tournamentRef = self.db.collection("tournaments").document(tournamentId)
            let tournamentDoc = try transaction.getDocument(tournamentRef)
            
            guard let data = tournamentDoc.data(),
                  var tournament = try? self.decode(data, id: tournamentRef.documentID) else {
                return
            }
            
            // Get all counted matches for this tournament round to compute state from scratch
            let allMatchesSnapshot = try? self.db.collection("matches")
                .whereField("tournamentId", isEqualTo: tournamentId)
                .whereField("tournamentRound", isEqualTo: match.tournamentRound ?? 1)
                .getDocuments()
            
            // Compute coveredGameIds from ALL counted matches (idempotent)
            let coveredFromMatches = Set(allMatchesSnapshot?.documents.compactMap { doc -> String? in
                guard let d = doc.data(),
                      let resultDict = d["result"] as? [String: Any],
                      let typeRaw = resultDict["type"] as? String,
                      let resultType = MatchResult.Kind(rawValue: typeRaw),
                      TournamentEngine.isCountedResult(MatchResult(type: resultType, winnerUids: nil, progressPercent: nil, progressLabel: nil)),
                      let gid = d["gameId"] as? String else { return nil }
                return gid
            } ?? [])
            
            let oldCoveredGameIds = tournament.coveredGameIds
            let oldStatus = tournament.status
            
            // Update coveredGameIds
            tournament.coveredGameIds = tournament.gameIds.filter { coveredFromMatches.contains($0) }.sorted()
            
            // Check if tournament should complete
            let allGamesCovered = tournament.gameIds.allSatisfy { tournament.coveredGameIds.contains($0) }
            var wasCompleted = false
            
            if allGamesCovered && tournament.status == .ongoing {
                tournament.status = .completed
                tournament.completedAt = Date()
                wasCompleted = true
                
                // Add history entry (use current match result for winner info)
                let winnerUids: [String]? = switch match.result.type {
                case .win: match.result.winnerUids
                case .draw, .coopWin, .coopLoss, .progress: nil
                }
                
                let historyEntry = TournamentHistoryEntry(
                    round: tournament.round,
                    completedAt: Date(),
                    winnerUids: winnerUids
                )
                tournament.history.append(historyEntry)
            }
            
            // Only write if something changed (idempotent)
            if oldCoveredGameIds != tournament.coveredGameIds || oldStatus != tournament.status {
                var tournamentData = try self.encode(tournament)
                tournamentData["id"] = tournament.id
                transaction.setData(tournamentData, forDocument: tournamentRef)
                
                // Handle recurring re-arm if completed (only on completion, not on re-compute)
                if wasCompleted && tournament.recurrence != .none {
                    let nextRound = TournamentEngine.rearmRecurringTournament(tournament)
                    var nextData = try self.encode(nextRound)
                    nextData["id"] = nextRound.id
                    let nextRef = self.db.collection("tournaments").document(nextRound.id)
                    transaction.setData(nextData, forDocument: nextRef)
                }
            }
        }
    }
    
    func onMatchDeleted(matchId: String, gameId: String?) async throws {
        // Simplified - in practice would need full tournament ID and round info
    }
    
    func observeTournaments(for uid: String) -> AsyncStream<[Tournament]> {
        AsyncStream { continuation in
            let listener = db.collection("tournaments")
                .whereField("participantIds", arrayContains: uid)
                .order(by: "createdAt", descending: true)
                .addSnapshotListener { snapshot, error in
                    let tournaments = snapshot?.documents.compactMap { document -> Tournament? in
                        try? self.decode(document.data(), id: document.documentID)
                    } ?? []
                    continuation.yield(tournaments)
                }
            continuation.onTermination = { _ in listener.remove() }
        }
    }
    
    func observeTournament(id: String) -> AsyncStream<Tournament> {
        AsyncStream { continuation in
            let listener = db.collection("tournaments")
                .document(id)
                .addSnapshotListener { document, error in
                    if let data = document?.data(),
                       let tournament = try? self.decode(data, id: document!.documentID) {
                        continuation.yield(tournament)
                    }
                }
            continuation.onTermination = { _ in listener.remove() }
        }
    }
    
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
    
    private func decode(_ data: [String: Any], id documentId: String) throws -> Tournament {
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
            id: documentId,  // FIX: Use the actual document ID passed in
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
}

