//
//  AuthState.swift
//  Rematch
//
//  Authentication state management with Firebase Auth
//

import Foundation
import FirebaseAuth
import CryptoKit
import AuthenticationServices
import Observation

/// Auth state enum
enum AuthStateStatus: Equatable {
    case signedOut
    case signedIn(uid: String)
    
    static func == (lhs: AuthStateStatus, rhs: AuthStateStatus) -> Bool {
        switch (lhs, rhs) {
        case (.signedOut, .signedOut): true
        case (.signedIn(let uid1), .signedIn(let uid2)): uid1 == uid2
        default: false
        }
    }
}

/// Global auth state observable by the app - marked @Observable and @MainActor for proper SwiftUI observation
@Observable @MainActor
final class AuthState {
    static let shared = AuthState()
    
    var status: AuthStateStatus = .signedOut
    private var authListener: NSObjectProtocol?
    
    private init() {
        // Listen to Firebase auth state changes
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in
                self?.status = user.map { .signedIn(uid: $0.uid) } ?? .signedOut
            }
        }
    }
    
    deinit {
        Task { @MainActor in
            if let listener = authListener {
                Auth.auth().removeStateDidChangeListener(listener)
            }
        }
    }
    
    // MARK: - Sign in with Apple
    
    /// Generate a cryptographically secure nonce for Sign in with Apple using SecRandomCopyBytes
    func generateNonce() -> String {
        let letters = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        var result = ""
        result.reserveCapacity(32)
        // Rejection sampling: only bytes < 248 (4 * 62) map uniformly onto 62 symbols.
        while result.count < 32 {
            var bytes = [UInt8](repeating: 0, count: 32)
            guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
                // Never emit a short/weak nonce: fall back to the system CSPRNG
                var g = SystemRandomNumberGenerator()
                result.append(letters[Int.random(in: 0..<letters.count, using: &g)])
                continue
            }
            for byte in bytes where byte < 248 && result.count < 32 {
                result.append(letters[Int(byte) % letters.count])
            }
        }
        return result
    }
    
    /// Hash a nonce using SHA256 (required by Apple)
    func hashNonce(_ nonce: String) -> String {
        let hashedNonce = SHA256.hash(data: Data(nonce.utf8))
        return hashedNonce.map { String(format: "%02x", $0) }.joined()
    }
    
    /// Create a Firebase credential from Apple ID token and raw nonce
    func createAppleCredential(idToken: String, rawNonce: String) -> OAuthCredential {
        // Firebase needs the RAW nonce; only Apple's request gets the SHA256 hash
        return OAuthProvider.appleCredential(withIDToken: idToken, rawNonce: rawNonce, fullName: nil)
    }
    
    // MARK: - Email/Password Auth
    
    /// Sign in with email and password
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
    
    /// Create account with email and password - uses createUser instead of signIn
    func createAccountWithEmail(email: String, password: String) async throws -> String {
        do {
            let result = try await Auth.auth().createUser(withEmail: email, password: password)
            return result.user.uid
        } catch {
            if let authCode = AuthErrorCode(_bridgedNSError: error as NSError) {
                throw AuthError(fromAuthCode: authCode)
            } else {
                throw AuthError.unknown(error)
            }
        }
    }
    
    /// Sign out
    func signOut() throws {
        try Auth.auth().signOut()
    }
    
    /// Check if user is signed in
    var isSignedIn: Bool {
        switch status {
        case .signedOut: false
        case .signedIn: true
        }
    }
    
    /// Current user UID if signed in
    var currentUid: String? {
        switch status {
        case .signedOut: nil
        case .signedIn(let uid): uid
        }
    }
}

// MARK: - Auth Errors

enum AuthError: LocalizedError {
    case invalidEmail
    case weakPassword
    case emailAlreadyInUse
    case wrongPassword
    case userNotFound
    case operationNotAllowed
    case networkError
    case requiresRecentLogin
    case invalidCredential
    case tooManyRequests
    case userDisabled
    case notImplemented(String)
    case unknown(Error)
    
    var errorDescription: String? {
        switch self {
        case .invalidEmail: "The email address is badly formatted."
        case .weakPassword: "The password is too weak. Please use at least 6 characters."
        case .emailAlreadyInUse: "This email is already registered. Try signing in instead."
        case .wrongPassword: "Incorrect password. Please try again."
        case .userNotFound: "No account found for this email. Create an account first."
        case .operationNotAllowed: "Sign-in is currently disabled. Please try again later."
        case .networkError: "Network error. Please check your connection and try again."
        case .requiresRecentLogin: "For security, please confirm it's you and try again."
        case .invalidCredential: "Email or password is incorrect."
        case .tooManyRequests: "Too many attempts. Please wait a few minutes and try again."
        case .userDisabled: "This account has been disabled. Contact support if you think this is a mistake."
        case .notImplemented(let message): message
        case .unknown: "Something went wrong. Please try again."
        }
    }
    
    init(fromAuthCode code: AuthErrorCode) {
        switch code {
        case .invalidEmail: self = .invalidEmail
        case .weakPassword: self = .weakPassword
        case .emailAlreadyInUse: self = .emailAlreadyInUse
        case .wrongPassword: self = .wrongPassword
        case .userNotFound: self = .userNotFound
        case .operationNotAllowed: self = .operationNotAllowed
        case .networkError: self = .networkError
        case .invalidCredential: self = .invalidCredential
        case .tooManyRequests: self = .tooManyRequests
        case .userDisabled: self = .userDisabled
        case .requiresRecentLogin: self = .requiresRecentLogin
        default:
            let authError = code as NSError
            self = .unknown(authError)
        }
    }
}
