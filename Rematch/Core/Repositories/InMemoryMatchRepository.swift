//
//  InMemoryMatchRepository.swift
//  Rematch
//
//  In-memory implementation of MatchRepository for previews and tests
//

import Foundation

/// In-memory match repository with realistic seed data
final class InMemoryMatchRepository: MatchRepository {
    private var matches: [String: Match] = [:]
    
    /// Demo-mode hooks so tournaments update when matches change (wired in AppEnvironment).
    var onMatchSaved: ((Match) async -> Void)?
    var onMatchDeleted: ((Match) async -> Void)?
    
    init() {
        seedData()
    }
    
    private func seedData() {
        let user1Id = "user_raptor_001"
        let user2Id = "user_tricera_002"
        
        // Seed match 1: Chess - Rex beats Ptera
        let chessMatch = Match(
            id: "match_chess_001",
            participantIds: [user1Id, user2Id],
            participants: [
                Participant(uid: user1Id, score: 3),
                Participant(uid: user2Id, score: 1)
            ],
            gameId: "chess",
            gameTitle: "Chess",
            mode: .versus,
            result: MatchResult(
                type: .win,
                winnerUids: [user1Id],
                progressPercent: nil,
                progressLabel: nil
            ),
            description: "total extinction",
            media: [],
            tournamentId: "tournament_gamenight_001",
            tournamentRound: 1,
            playedAt: Date().addingTimeInterval(-86400 * 2),
            createdBy: user1Id,
            createdAt: Date().addingTimeInterval(-86400 * 2),
            updatedAt: Date().addingTimeInterval(-86400 * 2)
        )
        
        // Seed: the match that completed the "Quick Matches" tournament (You beat Bob at Chess)
        let quickMatch = Match(
            id: "match_quick_chess_001",
            participantIds: [user1Id, user2Id],
            participants: [Participant(uid: user1Id, score: nil), Participant(uid: user2Id, score: nil)],
            gameId: "chess",
            gameTitle: "Chess",
            mode: .versus,
            result: MatchResult(type: .win, winnerUids: [user1Id], progressPercent: nil, progressLabel: nil),
            description: nil,
            media: [],
            tournamentId: "tournament_quick_001",
            tournamentRound: 1,
            playedAt: Date().addingTimeInterval(-86400 * 10),
            createdBy: user1Id,
            createdAt: Date().addingTimeInterval(-86400 * 10),
            updatedAt: Date().addingTimeInterval(-86400 * 10)
        )
        matches[quickMatch.id] = quickMatch

        // Seed match 2: Mario Kart - Ptera beats Rex
        let marioMatch = Match(
            id: "match_mariokart_001",
            participantIds: [user1Id, user2Id],
            participants: [
                Participant(uid: user1Id, score: 4),
                Participant(uid: user2Id, score: 8)
            ],
            gameId: "mario-kart",
            gameTitle: "Mario Kart 8 Deluxe",
            mode: .versus,
            result: MatchResult(
                type: .win,
                winnerUids: [user2Id],
                progressPercent: nil,
                progressLabel: nil
            ),
            description: "blue shell justice",
            media: [],
            tournamentId: "tournament_gamenight_001",
            tournamentRound: 1,
            playedAt: Date().addingTimeInterval(-86400 * 5),
            createdBy: user2Id,
            createdAt: Date().addingTimeInterval(-86400 * 5),
            updatedAt: Date().addingTimeInterval(-86400 * 5)
        )
        
        // Seed match 3: Catan - Rex beats Ptera
        let catanMatch = Match(
            id: "match_catan_001",
            participantIds: [user1Id, user2Id],
            participants: [
                Participant(uid: user1Id, score: 10),
                Participant(uid: user2Id, score: 7)
            ],
            gameId: "catan",
            gameTitle: "Catan",
            mode: .versus,
            result: MatchResult(
                type: .win,
                winnerUids: [user1Id],
                progressPercent: nil,
                progressLabel: nil
            ),
            description: "robber on 6 forever",
            media: [],
            playedAt: Date().addingTimeInterval(-86400 * 7),
            createdBy: user1Id,
            createdAt: Date().addingTimeInterval(-86400 * 7),
            updatedAt: Date().addingTimeInterval(-86400 * 7)
        )
        
        // Seed match 4: friends' game (Bob vs Charlie) for the Home feed
        let feedMatch = Match(
            id: "match_feed_001",
            participantIds: [user2Id, "user_trex_003"],
            participants: [
                Participant(uid: user2Id, score: 2),
                Participant(uid: "user_trex_003", score: 5)
            ],
            gameId: "chess",
            gameTitle: "Chess",
            mode: .versus,
            result: MatchResult(type: .win, winnerUids: ["user_trex_003"], progressPercent: nil, progressLabel: nil),
            description: nil,
            media: [],
            playedAt: Date().addingTimeInterval(-3600 * 5),
            createdBy: user2Id,
            createdAt: Date().addingTimeInterval(-3600 * 5),
            updatedAt: Date().addingTimeInterval(-3600 * 5)
        )
        matches[feedMatch.id] = feedMatch
        matches[chessMatch.id] = chessMatch
        matches[marioMatch.id] = marioMatch
        matches[catanMatch.id] = catanMatch
    }
    
    @discardableResult
    func createMatch(_ match: Match) async throws -> String {
        // Generate auto ID if empty (matching Firestore behavior)
        var stored = match
        if stored.id.isEmpty { stored.id = "match_\(UUID().uuidString)" }
        matches[stored.id] = stored
        await onMatchSaved?(stored)
        return stored.id
    }
    
    func getMatch(id: String) async throws -> Match? {
        matches[id]
    }
    
    func updateMatch(_ match: Match) async throws {
        matches[match.id] = match
        await onMatchSaved?(match)
    }
    
    func deleteMatch(id: String) async throws {
        if let removed = matches.removeValue(forKey: id) {
            await onMatchDeleted?(removed)
        }
    }
    
    func getMatches(for uid: String) async throws -> [Match] {
        matches.values
            .filter { $0.participantIds.contains(uid) }
            .sorted { $0.playedAt > $1.playedAt }
    }
    
    func getMatches(for uid: String, gameId: String) async throws -> [Match] {
        matches.values
            .filter { $0.participantIds.contains(uid) && $0.gameId == gameId }
            .sorted { $0.playedAt > $1.playedAt }
    }
    
    func getMatches(for uid: String, with friendUid: String) async throws -> [Match] {
        matches.values
            .filter { $0.participantIds.contains(uid) && $0.participantIds.contains(friendUid) }
            .sorted { $0.playedAt > $1.playedAt }
    }
    
    func getMatches(forTournamentId tournamentId: String, round: Int) async throws -> [Match] {
        matches.values
            .filter { $0.tournamentId == tournamentId && $0.tournamentRound == round }
            .sorted { $0.playedAt > $1.playedAt }
    }
    
    func getFriendsFeed(for uid: String, limit: Int) async throws -> [Match] {
        Array(matches.values
            .filter { !$0.participantIds.contains(uid) }
            .sorted { $0.playedAt > $1.playedAt }
            .prefix(limit))
    }
    
    func observeMatches(for uid: String) -> AsyncStream<[Match]> {
        AsyncStream { continuation in
            Task {
                if let matches = try? await self.getMatches(for: uid) {
                    continuation.yield(matches)
                }
                continuation.finish()
            }
        }
    }
    
    func observeFriendsFeed(for uid: String) -> AsyncStream<[Match]> {
        AsyncStream { continuation in
            Task {
                if let feed = try? await self.getFriendsFeed(for: uid, limit: 30) {
                    continuation.yield(feed)
                }
                continuation.finish()
            }
        }
    }
}
