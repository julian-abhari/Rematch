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
                if let winners = match.result.winnerUids {
                    let p1 = winners.contains(player1Uid), p2 = winners.contains(player2Uid)
                    if p1 && !p2 { player1Wins += 1 }
                    else if p2 && !p1 { player2Wins += 1 }
                    // both on the winning side: nobody beat anybody, so it is not a head-to-head win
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
    
    /// Current streak for a player over the given head-to-head matches (any input order).
    /// Positive = win streak, negative = loss streak, 0 = last game was a draw (or none).
    static func calculateCurrentStreak(
        from matches: [Match],
        playerUid: String
    ) -> Int {
        StreakCore.streaks(StreakCore.outcomes(from: matches, for: playerUid, versusOnly: true)).current
    }
    
    /// Current, longest win and longest loss streaks for a player (any input order)
    static func calculateStreakInfo(
        from matches: [Match],
        playerUid: String
    ) -> StreakInfo {
        let r = StreakCore.streaks(StreakCore.outcomes(from: matches, for: playerUid, versusOnly: true))
        return StreakInfo(currentStreak: r.current, longestWinStreak: r.longestWin, longestLossStreak: r.longestLoss)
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
