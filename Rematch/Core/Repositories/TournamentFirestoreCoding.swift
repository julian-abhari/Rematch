//
//  TournamentFirestoreCoding.swift
//  Rematch
//
//  Single Firestore <-> Tournament mapping shared by FirestoreTournamentRepository
//  and TournamentMatchCoordinator (previously duplicated in both).
//

import Foundation
import FirebaseFirestore

enum TournamentFirestoreCoding {
    static func encode(_ tournament: Tournament) -> [String: Any] {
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
            data["history"] = encodeHistory(tournament.history)
        }
        
        if tournament.recurrence != .none {
            data["recurrence"] = tournament.recurrence.rawValue
        }
        
        return data
    }
    
    static func encodeHistory(_ history: [TournamentHistoryEntry]) -> [[String: Any]] {
        history.map { entry in
            var dict: [String: Any] = ["round": entry.round, "completedAt": Timestamp(date: entry.completedAt)]
            if let winners = entry.winnerUids { dict["winnerUids"] = winners }
            return dict
        }
    }
    
    static func decode(_ data: [String: Any], id documentId: String) -> Tournament {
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
        
        var tournament = Tournament(
            id: documentId,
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
        // Not init parameters: assign after construction (they used to be read and then dropped).
        tournament.startedAt = startedAt
        tournament.completedAt = completedAt
        return tournament
    }
}
