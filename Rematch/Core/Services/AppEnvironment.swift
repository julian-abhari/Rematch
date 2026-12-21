//
//  AppEnvironment.swift
//  Rematch
//
//  Central dependency injection for repositories and services
//

import Foundation

/// App-wide environment with injectable dependencies
@Observable
final class AppEnvironment {
    // Repositories
    var userRepository: UserRepository
    var friendRepository: FriendRepository
    var gameRepository: GameRepository
    var matchRepository: MatchRepository
    var tournamentRepository: TournamentRepository
    
    // Services
    var storageService: StorageService

    // Auth provider (protocol-based for testing)
    let authProvider: AuthProviding
    
    init(useInMemory: Bool = false) {
        if useInMemory {
            // In-memory implementations for demo/previews
            let inMemoryAuth = InMemoryAuthProvider()
            self.authProvider = inMemoryAuth
            self.userRepository = InMemoryUserRepository()
            self.friendRepository = InMemoryFriendRepository()
            self.gameRepository = InMemoryGameRepository()
            self.matchRepository = InMemoryMatchRepository()
            self.tournamentRepository = InMemoryTournamentRepository()
            self.storageService = InMemoryStorageService()
        } else {
            // Firestore implementations (M1+)
            let firebaseAuth = FirebaseAuthProvider()
            self.authProvider = firebaseAuth
            self.userRepository = FirestoreUserRepository()
            self.friendRepository = FirestoreFriendRepository()
            self.gameRepository = FirestoreGameRepository()
            self.matchRepository = FirestoreMatchRepository()
            self.tournamentRepository = FirestoreTournamentRepository()
            self.storageService = FirebaseStorageService()
        }
    }
}
