//
//  MatchResult.swift
//  Rematch
//
//  Match result types and participant data
//

import Foundation

/// Participant in a match
struct Participant: Codable, Equatable {
    var uid: String
    var score: Double?
}

/// Match result data structure
struct MatchResult: Codable, Equatable {
    enum Kind: String, Codable {
        case win
        case draw
        case coopWin
        case coopLoss
        case progress
    }
    
    var type: Kind
    var winnerUids: [String]?
    var progressPercent: Int?
    var progressLabel: String?
}
