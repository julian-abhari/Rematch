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
    
    /// Friend requests the user sent that are still pending (newest first).
    func getOutgoingRequests(uid: String) async throws -> [FriendRequest]
    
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
    
    /// Mirror accepted friend requests into `friendIds`, in both directions: requests the user sent that
    /// were accepted, and requests the user accepted whose own `friendIds` write never landed.
    /// Call on launch / when Home loads, not only when the Friends screen opens.
    func mirrorFriendRequests(uid: String) async throws
    
    /// Remove a friend on BOTH sides (each loses the other from `friendIds`) and clear the request
    /// docs between them so they can add each other again later.
    func unfriend(uid: String, friendUid: String) async throws
}
