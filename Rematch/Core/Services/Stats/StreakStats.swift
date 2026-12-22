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

/// Outcome of one match from a single player's point of view
enum StreakOutcome: Equatable {
    case win, loss, draw
}

/// Single, tested streak implementation shared by overall and head-to-head stats.
enum StreakCore {
    /// Outcome for a player, or nil when the match doesn't affect streaks
    /// (progress results, matches the player isn't in, wins without winners).
    static func outcome(of match: Match, for playerUid: String, versusOnly: Bool) -> StreakOutcome? {
        guard match.participantIds.contains(playerUid) else { return nil }
        if versusOnly && match.mode != .versus { return nil }
        switch match.result.type {
        case .win:
            guard let winners = match.result.winnerUids, !winners.isEmpty else { return nil }
            return winners.contains(playerUid) ? .win : .loss
        case .draw: return .draw
        case .coopWin: return versusOnly ? nil : .win
        case .coopLoss: return versusOnly ? nil : .loss
        case .progress: return nil
        }
    }
    
    /// Outcomes ordered OLDEST first, regardless of the order matches were passed in.
    static func outcomes(from matches: [Match], for playerUid: String, versusOnly: Bool) -> [StreakOutcome] {
        matches
            .sorted { ($0.playedAt, $0.createdAt, $0.id) < ($1.playedAt, $1.createdAt, $1.id) }
            .compactMap { outcome(of: $0, for: playerUid, versusOnly: versusOnly) }
    }
    
    /// Streaks over oldest-first outcomes. current > 0 = win streak, < 0 = loss streak,
    /// 0 when the latest outcome is a draw (draws reset) or there are no outcomes.
    static func streaks(_ oldestFirst: [StreakOutcome]) -> (current: Int, longestWin: Int, longestLoss: Int) {
        var current = 0, longestWin = 0, longestLoss = 0
        for outcome in oldestFirst {
            switch outcome {
            case .win:
                current = current > 0 ? current + 1 : 1
                longestWin = max(longestWin, current)
            case .loss:
                current = current < 0 ? current - 1 : -1
                longestLoss = max(longestLoss, -current)
            case .draw:
                current = 0
            }
        }
        return (current, longestWin, longestLoss)
    }
}

/// Overall streak helpers - pure functions for calculating player-wide statistics
enum StreakStats {
    
    /// Calculate overall streak stats for a player across all their matches.
    /// Input order does not matter: matches are ordered by playedAt internally.
    /// Co-op wins/losses count; draws reset; progress is ignored.
    static func calculateOverallStreaks(from matches: [Match], playerUid: String) -> OverallStreakStats {
        let result = StreakCore.streaks(StreakCore.outcomes(from: matches, for: playerUid, versusOnly: false))
        return OverallStreakStats(
            currentWinStreak: max(0, result.current),
            currentLossStreak: min(0, result.current),
            longestWinStreak: result.longestWin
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

/// Lifetime summary for the Me tab, built on the same outcome rules as streaks (progress and
/// matches without the player are ignored; draws count as played but not as wins).
struct LifetimeStats: Equatable {
    var matches: Int
    var wins: Int
    var bestStreak: Int

    /// 0...1, nil when there is nothing to divide by.
    var winRate: Double? { matches > 0 ? Double(wins) / Double(matches) : nil }

    static func calculate(from matches: [Match], playerUid: String) -> LifetimeStats {
        let outcomes = StreakCore.outcomes(from: matches, for: playerUid, versusOnly: false)
        return LifetimeStats(
            matches: outcomes.count,
            wins: outcomes.filter { $0 == .win }.count,
            bestStreak: StreakCore.streaks(outcomes).longestWin)
    }
}
