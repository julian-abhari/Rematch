//
//  AppEnvironment.swift
//  Rematch
//
//  Central dependency injection for repositories and services
//

import Foundation
import SwiftUI
import Combine

/// App-wide environment with injectable dependencies
final class AppEnvironment: ObservableObject {
    // Repositories
    @Published var userRepository: UserRepository
    @Published var friendRepository: FriendRepository
    @Published var gameRepository: GameRepository
    @Published var matchRepository: MatchRepository
    @Published var tournamentRepository: TournamentRepository
    
    // Services
    @Published var storageService: StorageService

    // Auth provider (protocol-based for testing)
    let authProvider: AuthProviding
    
    /// Launch-arg helper: `-signedIn` (or a Games DEBUG hook) starts the in-memory app signed in.
    static var launchWantsSignedIn: Bool {
        let args = CommandLine.arguments
        return args.contains("-signedIn") || args.contains("-debugGames") || args.contains("-runGamesSelfCheck")
    }

    init(useInMemory: Bool = false, signedIn: Bool = AppEnvironment.launchWantsSignedIn) {
        if useInMemory {
            // In-memory implementations for demo/previews
            let inMemoryAuth = InMemoryAuthProvider(signedIn: signedIn)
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
        // Views load images through the shared pipeline, which reads bytes via this StorageService.
        ImagePipeline.shared.configure(storage: storageService)
    }
}
