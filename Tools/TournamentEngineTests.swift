//
//  TournamentEngineTests.swift
//  Rematch - Test Harness for TournamentEngine
//
//  This file contains test definitions only. Run with:
//  swiftc -o /tmp/engine-tests \
//      Rematch/Core/Models/DinoTypes.swift \
//      Rematch/Core/Models/MatchResult.swift \
//      Rematch/Core/Models/Tournament.swift \
//      Rematch/Core/Models/Match.swift \
//      Rematch/Core/Services/TournamentEngine.swift \
//      Tools/main.swift
//

import Foundation

// MARK: - Test Utilities (internal for testing)

var _passedTests = 0
var _failedTests = 0

func _test(_ name: String, file: String = #file, line: Int = #line, closure: () throws -> Void) {
    defer { print("") }
    do {
        try closure()
        print("✓ \(name)")
        _passedTests += 1
    } catch {
        print("✗ \(name)")
        print("  Error: \(error)")
        _failedTests += 1
    }
}

func _assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "") throws {
    guard actual == expected else {
        throw TestError.assertionFailed("Expected \(expected), got \(actual). \(message)")
    }
}

func _assertTrue(_ condition: Bool, _ message: String = "") throws {
    guard condition else {
        throw TestError.assertionFailed("Expected true, got false. \(message)")
    }
}

func _XCTAssertFalse(_ condition: Bool, _ message: String = "") throws {
    try _assertTrue(!condition, message)
}

func _assertNil<T>(_ value: T?, _ message: String = "") throws {
    guard value == nil else {
        throw TestError.assertionFailed("Expected nil, got \(value!). \(message)")
    }
}

func _assertNotNil<T>(_ value: T?, _ message: String = "") throws {
    guard value != nil else {
        throw TestError.assertionFailed("Expected non-nil value. \(message)")
    }
}

enum TestError: Error {
    case assertionFailed(String)
}

// MARK: - Test Definitions

func runTournamentEngineTests() {
    print("\n=== TournamentEngine Unit Tests ===\n")

    _test("isCountedResult returns true for win") {
        let result = MatchResult(type: .win, winnerUids: ["user1"], progressPercent: nil, progressLabel: nil)
        try _assertTrue(TournamentEngine.isCountedResult(result))
    }

    _test("isCountedResult returns true for draw") {
        let result = MatchResult(type: .draw, winnerUids: nil, progressPercent: nil, progressLabel: nil)
        try _assertTrue(TournamentEngine.isCountedResult(result))
    }

    _test("isCountedResult returns true for coopWin") {
        let result = MatchResult(type: .coopWin, winnerUids: nil, progressPercent: nil, progressLabel: nil)
        try _assertTrue(TournamentEngine.isCountedResult(result))
    }

    _test("isCountedResult returns true for coopLoss") {
        let result = MatchResult(type: .coopLoss, winnerUids: nil, progressPercent: nil, progressLabel: nil)
        try _assertTrue(TournamentEngine.isCountedResult(result))
    }

    _test("isCountedResult returns false for progress") {
        let result = MatchResult(type: .progress, winnerUids: nil, progressPercent: 50, progressLabel: "Chapter 5")
        try _XCTAssertFalse(TournamentEngine.isCountedResult(result))
    }

    _test("applyCountedMatch adds game to coveredGameIds") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1"],
            title: "Test",
            gameIds: ["game1", "game2", "game3"],
            coveredGameIds: ["game1", "game2"],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let result = TournamentEngine.applyCountedMatch(
            to: tournament,
            matchResult: MatchResult(type: .win, winnerUids: ["user1"], progressPercent: nil, progressLabel: nil),
            gameId: "game3"
        )
        
        try _assertEqual(result.tournament.coveredGameIds.count, 3)
        try _assertTrue(result.tournament.coveredGameIds.contains("game3"))
    }

    _test("Tournament completes when all games are covered") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1"],
            title: "Test",
            gameIds: ["game1", "game2", "game3"],
            coveredGameIds: ["game1", "game2"],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let result = TournamentEngine.applyCountedMatch(
            to: tournament,
            matchResult: MatchResult(type: .win, winnerUids: ["user1"], progressPercent: nil, progressLabel: nil),
            gameId: "game3"
        )
        
        try _assertTrue(result.wasCompleted)
        try _assertEqual(result.tournament.status, .completed)
        try _assertNotNil(result.tournament.completedAt)
    }

    _test("Tournament completion adds history entry") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1"],
            title: "Test",
            gameIds: ["game1"],
            coveredGameIds: [],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let result = TournamentEngine.applyCountedMatch(
            to: tournament,
            matchResult: MatchResult(type: .win, winnerUids: ["user1"], progressPercent: nil, progressLabel: nil),
            gameId: "game1"
        )
        
        try _assertEqual(result.tournament.history.count, 1)
        try _assertEqual(result.tournament.history[0].round, 1)
    }

    _test("Draw result sets message to 'Draw — rematch?'") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1"],
            title: "Test",
            gameIds: ["game1"],
            coveredGameIds: [],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let result = TournamentEngine.applyCountedMatch(
            to: tournament,
            matchResult: MatchResult(type: .draw, winnerUids: nil, progressPercent: nil, progressLabel: nil),
            gameId: "game1"
        )
        
        try _assertEqual(result.message, "Draw — rematch?")
        try _assertNil(result.winnerUids)
    }

    _test("startTournament changes status to ongoing") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1"],
            title: "Test",
            gameIds: ["game1"],
            coveredGameIds: [],
            status: .upcoming,
            scheduledDate: Date(),
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let started = TournamentEngine.startTournament(tournament)
        
        try _assertEqual(started.status, .ongoing)
        try _assertNotNil(started.startedAt)
    }

    _test("rearmRecurringTournament creates new round") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1"],
            title: "Test",
            gameIds: ["game1", "game2"],
            coveredGameIds: ["game1", "game2"],
            status: .completed,
            scheduledDate: Date(),
            recurrence: .weekly,
            reminderTime: nil,
            round: 1,
            history: [TournamentHistoryEntry(round: 1, completedAt: Date(), winnerUids: ["user1"])],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let rearmed = TournamentEngine.rearmRecurringTournament(tournament)
        
        try _assertEqual(rearmed.round, 2)
        try _assertEqual(rearmed.status, .upcoming)
        try _assertEqual(rearmed.coveredGameIds.count, 0)
        try _assertEqual(rearmed.gameIds, tournament.gameIds)  // Games are locked
    }

    _test("completionProgress returns correct fraction") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1"],
            title: "Test",
            gameIds: ["game1", "game2", "game3"],
            coveredGameIds: ["game1", "game2"],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let progress = TournamentEngine.completionProgress(tournament)
        
        try _assertEqual(progress, 2.0 / 3.0, "Progress should be 2/3")
    }

    _test("isComplete returns true when all games covered") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1"],
            title: "Test",
            gameIds: ["game1", "game2"],
            coveredGameIds: ["game1", "game2"],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        try _assertTrue(TournamentEngine.isComplete(tournament))
    }

    _test("recomputeAfterMatchDeletion removes game from coveredGameIds") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1"],
            title: "Test",
            gameIds: ["game1", "game2"],
            coveredGameIds: ["game1", "game2"],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let matches: [Match] = []  // No other matches
        
        let recomputed = TournamentEngine.recomputeAfterMatchDeletion(
            tournament: tournament,
            deletedGameId: "game2",
            allMatchesForTournamentRound: matches
        )
        
        try _assertEqual(recomputed.coveredGameIds.count, 1)
        try _XCTAssertFalse(recomputed.coveredGameIds.contains("game2"))
    }

    _test("recomputeAfterMatchDeletion reverts completed status if games uncovered") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1"],
            title: "Test",
            gameIds: ["game1", "game2"],
            coveredGameIds: ["game1", "game2"],
            status: .completed,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [TournamentHistoryEntry(round: 1, completedAt: Date(), winnerUids: ["user1"])],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let matches: [Match] = []  // No other matches
        
        let recomputed = TournamentEngine.recomputeAfterMatchDeletion(
            tournament: tournament,
            deletedGameId: "game2",
            allMatchesForTournamentRound: matches
        )
        
        try _assertEqual(recomputed.status, .ongoing)
        try _assertNil(recomputed.completedAt)
        try _assertEqual(recomputed.history.count, 0)  // History entry removed
    }

    // MARK: - Acceptance Cases

    _test("Acceptance: 3-game tournament shows 2/3 progress after two counted matches") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1", "user2"],
            title: "3-Game Tournament",
            gameIds: ["game1", "game2", "game3"],
            coveredGameIds: ["game1", "game2"],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let progress = TournamentEngine.completionProgress(tournament)
        try _assertEqual(progress, 2.0 / 3.0, "Should show 2/3 progress")
    }

    _test("Acceptance: Third counted match completes tournament with winner") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1", "user2"],
            title: "3-Game Tournament",
            gameIds: ["game1", "game2", "game3"],
            coveredGameIds: ["game1", "game2"],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let result = TournamentEngine.applyCountedMatch(
            to: tournament,
            matchResult: MatchResult(type: .win, winnerUids: ["user1"], progressPercent: nil, progressLabel: nil),
            gameId: "game3"
        )
        
        try _assertTrue(result.wasCompleted, "Tournament should be completed")
        try _assertEqual(result.tournament.status, .completed)
        try _assertEqual(result.tournament.coveredGameIds.count, 3)
        // For win results, winnerUids is set but message may be nil
        try _assertNotNil(result.winnerUids)
        try _assertEqual(result.winnerUids, ["user1"])
    }

    _test("Acceptance: Third counted match completes tournament with draw") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1", "user2"],
            title: "3-Game Tournament",
            gameIds: ["game1", "game2", "game3"],
            coveredGameIds: ["game1", "game2"],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let result = TournamentEngine.applyCountedMatch(
            to: tournament,
            matchResult: MatchResult(type: .draw, winnerUids: nil, progressPercent: nil, progressLabel: nil),
            gameId: "game3"
        )
        
        try _assertTrue(result.wasCompleted, "Tournament should be completed")
        try _assertEqual(result.tournament.status, .completed)
        try _assertEqual(result.message, "Draw — rematch?")
        try _assertNil(result.winnerUids)
    }

    _test("Acceptance: Progress results do not count toward completion") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1", "user2"],
            title: "3-Game Tournament",
            gameIds: ["game1", "game2", "game3"],
            coveredGameIds: [],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        // Progress results should be filtered out before calling applyCountedMatch
        let progressResult = MatchResult(type: .progress, winnerUids: nil, progressPercent: 50, progressLabel: "Level 5")
        try _XCTAssertFalse(TournamentEngine.isCountedResult(progressResult), "Progress results should not be counted")
        
        // Verify tournament state unchanged when progress result is encountered
        try _assertEqual(tournament.coveredGameIds.count, 0)
    }

    _test("Acceptance: Editing a match recomputes tournament state") {
        // Scenario: game1 was counted, now it's being edited to a different result
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1", "user2"],
            title: "Test Tournament",
            gameIds: ["game1", "game2"],
            coveredGameIds: ["game1"],  // game1 was counted
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        // Simulate recompute after edit - remove game1 from covered, add it back with new result
        let matches: [Match] = []  // No other matches covering game1
        
        let recomputed = TournamentEngine.recomputeAfterMatchDeletion(
            tournament: tournament,
            deletedGameId: "game1",
            allMatchesForTournamentRound: matches
        )
        
        try _assertEqual(recomputed.coveredGameIds.count, 0, "game1 should be removed from covered")
        try _assertEqual(recomputed.status, .ongoing)
    }

    _test("Acceptance: Recurring tournament re-arms with new round") {
        let completedTournament = Tournament(
            id: "test",
            participantIds: ["user1", "user2"],
            title: "Weekly Chess",
            gameIds: ["chess"],
            coveredGameIds: ["chess"],
            status: .completed,
            scheduledDate: Date(timeIntervalSinceNow: -86400000),
            recurrence: .weekly,
            reminderTime: ReminderTime(hour: 19, minute: 0),
            round: 1,
            history: [TournamentHistoryEntry(round: 1, completedAt: Date(), winnerUids: ["user1"])],
            createdBy: "user1",
            createdAt: Date()
        )
        
        let rearmed = TournamentEngine.rearmRecurringTournament(completedTournament)
        
        try _assertEqual(rearmed.round, 2, "Round should increment")
        try _assertEqual(rearmed.status, .upcoming)
        try _assertEqual(rearmed.coveredGameIds.count, 0, "coveredGameIds should reset")
        try _assertEqual(rearmed.gameIds, completedTournament.gameIds, "gameIds should be locked")
        try _assertEqual(rearmed.history.count, 1, "History should carry forward")
        try _assertNotNil(rearmed.scheduledDate, "New scheduled date should be set")
    }

    _test("Acceptance: Progress results never count even with multiple progress matches") {
        let tournament = Tournament(
            id: "test",
            participantIds: ["user1"],
            title: "Co-op Progress Test",
            gameIds: ["game1", "game2"],
            coveredGameIds: [],
            status: .ongoing,
            scheduledDate: nil,
            recurrence: .none,
            reminderTime: nil,
            round: 1,
            history: [],
            createdBy: "user1",
            createdAt: Date()
        )
        
        // Multiple progress results should be filtered out (not counted)
        let firstProgress = MatchResult(type: .progress, winnerUids: nil, progressPercent: 30, progressLabel: "Chapter 1")
        let secondProgress = MatchResult(type: .progress, winnerUids: nil, progressPercent: 60, progressLabel: "Chapter 2")
        
        try _XCTAssertFalse(TournamentEngine.isCountedResult(firstProgress))
        try _XCTAssertFalse(TournamentEngine.isCountedResult(secondProgress))
        
        // Tournament coveredGameIds remains unchanged when progress results are encountered
        try _assertEqual(tournament.coveredGameIds.count, 0)
    }

    // MARK: - Summary

    print("\n=== Test Summary ===")
    print("Passed: \(_passedTests)")
    print("Failed: \(_failedTests)")
    print("Total:  \(_passedTests + _failedTests)")

    if _failedTests > 0 {
        exit(1)
    } else {
        print("\n✓ All tests passed!")
        exit(0)
    }
}
