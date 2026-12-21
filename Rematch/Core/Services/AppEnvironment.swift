//
//  AppEnvironment.swift
//  Rematch
//
//  Central dependency injection for repositories and services
//

import Foundation
import Combine

/// App-wide environment with injectable dependencies
final class AppEnvironment: ObservableObject {
    // Repositories
    var userRepository: UserRepository
    var friendRepository: FriendRepository
    var gameRepository: GameRepository
    var matchRepository: MatchRepository
    var tournamentRepository: TournamentRepository
    
    // Auth state (scaffold for M1)
    var authState: AuthState
    
    init(useInMemory: Bool = false) {
        if useInMemory {
            // In-memory implementations for demo/previews
            self.userRepository = InMemoryUserRepository()
            self.friendRepository = InMemoryFriendRepository()
            self.gameRepository = InMemoryGameRepository()
            self.matchRepository = InMemoryMatchRepository()
            self.tournamentRepository = InMemoryTournamentRepository()
        } else {
            // Firestore implementations (TODO: M1+)
            self.userRepository = FirestoreUserRepository()
            self.friendRepository = FirestoreFriendRepository()
            self.gameRepository = FirestoreGameRepository()
            self.matchRepository = FirestoreMatchRepository()
            self.tournamentRepository = FirestoreTournamentRepository()
        }
        
        self.authState = AuthState.shared
    }
}

// MARK: - Placeholder Firestore repositories (TODO for M1+)

final class FirestoreUserRepository: UserRepository {
    // TODO(M1): Implement Firebase Firestore user repository
    
    func getUser(uid: String) async throws -> User {
        throw NSError(domain: "Rematch", code: 1, userInfo: [NSLocalizedDescriptionKey: "TODO(M1): Firestore implementation pending"])
    }
    
    func updateUser(_ user: User) async throws {
        // TODO(M1): Implement
    }
    
    func claimUserTag(uid: String, displayName: String, userTag: String, avatar: AvatarConfig) async throws {
        // TODO(M1): Implement transactional tag claim
    }
    
    func isUserTagAvailable(_ userTag: String) async throws -> Bool {
        false // TODO(M1): Implement
    }
    
    func getUserByTag(_ userTag: String) async throws -> User? {
        nil // TODO(M1): Implement
    }
    
    func observeUser(uid: String) -> AsyncStream<User> {
        AsyncStream { _ in } // TODO(M1): Implement Firestore snapshot listener
    }
}

final class FirestoreFriendRepository: FriendRepository {
    // TODO(M1): Implement Firebase Firestore friend repository
    
    func sendFriendRequest(fromUid: String, toUserTag: String) async throws {}
    func getPendingRequests(uid: String) async throws -> [FriendRequest] { [] }
    func acceptFriendRequest(requestId: String) async throws {}
    func declineFriendRequest(requestId: String) async throws {}
    func getFriends(uid: String) async throws -> [User] { [] }
    func areFriends(uid1: String, uid2: String) async throws -> Bool { false }
    func observeFriendRequests(uid: String) -> AsyncStream<[FriendRequest]> { AsyncStream { _ in } }
    func observeFriends(uid: String) -> AsyncStream<[User]> { AsyncStream { _ in } }
}

final class FirestoreGameRepository: GameRepository {
    // TODO(M3): Implement Firebase Firestore game repository
    
    func getOrCreateGame(title: String, kind: GameKind, mode: GameMode, createdBy: String) async throws -> Game {
        throw NSError(domain: "Rematch", code: 3, userInfo: [NSLocalizedDescriptionKey: "TODO(M3): Firestore implementation pending"])
    }
    
    func getGame(id: String) async throws -> Game? { nil }
    func searchGames(query: String, limit: Int) async throws -> [Game] { [] }
    func getLibraryGames(uid: String) async throws -> [Game] { [] }
    func addToLibrary(uid: String, gameId: String) async throws {}
    func getHouseRules(uid: String, gameId: String) async throws -> String? { nil }
    func updateHouseRules(uid: String, gameId: String, houseRules: String?) async throws {}
    func isInLibrary(uid: String, gameId: String) async throws -> Bool { false }
    func observeLibraryGames(uid: String) -> AsyncStream<[Game]> { AsyncStream { _ in } }
}

final class FirestoreMatchRepository: MatchRepository {
    // TODO(M2): Implement Firebase Firestore match repository
    
    func createMatch(_ match: Match) async throws {}
    func getMatch(id: String) async throws -> Match? { nil }
    func updateMatch(_ match: Match) async throws {}
    func deleteMatch(id: String) async throws {}
    func getMatches(for uid: String) async throws -> [Match] { [] }
    func getMatches(for uid: String, gameId: String) async throws -> [Match] { [] }
    func getMatches(for uid: String, with friendUid: String) async throws -> [Match] { [] }
    func getMatches(forTournamentId tournamentId: String, round: Int) async throws -> [Match] { [] }
    func getFriendsFeed(for uid: String, limit: Int) async throws -> [Match] { [] }
    func observeMatches(for uid: String) -> AsyncStream<[Match]> { AsyncStream { _ in } }
    func observeFriendsFeed(for uid: String) -> AsyncStream<[Match]> { AsyncStream { _ in } }
}

// MARK: - FirestoreTournamentRepository

import FirebaseCore
import FirebaseFirestore

final class FirestoreTournamentRepository: TournamentRepository {
    private let db = Firestore.firestore()
    
    func createTournament(_ tournament: Tournament) async throws {
        let data = try encode(tournament)
        try await db.collection("tournaments").document(tournament.id).setData(data)
    }
    
    func getTournament(id: String) async throws -> Tournament? {
        let doc = try await db.collection("tournaments").document(id).getDocument()
        guard doc.exists else { return nil }
        return try decode(doc.data()!)
    }
    
    func updateTournament(_ tournament: Tournament) async throws {
        let data = try encode(tournament)
        try await db.collection("tournaments").document(tournament.id).setData(data, merge: true)
    }
    
    func getTournaments(for uid: String) async throws -> [Tournament] {
        let snapshot = try await db.collection("tournaments")
            .whereField("participantIds", arrayContains: uid)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        
        return try snapshot.documents.compactMap { document -> Tournament? in
            try self.decode(document.data())
        }
    }
    
    func getTournaments(for uid: String, status: TournamentStatus) async throws -> [Tournament] {
        let snapshot = try await db.collection("tournaments")
            .whereField("participantIds", arrayContains: uid)
            .whereField("status", isEqualTo: status.rawValue)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        
        return try snapshot.documents.compactMap { document -> Tournament? in
            try self.decode(document.data())
        }
    }
    
    func startTournament(id: String) async throws {
        guard var tournament = try await getTournament(id: id) else { return }
        let updated = TournamentEngine.startTournament(tournament)
        try await updateTournament(updated)
    }
    
    func completeTournament(id: String, winnerUids: [String]?) async throws {
        guard var tournament = try await getTournament(id: id) else { return }
        
        let historyEntry = TournamentHistoryEntry(
            round: tournament.round,
            completedAt: Date(),
            winnerUids: winnerUids
        )
        
        tournament.status = .completed
        tournament.completedAt = Date()
        tournament.history.append(historyEntry)
        
        try await updateTournament(tournament)
    }
    
    func onMatchSaved(_ match: Match) async throws {
        guard let tournamentId = match.tournamentId,
              TournamentEngine.isCountedResult(match.result),
              let gameId = match.gameId else { return }
        
        guard var tournament = try await getTournament(id: tournamentId) else { return }
        
        let result = TournamentEngine.applyCountedMatch(
            to: tournament,
            matchResult: match.result,
            gameId: gameId
        )
        
        if result.tournament.coveredGameIds != tournament.coveredGameIds ||
           result.tournament.status != tournament.status {
            try await updateTournament(result.tournament)
            
            if result.wasCompleted && tournament.recurrence != .none {
                let nextRound = TournamentEngine.rearmRecurringTournament(result.tournament)
                try await createTournament(nextRound)
            }
        }
    }
    
    func onMatchDeleted(matchId: String, gameId: String?) async throws {
        // Simplified - in practice would need full tournament ID and round info
    }
    
    func observeTournaments(for uid: String) -> AsyncStream<[Tournament]> {
        AsyncStream { continuation in
            let listener = db.collection("tournaments")
                .whereField("participantIds", arrayContains: uid)
                .order(by: "createdAt", descending: true)
                .addSnapshotListener { snapshot, error in
                    let tournaments = snapshot?.documents.compactMap { document -> Tournament? in
                        try? self.decode(document.data())
                    } ?? []
                    continuation.yield(tournaments)
                }
            continuation.onTermination = { _ in listener.remove() }
        }
    }
    
    func observeTournament(id: String) -> AsyncStream<Tournament> {
        AsyncStream { continuation in
            let listener = db.collection("tournaments")
                .document(id)
                .addSnapshotListener { document, error in
                    if let data = document?.data(),
                       let tournament = try? self.decode(data) {
                        continuation.yield(tournament)
                    }
                }
            continuation.onTermination = { _ in listener.remove() }
        }
    }
    
    private func encode(_ tournament: Tournament) throws -> [String: Any] {
        var data: [String: Any] = [
            "participantIds": tournament.participantIds,
            "title": tournament.title,
            "gameIds": tournament.gameIds,
            "coveredGameIds": tournament.coveredGameIds,
            "status": tournament.status.rawValue,
            "round": tournament.round,
            "createdBy": tournament.createdBy,
            "createdAt": Timestamp(date: tournament.createdAt)
        ]
        
        if let scheduledDate = tournament.scheduledDate {
            data["scheduledDate"] = Timestamp(date: scheduledDate)
        }
        
        if let reminderTime = tournament.reminderTime {
            data["reminderTime"] = ["hour": reminderTime.hour, "minute": reminderTime.minute]
        }
        
        if let startedAt = tournament.startedAt {
            data["startedAt"] = Timestamp(date: startedAt)
        }
        
        if let completedAt = tournament.completedAt {
            data["completedAt"] = Timestamp(date: completedAt)
        }
        
        if !tournament.history.isEmpty {
            data["history"] = tournament.history.map { entry in
                var dict: [String: Any] = ["round": entry.round]
                if let completedAt = entry.completedAt {
                    dict["completedAt"] = Timestamp(date: completedAt)
                }
                if let winners = entry.winnerUids {
                    dict["winnerUids"] = winners
                }
                return dict
            }
        }
        
        if tournament.recurrence != .none {
            data["recurrence"] = tournament.recurrence.rawValue
        }
        
        return data
    }
    
    private func decode(_ data: [String: Any]) throws -> Tournament {
        let participantIds = data["participantIds"] as? [String] ?? []
        let title = data["title"] as? String ?? ""
        let gameIds = data["gameIds"] as? [String] ?? []
        let coveredGameIds = data["coveredGameIds"] as? [String] ?? []
        let statusRaw = data["status"] as? String ?? "upcoming"
        let round = data["round"] as? Int ?? 1
        let createdBy = data["createdBy"] as? String ?? ""
        let createdAt = (data["createdAt"] as? Timestamp)?.dateValue() ?? Date()
        
        var scheduledDate: Date?
        if let ts = data["scheduledDate"] as? Timestamp {
            scheduledDate = ts.dateValue()
        }
        
        var reminderTime: ReminderTime?
        if let rtDict = data["reminderTime"] as? [String: Int] {
            reminderTime = ReminderTime(hour: rtDict["hour"] ?? 0, minute: rtDict["minute"] ?? 0)
        }
        
        var startedAt: Date?
        if let ts = data["startedAt"] as? Timestamp {
            startedAt = ts.dateValue()
        }
        
        var completedAt: Date?
        if let ts = data["completedAt"] as? Timestamp {
            completedAt = ts.dateValue()
        }
        
        var history: [TournamentHistoryEntry] = []
        if let historyArray = data["history"] as? [[String: Any]] {
            for entryDict in historyArray {
                let entryRound = entryDict["round"] as? Int ?? 1
                let entryCompletedAt = (entryDict["completedAt"] as? Timestamp)?.dateValue() ?? Date()
                let entryWinnerUids = entryDict["winnerUids"] as? [String]
                history.append(TournamentHistoryEntry(
                    round: entryRound,
                    completedAt: entryCompletedAt,
                    winnerUids: entryWinnerUids
                ))
            }
        }
        
        return Tournament(
            id: data["id"] as? String ?? "",
            participantIds: participantIds,
            title: title,
            gameIds: gameIds,
            coveredGameIds: coveredGameIds,
            status: TournamentStatus(rawValue: statusRaw) ?? .upcoming,
            scheduledDate: scheduledDate,
            recurrence: Recurrence(rawValue: data["recurrence"] as? String ?? "none") ?? .none,
            reminderTime: reminderTime,
            round: round,
            history: history,
            createdBy: createdBy,
            createdAt: createdAt
        )
    }
}
