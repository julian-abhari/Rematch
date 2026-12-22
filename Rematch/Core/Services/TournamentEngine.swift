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
    
    /// Apply a counted match result to a tournament (DEPRECATED - use computeTournamentState instead)
    /// This is kept for backwards compatibility with incremental updates.
    /// Note: Winner determination in this method uses only the single match result (not a full tally).
    /// For proper per-player winner tallies, use computeTournamentState(from:for:) with all matches.
    static func applyCountedMatch(
        to tournament: Tournament,
        matchResult: MatchResult,
        gameId: String
    ) -> TournamentUpdateResult {
        guard isCountedResult(matchResult) else {
            return TournamentUpdateResult(tournament: tournament, wasCompleted: false, winnerUids: nil, message: nil)
        }
        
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
            
            // Determine winner/tie based on match result (single-match determination for backwards compat)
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
                break  // unreachable: filtered by the guard above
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
    
    /// Match data for winner determination (simplified structure from Firestore)
    struct RawMatchData {
        let gameId: String
        let resultType: MatchResult.Kind
        let winnerUids: [String]?
        let participantIds: [String]
    }
    
    /// Compute complete tournament state from ALL counted matches in the round.
    /// This is IDEMPOTENT: calling it with the same set of matches always produces the same result.
    /// 
    /// Winner determination: Per-player win tally across ALL counted matches of the round.
    /// - The winner is the player with the MOST wins across all games they played.
    /// - A tie ("Draw — rematch?") only occurs when two or more players have EQUAL highest win counts.
    /// - Co-op wins (coopWin) count as a win for BOTH participants in that match.
    /// - Co-op losses (coopLoss) do NOT count toward anyone's win tally.
    /// - Draw results do NOT add to anyone's win tally (no winner in that game).
    /// - Progress results are ignored entirely.
    /// 
    /// - Parameters:
    ///   - rawMatches: Raw match data for all counted matches in the round
    ///   - tournament: Current tournament state (used for gameIds, participantIds)
    /// - Returns: Updated tournament with coveredGameIds and winner determined from all matches
    static func computeTournamentState(
        from rawMatches: [RawMatchData],
        for tournament: Tournament
    ) -> TournamentUpdateResult {
        // Compute coveredGameIds from all counted matches (idempotent)
        let coveredFromMatches = Set(rawMatches.compactMap { $0.gameId })
        var updated = tournament
        updated.coveredGameIds = tournament.gameIds.filter { coveredFromMatches.contains($0) }.sorted()
        
        // Check if tournament is now complete (all games covered)
        let allGamesCovered = updated.gameIds.allSatisfy { updated.coveredGameIds.contains($0) }
        let wasCompleted = allGamesCovered && updated.status == .ongoing
        
        if allGamesCovered && updated.status == .ongoing {
            // Tournament completes! Determine winner from per-player tally
            updated.status = .completed
            updated.completedAt = Date()
            
            let winnerResult = determineWinner(from: rawMatches, participants: updated.participantIds)
            updated.history.append(TournamentHistoryEntry(
                round: updated.round,
                completedAt: Date(),
                winnerUids: winnerResult.winnerUids
            ))
            
            return TournamentUpdateResult(
                tournament: updated,
                wasCompleted: true,
                winnerUids: winnerResult.winnerUids,
                message: winnerResult.message
            )
        }
        
        return TournamentUpdateResult(
            tournament: updated,
            wasCompleted: false,
            winnerUids: nil,
            message: nil
        )
    }
    
    /// WinnerResult contains the winner determination from all counted matches
    struct WinnerResult {
        var winnerUids: [String]?  // nil means tie/draw, or co-op (both win)
        var message: String?       // "Draw — rematch?" or "Team victory!" etc.
        var playerWinTallies: [String: Int]  // For debugging/testing
    }
    
    /// Determine tournament winner from ALL counted matches using per-player win tallies.
    /// Returns the player(s) with the most wins across all games.
    /// - Returns: WinnerResult with winnerUids (nil for tie), optional message, and tallies
    static func determineWinner(
        from rawMatches: [RawMatchData],
        participants: [String]
    ) -> WinnerResult {
        // Build per-player win tallies across ALL counted matches
        var playerWinTallies: [String: Int] = [:]
        
        // Initialize all participants with 0 wins
        for participant in participants {
            playerWinTallies[participant] = 0
        }
        
        // Tally wins from each counted match
        for match in rawMatches {
            switch match.resultType {
            case .win:
                // Winner(s) get a win point
                if let winners = match.winnerUids {
                    for winnerId in winners where playerWinTallies[winnerId] != nil {
                        playerWinTallies[winnerId, default: 0] += 1
                    }
                }
            case .draw:
                // Draw: no one gets a win point (tie in this game, but doesn't affect overall tally)
                break
            case .coopWin:
                // Co-op win: ALL participants get a win point (team victory)
                for participantId in match.participantIds where playerWinTallies[participantId] != nil {
                    playerWinTallies[participantId, default: 0] += 1
                }
            case .coopLoss:
                // Co-op loss: no one gets a win point (team defeat)
                break
            case .progress:
                // Progress doesn't count (shouldn't reach here due to filter)
                break
            }
        }
        
        // Find the highest win count
        let maxWins = playerWinTallies.values.max() ?? 0
        
        // Find all players with the highest win count
        let topPlayers = playerWinTallies.filter { $0.value == maxWins }.map { $0.key }
        
        // Determine winner/tie
        if maxWins == 0 {
            // No wins at all (all draws or co-op losses)
            return WinnerResult(
                winnerUids: nil,
                message: "Draw — rematch?",
                playerWinTallies: playerWinTallies
            )
        } else if topPlayers.count == 1 {
            // Single winner
            return WinnerResult(
                winnerUids: topPlayers,
                message: nil,
                playerWinTallies: playerWinTallies
            )
        } else {
            // Tie between multiple players with equal wins
            return WinnerResult(
                winnerUids: nil,
                message: "Draw — rematch?",
                playerWinTallies: playerWinTallies
            )
        }
    }
    

    // MARK: - Full recompute (single source of truth for Firestore + in-memory paths)
    
    /// Outcome of `recompute`: the new tournament state plus what the caller must persist.
    struct RecomputeOutcome {
        var tournament: Tournament
        /// True when coverage, status, completedAt or this round's history entry differ from the input.
        var changed: Bool
        /// True when the round just completed and the recurrence should spawn the next round.
        var shouldRearm: Bool
        /// True when a completed round reopened (the next-round stub may need cleanup).
        var reverted: Bool
        var winnerUids: [String]?
        var message: String?
    }
    
    /// Derive tournament state purely from the round's matches. IDEMPOTENT and independent of
    /// whether the trigger was a create, edit or delete:
    /// - coverage = games with at least one counted match (progress never counts)
    /// - ongoing + all covered -> completed (+ history entry for this round)
    /// - completed + NOT all covered -> reverted to ongoing (this round's history entry removed)
    /// - completed + all covered -> stays completed; the winner entry is refreshed (an edit may change it)
    /// - upcoming -> coverage only; status is untouched (Start recomputes)
    /// `rawMatches` may include progress results; they are ignored.
    static func recompute(
        tournament: Tournament,
        rawMatches: [RawMatchData],
        now: Date = Date()
    ) -> RecomputeOutcome {
        let counted = rawMatches.filter { $0.resultType != .progress }
        var t = tournament
        let coveredFromMatches = Set(counted.map { $0.gameId })
        t.coveredGameIds = tournament.gameIds.filter { coveredFromMatches.contains($0) }.sorted()
        let allCovered = !t.gameIds.isEmpty && t.gameIds.allSatisfy { t.coveredGameIds.contains($0) }
        let winner = determineWinner(from: counted, participants: t.participantIds)
        var shouldRearm = false
        var reverted = false
        
        switch t.status {
        case .ongoing where allCovered:
            t.status = .completed
            t.completedAt = now
            t.history.removeAll { $0.round == t.round }
            t.history.append(TournamentHistoryEntry(round: t.round, completedAt: now, winnerUids: winner.winnerUids))
            shouldRearm = t.recurrence != .none
        case .completed where !allCovered:
            t.status = .ongoing
            t.completedAt = nil
            t.history.removeAll { $0.round == t.round }
            reverted = true
        case .completed:
            if let idx = t.history.lastIndex(where: { $0.round == t.round }) {
                t.history[idx].winnerUids = winner.winnerUids
            }
        default:
            break
        }
        
        let changed = t.coveredGameIds != tournament.coveredGameIds
            || t.status != tournament.status
            || (t.completedAt == nil) != (tournament.completedAt == nil)
            || t.history != tournament.history
        return RecomputeOutcome(
            tournament: t, changed: changed, shouldRearm: shouldRearm, reverted: reverted,
            winnerUids: t.status == .completed ? winner.winnerUids : nil,
            message: t.status == .completed ? winner.message : nil)
    }
    
    /// True when a next-round stub is safe to delete after its parent round reopened:
    /// still upcoming and untouched.
    static func isUntouchedNextRound(_ next: Tournament) -> Bool {
        next.status == .upcoming && next.coveredGameIds.isEmpty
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
    static func rearmRecurringTournament(_ tournament: Tournament, now: Date = Date()) -> Tournament {
        // Callers guard on recurrence/status; a bad call just yields a fresh next round rather than a crash.
        let next = Tournament(
            id: "\(tournament.id)_r\(tournament.round + 1)",  // Deterministic: retries/concurrent devices write the same doc
            participantIds: tournament.participantIds,
            title: tournament.title,
            gameIds: tournament.gameIds,  // Same games (locked)
            coveredGameIds: [],  // Reset coverage
            status: .upcoming,
            scheduledDate: nextScheduledDate(for: tournament, now: now),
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
    private static func nextScheduledDate(for tournament: Tournament, now: Date = Date()) -> Date? {
        guard let baseDate = tournament.scheduledDate else { return nil }
        
        let component: Calendar.Component
        switch tournament.recurrence {
        case .daily: component = .day
        case .weekly: component = .weekOfYear
        case .monthly: component = .month
        case .none: return nil
        }
        
        // Step from the ORIGINAL date (avoids month-end drift: Jan 31 -> Feb 28 -> Mar 31)
        // until the result is in the future, so a late completion never yields a past date.
        let calendar = Calendar.current
        var steps = 1
        var next = calendar.date(byAdding: component, value: steps, to: baseDate)
        while let candidate = next, candidate <= now, steps < 2000 {
            steps += 1
            next = calendar.date(byAdding: component, value: steps, to: baseDate)
        }
        return next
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
