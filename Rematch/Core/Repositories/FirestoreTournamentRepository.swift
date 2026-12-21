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
        try await db.collection("tournaments").document(tournament.id).setData(data)
    }
    
    func getTournament(id: String) async throws -> Tournament? {
        let doc = try await db.collection("tournaments").document(id).getDocument()
        guard doc.exists else { return nil }
        var tournament = try decode(doc.data()!)
        tournament.id = doc.documentID  // FIX: Use document ID, not empty string
        return tournament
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
        
        return snapshot.documents.compactMap { document -> Tournament? in
            var tournament = try self.decode(document.data())
            tournament.id = document.documentID  // FIX: Use document ID
            return tournament
        }
    }
    
    func getTournaments(for uid: String, status: TournamentStatus) async throws -> [Tournament] {
        let snapshot = try await db.collection("tournaments")
            .whereField("participantIds", arrayContains: uid)
            .whereField("status", isEqualTo: status.rawValue)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        
        return snapshot.documents.compactMap { document -> Tournament? in
            var tournament = try self.decode(document.data())
            tournament.id = document.documentID  // FIX: Use document ID
            return tournament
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
        
        guard var tournament = try await getTournament(id: tournamentId) else { return }
        
        let result = TournamentEngine.applyCountedMatch(
            to: tournament,
            matchResult: match.result,
            gameId: gameId
        )
        
        if result.tournament.coveredGameIds != tournament.coveredGameIds ||
           result.tournament.status != tournament.status {
            try await updateTournament(result.tournament)
            
            if result.wasCompleted && tournament.recurrence != .none {
                let nextRound = TournamentEngine.rearmRecurringTournament(result.tournament)
                try await createTournament(nextRound)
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
                        var tournament = try? self.decode(document.data())
                        tournament?.id = document.documentID  // FIX: Use document ID
                        return tournament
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
                       var tournament = try? self.decode(data) {
                        tournament.id = document!.documentID  // FIX: Use document ID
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
}

