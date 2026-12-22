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

    /// True if the current sign-in is recent enough to delete the account without re-authenticating.
    var hasRecentSignIn: Bool { get }
    /// Delete the signed-in auth user. Callers must clean up Firestore FIRST (rules need auth).
    func deleteCurrentUser() async throws
    
    // Nonce generation for Sign in with Apple (FirebaseAuthProvider only)
    func generateNonce() -> String
    func hashNonce(_ nonce: String) -> String
    func createAppleCredential(idToken: String, rawNonce: String) -> OAuthCredential
}

/// Firebase implementation of AuthProviding
final class FirebaseAuthProvider: AuthProviding {
    var currentUserUid: String? {
        Auth.auth().currentUser?.uid
    }
    
    var isSignedIn: Bool {
        Auth.auth().currentUser != nil
    }
    
    func signInWithEmail(email: String, password: String) async throws -> String {
        do {
            let result = try await Auth.auth().signIn(withEmail: email, password: password)
            return result.user.uid
        } catch {
            if let authCode = AuthErrorCode(_bridgedNSError: error as NSError) {
                throw AuthError(fromAuthCode: authCode)
            } else {
                throw AuthError.unknown(error)
            }
        }
    }
    
    func createUserWithEmail(email: String, password: String, displayName: String?) async throws -> String {
        do {
            let result = try await Auth.auth().createUser(withEmail: email, password: password)
            let uid = result.user.uid
            
            // Update display name if provided
            if let displayName = displayName {
                let profileChangeRequest = result.user.createProfileChangeRequest()
                profileChangeRequest.displayName = displayName
                try await profileChangeRequest.commitChanges()
            }
            
            return uid
        } catch {
            if let authCode = AuthErrorCode(_bridgedNSError: error as NSError) {
                throw AuthError(fromAuthCode: authCode)
            } else {
                throw AuthError.unknown(error)
            }
        }
    }
    
    var hasRecentSignIn: Bool {
        guard let last = Auth.auth().currentUser?.metadata.lastSignInDate else { return false }
        return Date().timeIntervalSince(last) < 5 * 60
    }

    func deleteCurrentUser() async throws {
        do {
            try await Auth.auth().currentUser?.delete()
        } catch {
            if let code = AuthErrorCode(_bridgedNSError: error as NSError), code.code == .requiresRecentLogin {
                throw AuthError.requiresRecentLogin
            }
            throw error
        }
    }

    func signOut() throws {
        try Auth.auth().signOut()
    }
    
    // MARK: - Sign in with Apple (nonce helpers)
    
    func generateNonce() -> String {
        AuthState.shared.generateNonce()
    }
    
    func hashNonce(_ nonce: String) -> String {
        AuthState.shared.hashNonce(nonce)
    }
    
    func createAppleCredential(idToken: String, rawNonce: String) -> OAuthCredential {
        AuthState.shared.createAppleCredential(idToken: idToken, rawNonce: rawNonce)
    }
}

/// In-memory implementation for testing and demo mode
@MainActor
final class InMemoryAuthProvider: AuthProviding {
    private var signedInUid: String?
    private let seededUsers: [String: InMemoryUser]
    
    init(signedIn: Bool = true, asUid: String? = nil) {
        // Demo mode launches signed in as Alice (pass signedIn: false to test onboarding)
        self.signedInUid = signedIn ? (asUid ?? "user_raptor_001") : nil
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
    
    var hasRecentSignIn: Bool { true }

    func deleteCurrentUser() async throws {
        signedInUid = nil
    }

    func signOut() throws {
        signedInUid = nil
    }
    
    // MARK: - Sign in with Apple (nonce helpers - stubs for in-memory)
    
    func generateNonce() -> String {
        "in_memory_nonce"
    }
    
    func hashNonce(_ nonce: String) -> String {
        "in_memory_hash"
    }
    
    func createAppleCredential(idToken: String, rawNonce: String) -> OAuthCredential {
        // In-memory mode doesn't need real credentials
        OAuthProvider.appleCredential(withIDToken: idToken, rawNonce: rawNonce, fullName: nil)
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
