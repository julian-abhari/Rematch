//
//  AuthState.swift
//  Rematch
//
//  Authentication state management (scaffold for M1)
//

import Foundation
import Observation

/// Auth state enum
enum AuthStateStatus {
    case signedOut
    case signedIn(uid: String)
}

/// Global auth state observable by the app
@Observable
final class AuthState {
    static let shared = AuthState()
    
    var status: AuthStateStatus = .signedOut
    
    private init() {}
    
    /// Sign in (TODO: M1 implementation)
    func signIn() async throws {
        // TODO(M1): Implement Firebase Auth (Apple + email/password)
        throw NSError(domain: "Rematch", code: 101, userInfo: [NSLocalizedDescriptionKey: "TODO(M1): Sign in not implemented"])
    }
    
    /// Sign out (TODO: M1 implementation)
    func signOut() async throws {
        // TODO(M1): Implement Firebase Auth sign out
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
