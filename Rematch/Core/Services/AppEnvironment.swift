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
    
    // Services
    var storageService: StorageService
    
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
            self.storageService = InMemoryStorageService()
        } else {
            // Firestore implementations (TODO: M1+)
            self.userRepository = FirestoreUserRepository()
            self.friendRepository = FirestoreFriendRepository()
            self.gameRepository = FirestoreGameRepository()
            self.matchRepository = FirestoreMatchRepository()
            self.tournamentRepository = FirestoreTournamentRepository()
            self.storageService = FirebaseStorageService()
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

final class FirestoreTournamentRepository: TournamentRepository {
    // TODO(M5): Implement Firebase Firestore tournament repository
    
    func createTournament(_ tournament: Tournament) async throws {}
    func getTournament(id: String) async throws -> Tournament? { nil }
    func updateTournament(_ tournament: Tournament) async throws {}
    func getTournaments(for uid: String) async throws -> [Tournament] { [] }
    func getTournaments(for uid: String, status: TournamentStatus) async throws -> [Tournament] { [] }
    func startTournament(id: String) async throws {}
    func completeTournament(id: String, winnerUids: [String]?) async throws {}
    func onMatchSaved(_ match: Match) async throws {}
    func onMatchDeleted(matchId: String, gameId: String?) async throws {}
    func observeTournaments(for uid: String) -> AsyncStream<[Tournament]> { AsyncStream { _ in } }
    func observeTournament(id: String) -> AsyncStream<Tournament> { AsyncStream { _ in } }
}
