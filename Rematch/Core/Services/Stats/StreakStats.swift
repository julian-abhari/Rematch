//
//  StreakStats.swift
//  Rematch
//
//  Overall streak statistics - pure functions, unit testable
//

import Foundation

/// Overall streak stats for a player across all matches
struct OverallStreakStats: Equatable {
    var currentWinStreak: Int
    var currentLossStreak: Int  // Only one is non-zero at a time
    var longestWinStreak: Int
    
    var displayString: String {
        if currentWinStreak > 0 {
            return "W\(currentWinStreak)"
        } else if currentLossStreak < 0 {
            return "L\(-currentLossStreak)"
        } else {
            return "-"
        }
    }
}

/// Overall streak helpers - pure functions for calculating player-wide statistics
enum StreakStats {
    
    /// Calculate overall streak stats for a player across all their matches
    /// - Parameters:
    ///   - matches: All matches for a player, sorted by playedAt descending (newest first)
    ///   - playerUid: Player's UID
    /// - Returns: Overall streak statistics
    static func calculateOverallStreaks(from matches: [Match], playerUid: String) -> OverallStreakStats {
        var currentStreak = 0  // Positive = win streak, negative = loss streak
        var longestWinStreak = 0
        
        for match in matches {
            let playerWon: Bool?
            
            switch match.result.type {
            case .win:
                playerWon = match.result.winnerUids?.contains(playerUid) ?? false
            case .draw:
                // Draws reset streaks
                if currentStreak != 0 {
                    if currentStreak > 0 {
                        longestWinStreak = max(longestWinStreak, currentStreak)
                    }
                    currentStreak = 0
                }
                continue
            case .coopWin:
                // Co-op wins count as wins for overall streaks
                playerWon = true
            case .coopLoss:
                // Co-op losses count as losses for overall streaks
                playerWon = false
            case .progress:
                // Progress doesn't affect streaks
                continue
            }
            
            if let won = playerWon {
                if won {
                    currentStreak += 1
                    longestWinStreak = max(longestWinStreak, currentStreak)
                } else {
                    if currentStreak > 0 {
                        longestWinStreak = max(longestWinStreak, currentStreak)
                    }
                    currentStreak = -1
                }
            }
        }
        
        // Final update for longest streak
        if currentStreak > 0 {
            longestWinStreak = max(longestWinStreak, currentStreak)
        }
        
        return OverallStreakStats(
            currentWinStreak: max(0, currentStreak),
            currentLossStreak: min(0, currentStreak),
            longestWinStreak: longestWinStreak
        )
    }
    
    /// Check if a player is currently on a win streak
    static func isOnWinStreak(from matches: [Match], playerUid: String) -> Bool {
        let stats = calculateOverallStreaks(from: matches, playerUid: playerUid)
        return stats.currentWinStreak > 0
    }
    
    /// Get the current streak value (positive for wins, negative for losses)
    static func getCurrentStreakValue(from matches: [Match], playerUid: String) -> Int {
        let stats = calculateOverallStreaks(from: matches, playerUid: playerUid)
        return stats.currentWinStreak + stats.currentLossStreak
    }
}
