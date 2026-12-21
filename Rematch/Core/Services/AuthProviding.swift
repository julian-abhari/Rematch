//
//  AuthProviding.swift
//  Rematch
//
//  Auth seam protocol with Firebase and in-memory implementations

import Foundation
import FirebaseAuth
import AuthenticationServices

/// Protocol for auth operations - allows testing with in-memory implementations
protocol AuthProviding {
    var currentUserUid: String? { get }
    var isSignedIn: Bool { get }
    
    func signInWithEmail(email: String, password: String) async throws -> String
    func createUserWithEmail(email: String, password: String, displayName: String?) async throws -> String
    func signOut() throws
}

/// Firebase implementation of AuthProviding
@MainActor
final class FirebaseAuthProvider: AuthProviding {
    private let authState: AuthState
    
    init(authState: AuthState = .shared) {
        self.authState = authState
    }
    
    var currentUserUid: String? {
        authState.currentUid
    }
    
    var isSignedIn: Bool {
        authState.isSignedIn
    }
    
    func signInWithEmail(email: String, password: String) async throws -> String {
        try await authState.signInWithEmail(email: email, password: password)
    }
    
    func createUserWithEmail(email: String, password: String, displayName: String?) async throws -> String {
        let uid = try await authState.createAccountWithEmail(email: email, password: password)
        
        // Update display name if provided
        if let displayName = displayName {
            guard let user = Auth.auth().currentUser else {
                throw AuthError.unknown(NSError(domain: "Auth", code: -1, userInfo: [NSLocalizedDescriptionKey: "No user after sign-up"]))
            }
            
            let profileChangeRequest = user.createProfileChangeRequest()
            profileChangeRequest.displayName = displayName
            
            try await profileChangeRequest.commitChanges()
        }
        
        return uid
    }
    
    func signOut() throws {
        try authState.signOut()
    }
}

/// In-memory implementation for testing and demo mode
@MainActor
final class InMemoryAuthProvider: AuthProviding {
    private var signedInUid: String?
    private let seededUsers: [String: InMemoryUser]
    
    init() {
        // Seed demo users for in-memory mode
        self.seededUsers = [
            "user_raptor_001": InMemoryUser(
                uid: "user_raptor_001",
                displayName: "Alice",
                userTag: "alice",
                avatar: AvatarConfig(),
                friendIds: ["user_tricera_002", "user_trex_003"],
                onboardingComplete: true,
                createdAt: Date()
            ),
            "user_tricera_002": InMemoryUser(
                uid: "user_tricera_002",
                displayName: "Bob",
                userTag: "bob",
                avatar: AvatarConfig(),
                friendIds: ["user_raptor_001"],
                onboardingComplete: true,
                createdAt: Date()
            ),
            "user_trex_003": InMemoryUser(
                uid: "user_trex_003",
                displayName: "Charlie",
                userTag: "charlie",
                avatar: AvatarConfig(),
                friendIds: ["user_raptor_001"],
                onboardingComplete: true,
                createdAt: Date()
            )
        ]
    }
    
    var currentUserUid: String? {
        signedInUid
    }
    
    var isSignedIn: Bool {
        signedInUid != nil
    }
    
    func signInWithEmail(email: String, password: String) async throws -> String {
        // Simulate sign-in with seeded demo user
        signedInUid = "user_raptor_001"
        return "user_raptor_001"
    }
    
    func createUserWithEmail(email: String, password: String, displayName: String?) async throws -> String {
        // Simulate account creation - return seeded demo user for simplicity
        signedInUid = "user_raptor_001"
        return "user_raptor_001"
    }
    
    func signOut() throws {
        signedInUid = nil
    }
    
    /// Get seeded user data for in-memory mode
    func getUser(uid: String) -> InMemoryUser? {
        seededUsers[uid]
    }
}

/// Simple in-memory user model for auth provider seeding
struct InMemoryUser {
    let uid: String
    let displayName: String
    let userTag: String
    let avatar: AvatarConfig
    let friendIds: [String]
    let onboardingComplete: Bool
    let createdAt: Date
}
