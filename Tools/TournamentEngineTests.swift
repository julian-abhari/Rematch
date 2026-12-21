#!/usr/bin/swift

//
//  TournamentEngineTests.swift
//  Rematch - Test Harness for TournamentEngine
//
//  Run with: swift Tools/TournamentEngineTests.swift
//

import Foundation

// MARK: - Models (copied from Rematch for standalone testing)

enum GameMode: String { case versus, coop }
enum MatchResultKind: String { case win, draw, coopWin, coopLoss, progress }

struct MatchResult: Equatable {
    var type: MatchResultKind
    var winnerUids: [String]?
    var progressPercent: Int?
    var progressLabel: String?
}

struct TournamentHistoryEntry {
    var round: Int
    var completedAt: Date
    var winnerUids: [String]?
}

struct Tournament {
    var id: String
    var participantIds: [String]
    var title: String
    var gameIds: [String]
    var coveredGameIds: [String]
    var status: String  // "upcoming", "ongoing", "completed"
    var scheduledDate: Date?
    var recurrence: String  // "none", "daily", "weekly", "monthly"
    var reminderTime: (hour: Int, minute: Int)?
    var round: Int
    var history: [TournamentHistoryEntry]
    var startedAt: Date?
    var completedAt: Date?
    var createdBy: String
    var createdAt: Date
}

struct Match {
    var id: String
    var participantIds: [String]
    var participants: [Any]  // Simplified for test harness
    var gameId: String?
    var gameTitle: String?
    var mode: GameMode
    var result: MatchResult
    var description: String?
    var media: [Any]  // Simplified for test harness
    var tournamentId: String?
    var tournamentRound: Int?
    var playedAt: Date
    var createdBy: String
    var createdAt: Date
    var updatedAt: Date
}

struct TournamentUpdateResult {
    var tournament: Tournament
    var wasCompleted: Bool
    var winnerUids: [String]?
    var message: String?
}

// MARK: - TournamentEngine (copied from Rematch)

enum TournamentEngine {
    
    static func isCountedResult(_ result: MatchResult) -> Bool {
        switch result.type {
        case .win, .draw, .coopWin, .coopLoss:
            return true
        case .progress:
            return false
        }
    }
    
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
        
        if !updated.coveredGameIds.contains(gameId) {
            updated.coveredGameIds.append(gameId)
        }
        
        let allGamesCovered = updated.gameIds.allSatisfy { updated.coveredGameIds.contains($0) }
        
        if allGamesCovered && updated.status == "ongoing" {
            updated.status = "completed"
            updated.completedAt = Date()
            wasCompleted = true
            
            switch matchResult.type {
            case .win:
                winnerUids = matchResult.winnerUids
            case .draw:
                message = "Draw — rematch?"
                winnerUids = nil
            case .coopWin:
                winnerUids = nil
                message = "Team victory!"
            case .coopLoss:
                message = "Team defeat — try again?"
            case .progress:
                fatalError("Progress should not reach this code path")
            }
            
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
    
    static func recomputeAfterMatchDeletion(
        tournament: Tournament,
        deletedGameId: String,
        allMatchesForTournamentRound: [Match]
    ) -> Tournament {
        var updated = tournament
        
        let hasOtherCountedMatches = allMatchesForTournamentRound.contains { match in
            match.gameId == deletedGameId &&
            match.tournamentId == tournament.id &&
            match.tournamentRound == tournament.round &&
            isCountedResult(match.result)
        }
        
        if !hasOtherCountedMatches {
            updated.coveredGameIds = updated.coveredGameIds.filter { $0 != deletedGameId }
            
            if updated.status == "completed" && !updated.gameIds.allSatisfy({ updated.coveredGameIds.contains($0) }) {
                updated.status = "ongoing"
                updated.completedAt = nil
                if !updated.history.isEmpty {
                    updated.history.removeLast()
                }
            }
        }
        
        return updated
    }
    
    static func startTournament(_ tournament: Tournament) -> Tournament {
        var updated = tournament
        updated.status = "ongoing"
        updated.startedAt = Date()
        return updated
    }
    
    static func rearmRecurringTournament(_ tournament: Tournament) -> Tournament {
        precondition(tournament.recurrence != "none", "Only recurring tournaments can be re-armed")
        precondition(tournament.status == "completed", "Only completed tournaments can be re-armed")
        
        return Tournament(
            id: UUID().uuidString,
            participantIds: tournament.participantIds,
            title: tournament.title,
            gameIds: tournament.gameIds,
            coveredGameIds: [],
            status: "upcoming",
            scheduledDate: nil,  // Simplified for test harness
            recurrence: tournament.recurrence,
            reminderTime: tournament.reminderTime,
            round: tournament.round + 1,
            history: tournament.history,
            startedAt: nil,
            completedAt: nil,
            createdBy: tournament.createdBy,
            createdAt: Date()
        )
    }
    
    static func isComplete(_ tournament: Tournament) -> Bool {
        tournament.status == "completed" ||
        tournament.gameIds.allSatisfy { tournament.coveredGameIds.contains($0) }
    }
    
    static func completionProgress(_ tournament: Tournament) -> Double {
        guard !tournament.gameIds.isEmpty else { return 1.0 }
        return Double(tournament.coveredGameIds.count) / Double(tournament.gameIds.count)
    }
}

// MARK: - Test Runner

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
        status: "ongoing",
        scheduledDate: nil,
        recurrence: "none",
        reminderTime: nil,
        round: 1,
        history: [],
        startedAt: nil,
        completedAt: nil,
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
        status: "ongoing",
        scheduledDate: nil,
        recurrence: "none",
        reminderTime: nil,
        round: 1,
        history: [],
        startedAt: nil,
        completedAt: nil,
        createdBy: "user1",
        createdAt: Date()
    )
    
    let result = TournamentEngine.applyCountedMatch(
        to: tournament,
        matchResult: MatchResult(type: .win, winnerUids: ["user1"], progressPercent: nil, progressLabel: nil),
        gameId: "game3"
    )
    
    try assertTrue(result.wasCompleted)
    try assertEqual(result.tournament.status, "completed")
    try assertNotNil(result.tournament.completedAt)
}

test("Tournament completion adds history entry") {
    let tournament = Tournament(
        id: "test",
        participantIds: ["user1"],
        title: "Test",
        gameIds: ["game1"],
        coveredGameIds: [],
        status: "ongoing",
        scheduledDate: nil,
        recurrence: "none",
        reminderTime: nil,
        round: 1,
        history: [],
        startedAt: nil,
        completedAt: nil,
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
        status: "ongoing",
        scheduledDate: nil,
        recurrence: "none",
        reminderTime: nil,
        round: 1,
        history: [],
        startedAt: nil,
        completedAt: nil,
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
        status: "upcoming",
        scheduledDate: Date(),
        recurrence: "none",
        reminderTime: nil,
        round: 1,
        history: [],
        startedAt: nil,
        completedAt: nil,
        createdBy: "user1",
        createdAt: Date()
    )
    
    let started = TournamentEngine.startTournament(tournament)
    
    try assertEqual(started.status, "ongoing")
    try assertNotNil(started.startedAt)
}

test("rearmRecurringTournament creates new round") {
    let tournament = Tournament(
        id: "test",
        participantIds: ["user1"],
        title: "Test",
        gameIds: ["game1", "game2"],
        coveredGameIds: ["game1", "game2"],
        status: "completed",
        scheduledDate: nil,
        recurrence: "weekly",
        reminderTime: nil,
        round: 1,
        history: [TournamentHistoryEntry(round: 1, completedAt: Date(), winnerUids: ["user1"])],
        startedAt: nil,
        completedAt: Date(),
        createdBy: "user1",
        createdAt: Date()
    )
    
    let rearmed = TournamentEngine.rearmRecurringTournament(tournament)
    
    try assertEqual(rearmed.round, 2)
    try assertEqual(rearmed.status, "upcoming")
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
        status: "ongoing",
        scheduledDate: nil,
        recurrence: "none",
        reminderTime: nil,
        round: 1,
        history: [],
        startedAt: nil,
        completedAt: nil,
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
        status: "ongoing",
        scheduledDate: nil,
        recurrence: "none",
        reminderTime: nil,
        round: 1,
        history: [],
        startedAt: nil,
        completedAt: nil,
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
        status: "ongoing",
        scheduledDate: nil,
        recurrence: "none",
        reminderTime: nil,
        round: 1,
        history: [],
        startedAt: nil,
        completedAt: nil,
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
        status: "completed",
        scheduledDate: nil,
        recurrence: "none",
        reminderTime: nil,
        round: 1,
        history: [TournamentHistoryEntry(round: 1, completedAt: Date(), winnerUids: ["user1"])],
        startedAt: nil,
        completedAt: Date(),
        createdBy: "user1",
        createdAt: Date()
    )
    
    let matches: [Match] = []  // No other matches
    
    let recomputed = TournamentEngine.recomputeAfterMatchDeletion(
        tournament: tournament,
        deletedGameId: "game2",
        allMatchesForTournamentRound: matches
    )
    
    try assertEqual(recomputed.status, "ongoing")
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
