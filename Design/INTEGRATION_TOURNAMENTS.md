# Tournament Integration Guide for Agent 1 (Matches)

This document explains how to integrate tournament completion logic when saving/deleting matches.

## Overview

When a match is saved that belongs to a tournament, the tournament's `coveredGameIds` must be updated. If all games are covered, the tournament completes and may trigger a recurring re-arm.

## Key Components

### TournamentEngine (Pure Logic)

Located at `Rematch/Core/Services/TournamentEngine.swift`

This is a pure, unit-testable module that handles tournament state transitions:

```swift
// Check if a match result counts toward tournament completion
TournamentEngine.isCountedResult(_ result: MatchResult) -> Bool

// Apply a counted match to a tournament
TournamentEngine.applyCountedMatch(
    to: Tournament,
    matchResult: MatchResult,
    gameId: String
) -> TournamentUpdateResult

// Recompute after match deletion
TournamentEngine.recomputeAfterMatchDeletion(
    tournament: Tournament,
    deletedGameId: String,
    allMatchesForTournamentRound: [Match]
) -> Tournament

// Start a tournament
TournamentEngine.startTournament(_ Tournament) -> Tournament

// Re-arm recurring tournament after completion
TournamentEngine.rearmRecurringTournament(_ Tournament) -> Tournament
```

### FirestoreTournamentRepository

Located at `Rematch/Core/Repositories/FirestoreTournamentRepository.swift`

Provides the `applyMatchChange` method that wraps match + tournament updates in a single Firestore transaction.

## How Agent 1 Should Call It

### When Saving a Match

In `FirestoreMatchRepository.saveMatch(_:)`, wrap the match write with tournament update:

```swift
import FirebaseCore
import FirebaseFirestore

// In FirestoreMatchRepository:
func saveMatch(_ match: Match) async throws {
    var savedMatch: Match? = nil
    
    try await Firestore.firestore().runTransaction { transaction, errorPointer in
        // 1. Write the match document
        let matchRef = Firestore.firestore().collection("matches").document(match.id)
        let matchData = try self.encodeMatch(match)  // Your existing encoding
        transaction.setData(matchData, forDocument: matchRef)
        
        savedMatch = match  // Capture for return
        
        // 2. If match belongs to a tournament, update it in the same transaction
        guard let tournamentId = match.tournamentId,
              TournamentEngine.isCountedResult(match.result),
              let gameId = match.gameId else { return }
        
        let tournamentRef = Firestore.firestore().collection("tournaments").document(tournamentId)
        let tournamentDoc = try transaction.getDocument(tournamentRef)
        
        guard var tournament = try? self.decodeTournament(tournamentDoc.data()!) else { return }
        
        let result = TournamentEngine.applyCountedMatch(
            to: tournament,
            matchResult: match.result,
            gameId: gameId
        )
        
        // Only update if something changed
        if result.tournament.coveredGameIds != tournament.coveredGameIds ||
           result.tournament.status != tournament.status {
            transaction.setData(result.tournament.toFirestore(), forDocument: tournamentRef)
            
            // Handle recurring re-arm if completed
            if result.wasCompleted && tournament.recurrence != .none {
                let nextRound = TournamentEngine.rearmRecurringTournament(result.tournament)
                try transaction.setData(nextRound.toFirestore(), forDocument: Firestore.firestore().collection("tournaments").document(nextRound.id))
            }
        }
    }
    
    guard let saved = savedMatch else { throw MatchError.saveFailed }
    // Return or broadcast the saved match
}
```

### When Deleting a Match

In `FirestoreMatchRepository.deleteMatch(id:)`, recompute tournament coverage:

```swift
func deleteMatch(id: String) async throws {
    // First, fetch the match to get its tournament info
    guard let match = try await getMatch(id: id) else { throw MatchError.notFound }
    
    // Delete the match document
    try await Firestore.firestore().collection("matches").document(id).delete()
    
    // If match belonged to a tournament, recompute coverage
    if let tournamentId = match.tournamentId, let gameId = match.gameId {
        try await recomputeTournamentCoverage(tournamentId: tournamentId, removedGameId: gameId)
    }
}

private func recomputeTournamentCoverage(tournamentId: String, removedGameId: String) async throws {
    guard let tournament = try await getTournament(id: tournamentId) else { return }
    
    // Get all counted matches for this round (excluding the deleted one)
    let remainingMatches = try await getMatches(forTournamentId: tournamentId, round: tournament.round)
        .filter { TournamentEngine.isCountedResult($0.result) }
    
    // Recompute covered games
    var updated = tournament
    let coveredFromMatches = Set(remainingMatches.compactMap { $0.gameId })
    updated.coveredGameIds = tournament.gameIds.filter { coveredFromMatches.contains($0) }
    
    // If tournament was completed but now has uncovered games, revert
    if updated.status == .completed && !updated.gameIds.allSatisfy({ updated.coveredGameIds.contains($0) }) {
        updated.status = .ongoing
        updated.completedAt = nil
        if !updated.history.isEmpty {
            updated.history.removeLast()
        }
    }
    
    try await updateTournament(updated)
}
```

## Protocol Changes (Minimal)

The `TournamentRepository` protocol remains unchanged. Agent 1 only needs to call the methods above directly on `FirestoreTournamentRepository`.

If you need to expose this through the protocol, add:

```swift
// In TournamentRepository protocol:
func applyMatchChange<MatchResult>(
    match: Match,
    in matchWrite: @escaping (Firestore.WriteBatch) -> MatchResult
) async throws -> (matchResult: MatchResult, updatedTournament: Tournament?)

func recomputeTournamentCoverage(tournamentId: String, removedGameId: String) async throws
```

## Testing

### Unit Tests (Swift)

Test `TournamentEngine` directly without Firebase:

```swift
func testTournamentCompletesOnLastGame() {
    let tournament = Tournament(
        id: "test",
        participantIds: ["user1"],
        title: "Test",
        gameIds: ["game1", "game2", "game3"],
        coveredGameIds: ["game1", "game2"],  // 2/3 complete
        status: .ongoing,
        createdBy: "user1",
        createdAt: Date()
    )
    
    let result = TournamentEngine.applyCountedMatch(
        to: tournament,
        matchResult: MatchResult(type: .win, winnerUids: ["user1"], progressPercent: nil, progressLabel: nil),
        gameId: "game3"
    )
    
    XCTAssertEqual(result.tournament.coveredGameIds.count, 3)
    XCTAssertEqual(result.tournament.status, .completed)
    XCTAssertTrue(result.wasCompleted)
}

func testProgressDoesNotCount() {
    let tournament = Tournament(
        id: "test",
        participantIds: ["user1"],
        title: "Test",
        gameIds: ["game1"],
        coveredGameIds: [],
        status: .ongoing,
        createdBy: "user1",
        createdAt: Date()
    )
    
    // Progress result should NOT count
    XCTAssertFalse(TournamentEngine.isCountedResult(MatchResult(type: .progress, winnerUids: nil, progressPercent: 50, progressLabel: nil)))
}
```

### Integration Tests (Firebase Emulator)

Test the full transaction flow in the emulator:

1. Create a tournament with 3 games
2. Save match for game 1 → verify coveredGameIds = ["game1"]
3. Save match for game 2 → verify coveredGameIds = ["game1", "game2"]
4. Save match for game 3 → verify status = .completed, history entry added
5. Delete match for game 3 → verify status = .ongoing, coveredGameIds = ["game1", "game2"]

## Notes

- **Progress results do NOT count** toward tournament completion (only win/draw/coopWin/coopLoss)
- **Tournament games are locked** once started (v1) - no adding/removing games
- **Recurring tournaments** re-arm automatically after completion (new round with same games)
- All updates happen in a **single Firestore transaction** to ensure consistency
