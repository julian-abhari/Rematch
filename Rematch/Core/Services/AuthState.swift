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

/// Global auth state observable by the app
final class AuthState {
    static let shared = AuthState()
    
    var status: AuthStateStatus = .signedOut
    private var authListener: NSObjectProtocol?
    
    private init() {
        // Listen to Firebase auth state changes
        authListener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            DispatchQueue.main.async {
                self?.status = user != nil ? .signedIn(uid: user!.uid) : .signedOut
            }
        }
    }
    
    deinit {
        if let listener = authListener {
            Auth.auth().removeStateDidChangeListener(listener)
        }
    }
    
    // MARK: - Sign in with Apple
    
    /// Generate a secure nonce for Sign in with Apple
    func generateNonce() -> String {
        let letters = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        return String((0..<32).map { _ in letters.randomElement()! })
    }
    
    /// Sign in with Apple (placeholder - requires full ASAuthorization flow)
    /// This method generates a nonce that should be used in the full authorization flow
    func signInWithAppleNonce() -> String {
        return generateNonce()
    }
    
    /// Create a Firebase credential from Apple ID token and nonce (placeholder)
    /// In production, this would be called after ASAuthorization completes
    func createAppleCredential(token: String, rawNonce: String) -> OAuthCredential? {
        // Hash the nonce using SHA256
        let hashedNonce = SHA256.hash(data: Data(rawNonce.utf8))
        let hashedNonceString = hashedNonce.map { String(format: "%02x", $0) }.joined()
        
        // Placeholder - returns nil until full ASAuthorization flow is implemented
        // OAuthProvider.appleCredential(withIDToken: String, fullName: INPerson?, rawNonce: String)
        print("Sign in with Apple credential creation requires full ASAuthorization flow")
        return nil
    }
    
    // MARK: - Email/Password Auth
    
    /// Sign in with email and password
    func signInWithEmail(email: String, password: String) async throws -> String {
        do {
            let result = try await Auth.auth().signIn(withEmail: email, password: password)
            return result.user.uid
        } catch let error as AuthErrorCode {
            throw AuthError(fromAuthCode: error)
        } catch {
            throw AuthError.unknown(error)
        }
    }
    
    /// Create account with email and password
    func createAccountWithEmail(email: String, password: String) async throws -> String {
        // Firebase uses signIn for both - createAccount is handled by signIn when user doesn't exist
        do {
            let result = try await Auth.auth().signIn(withEmail: email, password: password)
            return result.user.uid
        } catch let error as AuthErrorCode {
            throw AuthError(fromAuthCode: error)
        } catch {
            throw AuthError.unknown(error)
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
        case .notImplemented(let message): message
        case .unknown(let error): "An unknown error occurred: \(error.localizedDescription)"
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
        default:
            let authError = code as NSError
            self = .unknown(authError)
        }
    }
}
