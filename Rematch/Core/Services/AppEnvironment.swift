//
//  AppEnvironment.swift
//  Rematch
//
//  Central dependency injection for repositories and services
//

import Foundation
import SwiftUI
import Combine
import FirebaseAuth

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

    /// Observable mirror of auth state so RootView re-renders on sign-in/out.
    /// Call `refreshAuth()` after any sign-in / sign-out on the provider.
    @Published private(set) var isSignedIn = false
    /// True while the signed-in user has no completed profile (resume onboarding).
    @Published var needsOnboarding = true
    private var authHandle: AuthStateDidChangeListenerHandle?

    func refreshAuth() {
        let signedIn = authProvider.isSignedIn
        if signedIn != isSignedIn { isSignedIn = signedIn }
    }

    deinit {
        if let authHandle { Auth.auth().removeStateDidChangeListener(authHandle) }
    }
    
    /// Launch-arg helper: `-signedIn` (or a Games DEBUG hook) starts the in-memory app signed in.
    static var launchWantsSignedIn: Bool {
        let args = CommandLine.arguments
        return args.contains("-signedIn") || args.contains("-debugGames") || args.contains("-runGamesSelfCheck")
    }

    /// DEBUG launch args: `-signedInAs <uid>`; `-emptyData` = brand-new demo user (Dana: no friends/matches/games).
    static func debugUid() -> String? {
        #if DEBUG
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-signedInAs"), i + 1 < args.count { return args[i + 1] }
        if args.contains("-emptyData") { return "user_ptero_004" }
        #endif
        return nil
    }

    init(useInMemory: Bool = false, signedIn: Bool = AppEnvironment.launchWantsSignedIn) {
        if useInMemory {
            // In-memory implementations for demo/previews
            let inMemoryAuth = InMemoryAuthProvider(signedIn: !CommandLine.arguments.contains("-signedOut"), asUid: AppEnvironment.debugUid())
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
        self.isSignedIn = authProvider.isSignedIn
        if !useInMemory {
            authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, _ in
                Task { @MainActor in self?.refreshAuth() }
            }
        }
        // Views load images through the shared pipeline, which reads bytes via this StorageService.
        ImagePipeline.shared.configure(storage: storageService)
    }
}
