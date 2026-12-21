//
//  HeadToHeadStats.swift
//  Rematch
//
//  Head-to-head statistics - pure functions, unit testable
//

import Foundation

/// Head-to-head match summary between two players
struct HeadToHeadSummary: Equatable {
    var player1Wins: Int
    var player2Wins: Int
    var draws: Int
    
    var totalGames: Int { player1Wins + player2Wins + draws }
    
    /// Player 1 win percentage (0.0 to 1.0), or nil if no games
    var player1WinPercentage: Double? {
        guard totalGames > 0 else { return nil }
        return Double(player1Wins) / Double(totalGames)
    }
    
    var displayString: String {
        "\(player1Wins) - \(player2Wins)"
    }
}

/// Streak information for a player
struct StreakInfo: Equatable {
    var currentStreak: Int  // Positive = wins, negative = losses
    var longestWinStreak: Int
    var longestLossStreak: Int
}

/// Head-to-head stats helpers - pure functions for calculating statistics
enum HeadToHeadStats {
    
    /// Calculate head-to-head summary between two players
    /// - Parameters:
    ///   - matches: All matches between the two players
    ///   - player1Uid: First player's UID
    ///   - player2Uid: Second player's UID
    /// - Returns: Head-to-head summary
    static func calculateSummary(
        from matches: [Match],
        player1Uid: String,
        player2Uid: String
    ) -> HeadToHeadSummary {
        var player1Wins = 0
        var player2Wins = 0
        var draws = 0
        
        for match in matches {
            // Only count versus mode for head-to-head
            guard match.mode == .versus else { continue }
            
            // Ensure both players are in the match
            guard match.participantIds.contains(player1Uid),
                  match.participantIds.contains(player2Uid) else { continue }
            
            switch match.result.type {
            case .win:
                if let winners = match.result.winnerUids, winners.contains(player1Uid) {
                    player1Wins += 1
                } else if let winners = match.result.winnerUids, winners.contains(player2Uid) {
                    player2Wins += 1
                }
            case .draw:
                draws += 1
            default:
                // coopWin, coopLoss, progress don't count for head-to-head
                break
            }
        }
        
        return HeadToHeadSummary(
            player1Wins: player1Wins,
            player2Wins: player2Wins,
            draws: draws
        )
    }
    
    /// Calculate current streak for a player against another player
    /// - Parameters:
    ///   - matches: Matches sorted by playedAt descending (newest first)
    ///   - playerUid: Player's UID
    /// - Returns: Current streak (positive = wins, negative = losses)
    static func calculateCurrentStreak(
        from matches: [Match],
        playerUid: String
    ) -> Int {
        var streak = 0
        var counting = true
        
        for match in matches where counting {
            guard match.mode == .versus else { continue }
            
            switch match.result.type {
            case .win:
                if let winners = match.result.winnerUids, winners.contains(playerUid) {
                    streak += 1
                } else {
                    // Player lost, streak ends
                    counting = false
                }
            case .draw:
                // Draws don't break streaks but don't extend them either
                continue
            default:
                // Other result types don't count
                continue
            }
        }
        
        return streak
    }
    
    /// Calculate longest win/loss streaks for a player
    static func calculateStreakInfo(
        from matches: [Match],
        playerUid: String
    ) -> StreakInfo {
        var currentStreak = 0
        var longestWinStreak = 0
        var longestLossStreak = 0
        
        for match in matches {
            guard match.mode == .versus else { continue }
            
            switch match.result.type {
            case .win:
                if let winners = match.result.winnerUids, winners.contains(playerUid) {
                    currentStreak += 1
                    longestWinStreak = max(longestWinStreak, currentStreak)
                } else {
                    longestLossStreak = max(longestLossStreak, -currentStreak)
                    currentStreak = 0
                }
            case .draw:
                // Draws reset streak tracking
                currentStreak = 0
            default:
                continue
            }
        }
        
        // Final check for negative streak
        if currentStreak < 0 {
            longestLossStreak = max(longestLossStreak, -currentStreak)
        }
        
        return StreakInfo(
            currentStreak: currentStreak,
            longestWinStreak: longestWinStreak,
            longestLossStreak: longestLossStreak
        )
    }
    
    /// Get matches between two players, sorted by date descending
    static func getMatchesBetween(
        allMatches: [Match],
        player1Uid: String,
        player2Uid: String
    ) -> [Match] {
        allMatches
            .filter { match in
                match.participantIds.contains(player1Uid) &&
                match.participantIds.contains(player2Uid)
            }
            .sorted { $0.playedAt > $1.playedAt }
    }
}
