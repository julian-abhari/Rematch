//
//  Match.swift
//  Rematch
//
//  Match model for Firestore
//

import Foundation

/// Match stored in Firestore
struct Match: Codable, Identifiable {
    var id: String
    
    var participantIds: [String]
    var participants: [Participant]
    var gameId: String?
    var gameTitle: String?
    var mode: GameMode
    var result: MatchResult
    var description: String?
    var media: [MediaItem]
    var tournamentId: String?
    var tournamentRound: Int?
    var playedAt: Date
    var createdBy: String
    var createdAt: Date
    var updatedAt: Date
    
    init(
        id: String = "",
        participantIds: [String],
        participants: [Participant] = [],
        gameId: String? = nil,
        gameTitle: String? = nil,
        mode: GameMode,
        result: MatchResult,
        description: String? = nil,
        media: [MediaItem] = [],
        tournamentId: String? = nil,
        tournamentRound: Int? = nil,
        playedAt: Date = Date(),
        createdBy: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.participantIds = participantIds
        self.participants = participants
        self.gameId = gameId
        self.gameTitle = gameTitle
        self.mode = mode
        self.result = result
        self.description = description
        self.media = media
        self.tournamentId = tournamentId
        self.tournamentRound = tournamentRound
        self.playedAt = playedAt
        self.createdBy = createdBy
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}
