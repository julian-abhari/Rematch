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

    // Auth state
    @Published var authState = AuthState.shared
    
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
            // Firestore implementations (M1+)
            self.userRepository = FirestoreUserRepository()
            self.friendRepository = FirestoreFriendRepository()
            self.gameRepository = FirestoreGameRepository()
            self.matchRepository = FirestoreMatchRepository()
            self.tournamentRepository = FirestoreTournamentRepository()
            self.storageService = FirebaseStorageService()
        }
    }
}
