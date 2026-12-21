//
//  Tournament.swift
//  Rematch
//
//  Tournament model for Firestore
//

import Foundation

/// Tournament stored in Firestore
struct Tournament: Codable, Identifiable, Hashable {
    var id: String
    
    var participantIds: [String]
    var title: String
    var gameIds: [String]
    var coveredGameIds: [String]
    var status: TournamentStatus
    var scheduledDate: Date?
    var recurrence: Recurrence
    var reminderTime: ReminderTime?
    var round: Int
    var history: [TournamentHistoryEntry]
    var startedAt: Date?
    var completedAt: Date?
    var createdBy: String
    var createdAt: Date
    
    init(
        id: String = "",
        participantIds: [String],
        title: String,
        gameIds: [String],
        coveredGameIds: [String] = [],
        status: TournamentStatus = .upcoming,
        scheduledDate: Date? = nil,
        recurrence: Recurrence = .none,
        reminderTime: ReminderTime? = nil,
        round: Int = 1,
        history: [TournamentHistoryEntry] = [],
        createdBy: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.participantIds = participantIds
        self.title = title
        self.gameIds = gameIds
        self.coveredGameIds = coveredGameIds
        self.status = status
        self.scheduledDate = scheduledDate
        self.recurrence = recurrence
        self.reminderTime = reminderTime
        self.round = round
        self.history = history
        self.createdBy = createdBy
        self.createdAt = createdAt
    }
    
    // MARK: - Hashable
    
    static func == (lhs: Tournament, rhs: Tournament) -> Bool {
        lhs.id == rhs.id
    }
    
    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Tournament history entry for recurring rounds
struct TournamentHistoryEntry: Codable, Equatable {
    var round: Int
    var completedAt: Date
    var winnerUids: [String]?
}

/// Reminder time for tournament notifications
struct ReminderTime: Codable, Equatable {
    var hour: Int
    var minute: Int
}
