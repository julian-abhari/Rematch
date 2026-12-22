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
    
    /// Launch-arg driven demo sign-in: `-signedIn` (demo user) or `-signedInAs <uid>`.
    static func debugSignedInUid() -> String? {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-signedInAs"), i + 1 < args.count { return args[i + 1] }
        return args.contains("-signedIn") ? "user_raptor_001" : nil
    }
    
    init(useInMemory: Bool = false) {
        if useInMemory {
            // In-memory implementations for demo/previews
            let inMemoryAuth = InMemoryAuthProvider(signedInAs: AppEnvironment.debugSignedInUid())
            self.authProvider = inMemoryAuth
            self.userRepository = InMemoryUserRepository()
            self.friendRepository = InMemoryFriendRepository()
            self.gameRepository = InMemoryGameRepository()
            let inMemoryMatches = InMemoryMatchRepository()
            let inMemoryTournaments = InMemoryTournamentRepository()
            inMemoryMatches.onMatchSaved = { try? await inMemoryTournaments.onMatchSaved($0) }
            inMemoryMatches.onMatchDeleted = { try? await inMemoryTournaments.onMatchDeleted(matchId: $0.id, gameId: $0.gameId) }
            self.matchRepository = inMemoryMatches
            self.tournamentRepository = inMemoryTournaments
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
