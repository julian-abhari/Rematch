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
    /// Matches per tournament round (matchId -> data), used for idempotent recompute (progress included; the engine ignores it).
    private var counted: [String: [String: TournamentEngine.RawMatchData]] = [:]
    private var observers: [String: [UUID: AsyncThrowingStream<Tournament, Error>.Continuation]] = [:]
    private var listObservers: [UUID: (uid: String, continuation: AsyncThrowingStream<[Tournament], Error>.Continuation)] = [:]
    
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
        notifyLists()
    }
    
    private func notifyLists() {
        for (_, entry) in listObservers {
            entry.continuation.yield(sortedTournaments(for: entry.uid))
        }
    }
    
    private func sortedTournaments(for uid: String) -> [Tournament] {
        tournaments.values.filter { $0.participantIds.contains(uid) }.sorted { $0.createdAt > $1.createdAt }
    }
    
    func createTournament(_ tournament: Tournament) async throws {
        store(tournament)
    }
    
    func getTournament(id: String) async throws -> Tournament? {
        tournaments[id]
    }
    
    func updateTournament(_ tournament: Tournament) async throws {
        // Edit fields only (mirrors Firestore): progress fields come from recompute.
        guard var existing = tournaments[tournament.id] else { return }
        existing.title = tournament.title
        existing.scheduledDate = tournament.scheduledDate
        existing.recurrence = tournament.recurrence
        existing.reminderTime = tournament.reminderTime
        if existing.status == .upcoming { existing.gameIds = tournament.gameIds }
        store(existing)
    }
    
    func deleteTournament(id: String) async throws {
        tournaments.removeValue(forKey: id)
        counted.removeValue(forKey: id)
        observers[id]?.values.forEach { $0.finish() }
        observers[id] = nil
        notifyLists()
    }
    
    func getTournaments(for uid: String) async throws -> [Tournament] {
        sortedTournaments(for: uid)
    }
    
    func getTournaments(for uid: String, status: TournamentStatus) async throws -> [Tournament] {
        sortedTournaments(for: uid).filter { $0.status == status }
    }
    
    func startTournament(id: String) async throws {
        guard var tournament = tournaments[id], tournament.status == .upcoming else { return }
        tournament.status = .ongoing
        tournament.startedAt = Date()
        store(tournament)
        recompute(id)   // matches already logged for all games complete it right away
    }
    
    func completeTournament(id: String, winnerUids: [String]?) async throws {
        guard var tournament = tournaments[id], tournament.status != .completed else { return }
        tournament.status = .completed
        tournament.completedAt = Date()
        tournament.history.removeAll { $0.round == tournament.round }
        tournament.history.append(TournamentHistoryEntry(round: tournament.round, completedAt: Date(), winnerUids: winnerUids))
        store(tournament)
    }
    
    func onMatchSaved(_ match: Match) async throws {
        // Drop the match from every tournament it no longer belongs to (edit moved it), then (re)add it.
        var affected = Set<String>()
        for tid in counted.keys where counted[tid]?[match.id] != nil {
            if tid != match.tournamentId { counted[tid]?.removeValue(forKey: match.id); affected.insert(tid) }
        }
        if let tid = match.tournamentId, let t = tournaments[tid], match.tournamentRound == t.round {
            if let gameId = match.gameId, t.gameIds.contains(gameId) {
                counted[tid, default: [:]][match.id] = .init(
                    gameId: gameId, resultType: match.result.type,
                    winnerUids: match.result.winnerUids, participantIds: match.participantIds)
            } else {
                counted[tid]?.removeValue(forKey: match.id)   // edited to a game outside the tournament
            }
            affected.insert(tid)
        }
        affected.forEach(recompute)
    }
    
    func onMatchDeleted(matchId: String, gameId: String?) async throws {
        for tid in counted.keys where counted[tid]?[matchId] != nil {
            counted[tid]?.removeValue(forKey: matchId)
            recompute(tid)
        }
    }
    
    /// Idempotent recompute from the current round's matches. Same engine call and same
    /// re-arm / cleanup rules as `TournamentMatchCoordinator` (the Firestore path).
    private func recompute(_ tid: String) {
        guard let t = tournaments[tid] else { return }
        let outcome = TournamentEngine.recompute(tournament: t, rawMatches: Array((counted[tid] ?? [:]).values))
        guard outcome.changed, t.status != .upcoming else { return }
        store(outcome.tournament)
        let nextId = "\(t.id)_r\(t.round + 1)"
        if outcome.shouldRearm, tournaments[nextId] == nil {
            store(TournamentEngine.rearmRecurringTournament(outcome.tournament))
        }
        if outcome.reverted, let next = tournaments[nextId], TournamentEngine.isUntouchedNextRound(next) {
            tournaments.removeValue(forKey: nextId)
            counted.removeValue(forKey: nextId)
            notifyLists()
        }
    }
    
    func observeTournaments(for uid: String) -> AsyncThrowingStream<[Tournament], Error> {
        AsyncThrowingStream { continuation in
            let token = UUID()
            continuation.yield(sortedTournaments(for: uid))
            listObservers[token] = (uid, continuation)
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor in self?.listObservers.removeValue(forKey: token) }
            }
        }
    }
    
    func observeTournament(id: String) -> AsyncThrowingStream<Tournament, Error> {
        AsyncThrowingStream { continuation in
            let token = UUID()
            if let current = tournaments[id] { continuation.yield(current) }
            observers[id, default: [:]][token] = continuation
            continuation.onTermination = { [weak self] _ in
                Task { @MainActor in self?.observers[id]?.removeValue(forKey: token) }
            }
        }
    }
}
