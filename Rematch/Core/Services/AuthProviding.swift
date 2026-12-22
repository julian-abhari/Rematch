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
    
    /// Which sign-in method the current user used, so account deletion can pick the right re-auth.
    var primarySignInMethod: SignInMethod { get }
    /// Complete a Sign in with Apple. The display-name update is best-effort and never fails the sign-in.
    func signInWithApple(credential: OAuthCredential, fullName: PersonNameComponents?) async throws -> AppleSignInResult
    /// Re-authenticate the current user (needed before deleting the account).
    func reauthenticate(password: String) async throws
    func reauthenticate(appleCredential: OAuthCredential) async throws

    // Nonce generation for Sign in with Apple (FirebaseAuthProvider only)
    func generateNonce() -> String
    func hashNonce(_ nonce: String) -> String
    func createAppleCredential(idToken: String, rawNonce: String) -> OAuthCredential
}

enum SignInMethod { case apple, password, unknown }

struct AppleSignInResult {
    let uid: String
    /// Name to prefill the profile step (from Apple on first sign-in, else the account's existing name).
    let suggestedName: String?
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
    
    var primarySignInMethod: SignInMethod {
        let ids = Auth.auth().currentUser?.providerData.map(\.providerID) ?? []
        if ids.contains("apple.com") { return .apple }
        if ids.contains("password") { return .password }
        return .unknown
    }

    func signInWithApple(credential: OAuthCredential, fullName: PersonNameComponents?) async throws -> AppleSignInResult {
        let result: AuthDataResult
        do {
            result = try await Auth.auth().signIn(with: credential)
        } catch {
            if let code = AuthErrorCode(_bridgedNSError: error as NSError) { throw AuthError(fromAuthCode: code) }
            throw AuthError.unknown(error)
        }
        var suggested: String?
        // Apple only sends fullName on first sign-in
        if let name = fullName, let given = name.givenName,
           !given.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let display = "\(given) \(name.familyName ?? "")".trimmingCharacters(in: .whitespacesAndNewlines)
            suggested = display
            // Best effort: the user is already signed in, so a failed profile update must not surface as an error
            let change = result.user.createProfileChangeRequest()
            change.displayName = display
            try? await change.commitChanges()
        } else if let existing = result.user.displayName, !existing.isEmpty {
            suggested = existing
        }
        return AppleSignInResult(uid: result.user.uid, suggestedName: suggested)
    }

    func reauthenticate(password: String) async throws {
        guard let user = Auth.auth().currentUser, let email = user.email else { throw AuthError.invalidCredential }
        do {
            try await user.reauthenticate(with: EmailAuthProvider.credential(withEmail: email, password: password))
        } catch {
            if let code = AuthErrorCode(_bridgedNSError: error as NSError) { throw AuthError(fromAuthCode: code) }
            throw AuthError.unknown(error)
        }
    }

    func reauthenticate(appleCredential: OAuthCredential) async throws {
        guard let user = Auth.auth().currentUser else { throw AuthError.invalidCredential }
        do {
            try await user.reauthenticate(with: appleCredential)
        } catch {
            if let code = AuthErrorCode(_bridgedNSError: error as NSError) { throw AuthError(fromAuthCode: code) }
            throw AuthError.unknown(error)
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
    var primarySignInMethod: SignInMethod { .password }
    func signInWithApple(credential: OAuthCredential, fullName: PersonNameComponents?) async throws -> AppleSignInResult {
        signedInUid = "user_raptor_001"
        return AppleSignInResult(uid: "user_raptor_001", suggestedName: nil)
    }
    func reauthenticate(password: String) async throws {}
    func reauthenticate(appleCredential: OAuthCredential) async throws {}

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
