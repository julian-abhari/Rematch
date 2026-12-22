//
//  InMemoryTournamentRepository.swift
//  Rematch
//
//  In-memory implementation of TournamentRepository for previews and tests
//

import Foundation

/// In-memory tournament repository with realistic seed data
final class InMemoryTournamentRepository: TournamentRepository {
    private var tournaments: [String: Tournament] = [:]
    /// Counted matches per tournament (matchId -> data), used for idempotent recompute.
    private var counted: [String: [String: TournamentEngine.RawMatchData]] = [:]
    private var observers: [String: [UUID: AsyncStream<Tournament>.Continuation]] = [:]
    
    init() {
        seedData()
    }
    
    private func seedData() {
        let user1Id = "user_raptor_001"
        let user2Id = "user_tricera_002"
        
        // Seed tournament: Game Night (ongoing)
        let gameNight = Tournament(
            id: "tournament_gamenight_001",
            participantIds: [user1Id, user2Id],
            title: "Game Night",
            gameIds: ["chess", "mario-kart", "catan"],
            coveredGameIds: ["chess", "mario-kart"], // 2/3 complete
            status: .ongoing,
            scheduledDate: Date().addingTimeInterval(86400 * 7),
            recurrence: .weekly,
            reminderTime: ReminderTime(hour: 19, minute: 0),
            round: 1,
            history: [],
            createdBy: user1Id,
            createdAt: Date().addingTimeInterval(-86400 * 14)
        )
        
        // Seed tournament: Quick Matches (completed)
        let quickMatches = Tournament(
            id: "tournament_quick_001",
            participantIds: [user1Id, user2Id],
            title: "Quick Matches",
            gameIds: ["chess"],
            coveredGameIds: ["chess"], // Complete
            status: .completed,
            recurrence: .none,
            round: 1,
            history: [
                TournamentHistoryEntry(
                    round: 1,
                    completedAt: Date().addingTimeInterval(-86400 * 10),
                    winnerUids: [user1Id]
                )
            ],
            createdBy: user1Id,
            createdAt: Date().addingTimeInterval(-86400 * 20)
        )
        
        tournaments[gameNight.id] = gameNight
        tournaments[quickMatches.id] = quickMatches
        counted[gameNight.id] = [
            "match_chess_001": .init(gameId: "chess", resultType: .win, winnerUids: [user1Id], participantIds: [user1Id, user2Id]),
            "match_mariokart_001": .init(gameId: "mario-kart", resultType: .win, winnerUids: [user2Id], participantIds: [user1Id, user2Id])
        ]
    }
    
    private func store(_ tournament: Tournament) {
        tournaments[tournament.id] = tournament
        observers[tournament.id]?.values.forEach { $0.yield(tournament) }
    }
    
    func createTournament(_ tournament: Tournament) async throws {
        store(tournament)
    }
    
    func getTournament(id: String) async throws -> Tournament? {
        tournaments[id]
    }
    
    func updateTournament(_ tournament: Tournament) async throws {
        store(tournament)
    }
    
    func getTournaments(for uid: String) async throws -> [Tournament] {
        tournaments.values
            .filter { $0.participantIds.contains(uid) }
            .sorted { $0.createdAt > $1.createdAt }
    }
    
    func getTournaments(for uid: String, status: TournamentStatus) async throws -> [Tournament] {
        tournaments.values
            .filter { $0.participantIds.contains(uid) && $0.status == status }
            .sorted { $0.createdAt > $1.createdAt }
    }
    
    func startTournament(id: String) async throws {
        guard var tournament = tournaments[id] else { return }
        tournament.status = .ongoing
        tournament.startedAt = Date()
        store(tournament)
    }
    
    func completeTournament(id: String, winnerUids: [String]?) async throws {
        guard var tournament = tournaments[id] else { return }
        
        let historyEntry = TournamentHistoryEntry(
            round: tournament.round,
            completedAt: Date(),
            winnerUids: winnerUids
        )
        
        tournament.status = .completed
        tournament.completedAt = Date()
        tournament.history.append(historyEntry)
        
        store(tournament)
    }
    
    func onMatchSaved(_ match: Match) async throws {
        guard let tid = match.tournamentId, let t = tournaments[tid],
              match.tournamentRound == t.round, t.status == .ongoing,
              let gameId = match.gameId, t.gameIds.contains(gameId) else { return }
        if TournamentEngine.isCountedResult(match.result) {
            counted[tid, default: [:]][match.id] = .init(
                gameId: gameId, resultType: match.result.type,
                winnerUids: match.result.winnerUids, participantIds: match.participantIds)
        } else {
            counted[tid]?.removeValue(forKey: match.id)
        }
        recompute(tid)
    }
    
    func onMatchDeleted(matchId: String, gameId: String?) async throws {
        for tid in counted.keys where counted[tid]?[matchId] != nil {
            counted[tid]?.removeValue(forKey: matchId)
            recompute(tid)
        }
    }
    
    /// Idempotent recompute from all counted matches of the current round.
    private func recompute(_ tid: String) {
        guard var t = tournaments[tid] else { return }
        let raw = Array((counted[tid] ?? [:]).values)
        if t.status == .completed {
            // A deletion reverts a completed round (matches the Firestore coordinator).
            t.status = .ongoing
            t.completedAt = nil
            if !t.history.isEmpty { t.history.removeLast() }
        }
        t.coveredGameIds = t.gameIds.filter { g in raw.contains { $0.gameId == g } }
        let result = TournamentEngine.computeTournamentState(from: raw, for: t)
        store(result.tournament)
        if result.wasCompleted && t.recurrence != .none {
            let next = TournamentEngine.rearmRecurringTournament(result.tournament)
            if tournaments[next.id] == nil { store(next) }
        }
    }
    
    func observeTournaments(for uid: String) -> AsyncStream<[Tournament]> {
        AsyncStream { continuation in
            Task {
                if let tournaments = try? await self.getTournaments(for: uid) {
                    continuation.yield(tournaments)
                }
                continuation.finish()
            }
        }
    }
    
    func observeTournament(id: String) -> AsyncStream<Tournament> {
        AsyncStream { continuation in
            let token = UUID()
            if let current = tournaments[id] { continuation.yield(current) }
            observers[id, default: [:]][token] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor in self?.observers[id]?.removeValue(forKey: token) }
            }
        }
    }
}
