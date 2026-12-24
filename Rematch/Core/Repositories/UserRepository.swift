//
//  UserRepository.swift
//  Rematch
//
//  User profile repository protocol
//

import Foundation

/// Repository for user profile operations
protocol UserRepository {
    /// Fetch current user's profile
    func getUser(uid: String) async throws -> User
    
    /// Update user profile
    func updateUser(_ user: User) async throws
    
    /// Claim a unique user tag (transactional - fails if taken)
    func claimUserTag(uid: String, displayName: String, userTag: String, avatar: AvatarConfig) async throws
    
    /// Save only the avatar (dino + wearables) on `users/{uid}`. Leaves every other field untouched.
    func updateAvatar(uid: String, avatar: AvatarConfig) async throws
    
    /// Check if a user tag is available
    func isUserTagAvailable(_ userTag: String) async throws -> Bool
    
    /// Get user by tag (for friend lookup)
    func getUserByTag(_ userTag: String) async throws -> User?
    
    /// True when `users/{uid}.role` is "admin" (set by hand in the Firebase console).
    func isAdmin(uid: String) async -> Bool

    /// Delete user account (Firestore cleanup + usernames lock removal)
    func deleteUser(uid: String) async throws
    
    /// Listen to user profile changes (live updates)
    func observeUser(uid: String) -> AsyncStream<User>
}
