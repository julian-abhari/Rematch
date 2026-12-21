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
    
    init() {
        seedData()
    }
    
    private func seedData() {
        let user1Id = "user_raptor_001"
        let user2Id = "user_tricera_001"
        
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
    }
    
    func createTournament(_ tournament: Tournament) async throws {
        tournaments[tournament.id] = tournament
    }
    
    func getTournament(id: String) async throws -> Tournament? {
        tournaments[id]
    }
    
    func updateTournament(_ tournament: Tournament) async throws {
        tournaments[tournament.id] = tournament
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
        tournaments[id] = tournament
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
        
        tournaments[id] = tournament
    }
    
    func onMatchSaved(_ match: Match) async throws {
        // TODO(M5): Implement tournament completion logic when a counted match is saved
    }
    
    func onMatchDeleted(matchId: String, gameId: String?) async throws {
        // TODO(M5): Implement tournament recomputation when a match is deleted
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
            Task {
                if let tournament = try? await self.getTournament(id: id) {
                    continuation.yield(tournament)
                }
                continuation.finish()
            }
        }
    }
}
