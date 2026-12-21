#!/usr/bin/swift

//
//  TournamentEngineTests.swift
//  Rematch - Test Harness for TournamentEngine
//
//  Run with: swift Tools/TournamentEngineTests.swift
//  This tests the REAL TournamentEngine from Rematch/Core/Services
//

import Foundation

// MARK: - Test Utilities

var passedTests = 0
var failedTests = 0

func test(_ name: String, file: String = #file, line: Int = #line, closure: () throws -> Void) {
    defer { print("") }
    do {
        try closure()
        print("✓ \(name)")
        passedTests += 1
    } catch {
        print("✗ \(name)")
        print("  Error: \(error)")
        failedTests += 1
    }
}

func assertEqual<T: Equatable>(_ actual: T, _ expected: T, _ message: String = "") throws {
    guard actual == expected else {
        throw TestError.assertionFailed("Expected \(expected), got \(actual). \(message)")
    }
}

func assertTrue(_ condition: Bool, _ message: String = "") throws {
    guard condition else {
        throw TestError.assertionFailed("Expected true, got false. \(message)")
    }
}

func XCTAssertFalse(_ condition: Bool, _ message: String = "") throws {
    try assertTrue(!condition, message)
}

func assertNil<T>(_ value: T?, _ message: String = "") throws {
    guard value == nil else {
        throw TestError.assertionFailed("Expected nil, got \(value!). \(message)")
    }
}

func assertNotNil<T>(_ value: T?, _ message: String = "") throws {
    guard value != nil else {
        throw TestError.assertionFailed("Expected non-nil value. \(message)")
    }
}

enum TestError: Error {
    case assertionFailed(String)
}

// MARK: - Tests

print("\n=== TournamentEngine Unit Tests ===\n")

test("isCountedResult returns true for win") {
    let result = MatchResult(type: .win, winnerUids: ["user1"], progressPercent: nil, progressLabel: nil)
    try assertTrue(TournamentEngine.isCountedResult(result))
}

test("isCountedResult returns true for draw") {
    let result = MatchResult(type: .draw, winnerUids: nil, progressPercent: nil, progressLabel: nil)
    try assertTrue(TournamentEngine.isCountedResult(result))
}

test("isCountedResult returns true for coopWin") {
    let result = MatchResult(type: .coopWin, winnerUids: nil, progressPercent: nil, progressLabel: nil)
    try assertTrue(TournamentEngine.isCountedResult(result))
}

test("isCountedResult returns true for coopLoss") {
    let result = MatchResult(type: .coopLoss, winnerUids: nil, progressPercent: nil, progressLabel: nil)
    try assertTrue(TournamentEngine.isCountedResult(result))
}

test("isCountedResult returns false for progress") {
    let result = MatchResult(type: .progress, winnerUids: nil, progressPercent: 50, progressLabel: "Chapter 5")
    try XCTAssertFalse(TournamentEngine.isCountedResult(result))
}

test("applyCountedMatch adds game to coveredGameIds") {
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
    
    try assertEqual(result.tournament.coveredGameIds.count, 3)
    try assertTrue(result.tournament.coveredGameIds.contains("game3"))
}

test("Tournament completes when all games are covered") {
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
    
    try assertTrue(result.wasCompleted)
    try assertEqual(result.tournament.status, .completed)
    try assertNotNil(result.tournament.completedAt)
}

test("Tournament completion adds history entry") {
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
    
    try assertEqual(result.tournament.history.count, 1)
    try assertEqual(result.tournament.history[0].round, 1)
}

test("Draw result sets message to 'Draw — rematch?'") {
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
    
    try assertEqual(result.message, "Draw — rematch?")
    try assertNil(result.winnerUids)
}

test("startTournament changes status to ongoing") {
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
    
    try assertEqual(started.status, .ongoing)
    try assertNotNil(started.startedAt)
}

test("rearmRecurringTournament creates new round") {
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
    
    try assertEqual(rearmed.round, 2)
    try assertEqual(rearmed.status, .upcoming)
    try assertEqual(rearmed.coveredGameIds.count, 0)
    try assertEqual(rearmed.gameIds, tournament.gameIds)  // Games are locked
}

test("completionProgress returns correct fraction") {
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
    
    try assertEqual(progress, 2.0 / 3.0, "Progress should be 2/3")
}

test("isComplete returns true when all games covered") {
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
    
    try assertTrue(TournamentEngine.isComplete(tournament))
}

test("recomputeAfterMatchDeletion removes game from coveredGameIds") {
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
    
    try assertEqual(recomputed.coveredGameIds.count, 1)
    try XCTAssertFalse(recomputed.coveredGameIds.contains("game2"))
}

test("recomputeAfterMatchDeletion reverts completed status if games uncovered") {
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
    
    try assertEqual(recomputed.status, .ongoing)
    try assertNil(recomputed.completedAt)
    try assertEqual(recomputed.history.count, 0)  // History entry removed
}

// MARK: - Summary

print("\n=== Test Summary ===")
print("Passed: \(passedTests)")
print("Failed: \(failedTests)")
print("Total:  \(passedTests + failedTests)")

if failedTests > 0 {
    exit(1)
} else {
    print("\n✓ All tests passed!")
    exit(0)
}
