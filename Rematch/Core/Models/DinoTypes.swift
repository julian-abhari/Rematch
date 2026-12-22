//
//  DinoTypes.swift
//  Rematch
//
//  Dino species and expression enums for avatar configuration
//

import Foundation

/// Dino species available for avatar customization
enum DinoSpecies: String, Codable, CaseIterable {
    case raptor
    case triceratops
    case trex
    case pterodactyl
    
    var displayName: String {
        switch self {
        case .raptor: "Raptor"
        case .triceratops: "Triceratops"
        case .trex: "T. Rex"
        case .pterodactyl: "Pterodactyl"
        }
    }
    
    var emoji: String {
        switch self {
        case .raptor, .trex: "🦖"
        case .triceratops: "🦕"
        case .pterodactyl: "🦇"
        }
    }
}

/// Dino expressions for avatar face states
enum DinoExpression: String, Codable, CaseIterable {
    case happy
    case smug
    case shocked
    case sad
    case determined
    case sleepy
    case neutral
    
    var displayName: String {
        switch self {
        case .happy: "Happy"
        case .smug: "Smug"
        case .shocked: "Shocked"
        case .sad: "Sad"
        case .determined: "Determined"
        case .sleepy: "Sleepy"
        case .neutral: "Neutral"
        }
    }
}

/// Game mode: versus or co-op
enum GameMode: String, Codable {
    case versus
    case coop
    
    var displayName: String {
        switch self {
        case .versus: "Versus"
        case .coop: "Co-op"
        }
    }
}

/// Game kind: video or board game
enum GameKind: String, Codable {
    case video
    case board
    
    var displayName: String {
        switch self {
        case .video: "Video Game"
        case .board: "Board Game"
        }
    }
}

/// Tournament status lifecycle
enum TournamentStatus: String, Codable {
    case upcoming
    case ongoing
    case completed
    
    var displayName: String {
        switch self {
        case .upcoming: "Upcoming"
        case .ongoing: "Ongoing"
        case .completed: "Completed"
        }
    }
}

/// Tournament recurrence pattern
enum Recurrence: String, Codable {
    case none
    case daily
    case weekly
    case monthly
    
    var displayName: String {
        switch self {
        case .none: "No Repeat"
        case .daily: "Daily"
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        }
    }
}
