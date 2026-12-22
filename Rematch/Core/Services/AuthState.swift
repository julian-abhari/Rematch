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
