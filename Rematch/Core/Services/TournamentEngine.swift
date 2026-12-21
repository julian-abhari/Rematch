//
//  TournamentEngine.swift
//  Rematch
//
//  Pure tournament completion logic - unit testable without Firebase
//  Given a tournament + counted match result → returns updated tournament state
//

import Foundation

/// Result of applying a match change to a tournament
struct TournamentUpdateResult {
    var tournament: Tournament
    var wasCompleted: Bool
    var winnerUids: [String]?
    var message: String?  // e.g., "Draw — rematch?"
}

/// Tournament engine - pure functions for tournament state transitions
/// These functions are side-effect free and can be unit tested independently
enum TournamentEngine {
    
    /// Check if a match result counts toward tournament completion
    /// Only win/draw/coopWin/coopLoss count; progress does NOT count
    static func isCountedResult(_ result: MatchResult) -> Bool {
        switch result.type {
        case .win, .draw, .coopWin, .coopLoss:
            return true
        case .progress:
            return false
        }
    }
    
    /// Apply a counted match result to a tournament
    /// - Parameters:
    ///   - tournament: Current tournament state
    ///   - matchResult: The match result (must be a counted result)
    ///   - gameId: The game ID of the match
    /// - Returns: Updated tournament with coveredGameIds updated, possibly completed
    static func applyCountedMatch(
        to tournament: Tournament,
        matchResult: MatchResult,
        gameId: String
    ) -> TournamentUpdateResult {
        precondition(isCountedResult(matchResult), "Only counted results should be passed to applyCountedMatch")
        
        var updated = tournament
        var wasCompleted = false
        var winnerUids: [String]? = nil
        var message: String? = nil
        
        // Add game to covered list if not already there
        if !updated.coveredGameIds.contains(gameId) {
            updated.coveredGameIds.append(gameId)
        }
        
        // Check if tournament is now complete (all games covered)
        let allGamesCovered = updated.gameIds.allSatisfy { updated.coveredGameIds.contains($0) }
        
        if allGamesCovered && updated.status == .ongoing {
            // Tournament completes!
            updated.status = .completed
            updated.completedAt = Date()
            wasCompleted = true
            
            // Determine winner/tie based on match result
            switch matchResult.type {
            case .win:
                winnerUids = matchResult.winnerUids
            case .draw:
                // Tie - no winner, suggest rematch
                message = "Draw — rematch?"
                winnerUids = nil
            case .coopWin:
                // In co-op, both participants win together
                winnerUids = nil  // Co-op doesn't have a single winner
                message = "Team victory!"
            case .coopLoss:
                // Co-op loss doesn't determine tournament winner
                message = "Team defeat — try again?"
            case .progress:
                fatalError("Progress should not reach this code path")
            }
            
            // Add to history
            let historyEntry = TournamentHistoryEntry(
                round: updated.round,
                completedAt: Date(),
                winnerUids: winnerUids
            )
            updated.history.append(historyEntry)
        }
        
        return TournamentUpdateResult(
            tournament: updated,
            wasCompleted: wasCompleted,
            winnerUids: winnerUids,
            message: message
        )
    }
    
    /// Recompute tournament state after a match is deleted
    /// Removes the game from coveredGameIds if no other counted matches exist for that game
    static func recomputeAfterMatchDeletion(
        tournament: Tournament,
        deletedGameId: String,
        allMatchesForTournamentRound: [Match]
    ) -> Tournament {
        var updated = tournament
        
        // Check if any other counted matches exist for this game in the same round
        let hasOtherCountedMatches = allMatchesForTournamentRound.contains { match in
            match.gameId == deletedGameId &&
            match.tournamentId == tournament.id &&
            match.tournamentRound == tournament.round &&
            isCountedResult(match.result)
        }
        
        if !hasOtherCountedMatches {
            // Remove from covered list
            updated.coveredGameIds = updated.coveredGameIds.filter { $0 != deletedGameId }
            
            // If tournament was completed, revert to ongoing (edge case)
            if updated.status == .completed && !updated.gameIds.allSatisfy({ updated.coveredGameIds.contains($0) }) {
                updated.status = .ongoing
                updated.completedAt = nil
                // Remove the last history entry (the one we're undoing)
                if !updated.history.isEmpty {
                    updated.history.removeLast()
                }
            }
        }
        
        return updated
    }
    
    /// Start an upcoming tournament (transition to ongoing)
    static func startTournament(_ tournament: Tournament) -> Tournament {
        var updated = tournament
        updated.status = .ongoing
        updated.startedAt = Date()
        return updated
    }
    
    /// Recurrence re-arm: create next round after completion
    static func rearmRecurringTournament(_ tournament: Tournament) -> Tournament {
        precondition(tournament.recurrence != .none, "Only recurring tournaments can be re-armed")
        precondition(tournament.status == .completed, "Only completed tournaments can be re-armed")
        
        var next = Tournament(
            id: UUID().uuidString,  // New tournament ID for the new round
            participantIds: tournament.participantIds,
            title: tournament.title,
            gameIds: tournament.gameIds,  // Same games (locked)
            coveredGameIds: [],  // Reset coverage
            status: .upcoming,
            scheduledDate: nextScheduledDate(for: tournament),
            recurrence: tournament.recurrence,
            reminderTime: tournament.reminderTime,
            round: tournament.round + 1,  // Increment round number
            history: tournament.history,  // Keep history
            createdBy: tournament.createdBy,
            createdAt: Date()
        )
        
        return next
    }
    
    /// Calculate the next scheduled date based on recurrence
    private static func nextScheduledDate(for tournament: Tournament) -> Date? {
        guard let baseDate = tournament.scheduledDate else { return nil }
        
        switch tournament.recurrence {
        case .daily:
            return Calendar.current.date(byAdding: .day, value: 1, to: baseDate)
        case .weekly:
            return Calendar.current.date(byAdding: .weekOfYear, value: 1, to: baseDate)
        case .monthly:
            return Calendar.current.date(byAdding: .month, value: 1, to: baseDate)
        case .none:
            return nil
        }
    }
    
    /// Check if a tournament is complete
    static func isComplete(_ tournament: Tournament) -> Bool {
        tournament.status == .completed ||
        tournament.gameIds.allSatisfy { tournament.coveredGameIds.contains($0) }
    }
    
    /// Get completion progress as a fraction (covered / total games)
    static func completionProgress(_ tournament: Tournament) -> Double {
        guard !tournament.gameIds.isEmpty else { return 1.0 }
        return Double(tournament.coveredGameIds.count) / Double(tournament.gameIds.count)
    }
}
