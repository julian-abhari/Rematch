//
//  FriendRepository.swift
//  Rematch
//
//  Friend request and friendship operations protocol
//

import Foundation

/// Repository for friend-related operations
protocol FriendRepository {
    /// Send a friend request to another user
    func sendFriendRequest(fromUid: String, toUserTag: String) async throws
    
    /// Get pending friend requests for a user
    func getPendingRequests(uid: String) async throws -> [FriendRequest]
    
    /// Accept a friend request (updates both users' friendIds)
    func acceptFriendRequest(requestId: String) async throws
    
    /// Decline a friend request
    func declineFriendRequest(requestId: String) async throws
    
    /// Get current user's friends list
    func getFriends(uid: String) async throws -> [User]
    
    /// Check if two users are friends
    func areFriends(uid1: String, uid2: String) async throws -> Bool
    
    /// Listen to friend requests (live updates)
    func observeFriendRequests(uid: String) -> AsyncStream<[FriendRequest]>
    
    /// Listen to friends list changes (live updates)
    func observeFriends(uid: String) -> AsyncStream<[User]>
    
    /// Mirror friend requests on app launch (sync accepted requests where user was the requester)
    func mirrorFriendRequests(uid: String) async throws
}
