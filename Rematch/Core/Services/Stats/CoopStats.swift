//
//  CoopStats.swift
//  Rematch
//
//  Co-op team statistics - pure functions, unit testable
//

import Foundation

/// Co-op team record summary
struct CoopTeamRecord: Equatable {
    var wins: Int      // coopWin count
    var losses: Int    // coopLoss count
    
    var totalGames: Int { wins + losses }
    
    /// Win percentage (0.0 to 1.0), or nil if no games
    var winPercentage: Double? {
        guard totalGames > 0 else { return nil }
        return Double(wins) / Double(totalGames)
    }
    
    var displayString: String {
        "\(wins)-\(losses)"
    }
}

/// Co-op stats helpers - pure functions for calculating co-op team statistics
enum CoopStats {
    
    /// Calculate co-op team record from a list of matches
    /// - Parameters:
    ///   - matches: All co-op matches for a game or friend pair
    /// - Returns: Team record (wins vs losses)
    static func calculateTeamRecord(from matches: [Match]) -> CoopTeamRecord {
        var wins = 0
        var losses = 0
        
        for match in matches {
            guard match.mode == .coop else { continue }
            
            switch match.result.type {
            case .coopWin:
                wins += 1
            case .coopLoss:
                losses += 1
            default:
                // progress doesn't count toward record
                break
            }
        }
        
        return CoopTeamRecord(wins: wins, losses: losses)
    }
    
    /// Get the latest progress entry from a list of co-op matches
    /// - Parameters:
    ///   - matches: Co-op matches sorted by playedAt descending (newest first)
    /// - Returns: The most recent progress-type match, or nil if none exist
    static func getLatestProgress(from matches: [Match]) -> Match? {
        // Sorted here so the result does not depend on the caller's ordering.
        matches
            .filter { $0.mode == .coop && $0.result.type == .progress }
            .max(by: { $0.playedAt < $1.playedAt })
    }
    
    /// Calculate progress bar value from a progress match
    /// - Parameters:
    ///   - match: A co-op progress match
    /// - Returns: Progress percentage (0-100), or nil if not available
    static func progressValue(from match: Match) -> Int? {
        guard match.mode == .coop else { return nil }
        guard match.result.type == .progress else { return nil }
        return match.result.progressPercent
    }
    
    /// Format progress label for display
    /// - Parameters:
    ///   - match: A co-op progress match
    /// - Returns: Human-readable progress string
    static func formatProgressLabel(from match: Match) -> String? {
        guard match.mode == .coop else { return nil }
        guard match.result.type == .progress else { return nil }
        
        if let percent = match.result.progressPercent {
            return "\(percent)%"
        } else if let label = match.result.progressLabel {
            return label
        }
        
        return nil
    }
    
    /// Get all progress sessions from co-op matches (sorted by date descending)
    static func getProgressSessions(from matches: [Match]) -> [Match] {
        matches
            .filter { $0.mode == .coop && $0.result.type == .progress }
            .sorted { $0.playedAt > $1.playedAt }
    }
}
