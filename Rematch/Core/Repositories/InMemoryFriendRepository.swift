//
//  InMemoryFriendRepository.swift
//  Rematch
//
//  In-memory implementation of FriendRepository for previews and tests
//

import Foundation

/// In-memory friend repository with realistic seed data
final class InMemoryFriendRepository: FriendRepository {
    private var friendRequests: [String: FriendRequest] = [:]
    private var friendships: [[String]] = [] // Array of [uid1, uid2] pairs
    
    init() {
        seedData()
    }
    
    private func seedData() {
        // Pre-seed a friendship between demo users
        let user1Id = "user_raptor_001"
        let user2Id = "user_tricera_001"
        
        // Create friendship pair
        friendships.append([user1Id, user2Id])
    }
    
    func sendFriendRequest(fromUid: String, toUserTag: String) async throws {
        let toUid = "user_tricera_001" // Simplified for demo
        let requestId = "\(fromUid)_\(toUid)"
        let request = FriendRequest(
            id: requestId,
            fromUid: fromUid,
            toUid: toUid,
            status: .pending,
            createdAt: Date()
        )
        
        friendRequests[requestId] = request
    }
    
    func getPendingRequests(uid: String) async throws -> [FriendRequest] {
        friendRequests.values.filter { $0.toUid == uid && $0.status == .pending }
    }
    
    func acceptFriendRequest(requestId: String) async throws {
        guard var request = friendRequests[requestId] else { return }
        
        // Update status
        request.status = .accepted
        friendRequests[requestId] = request
        
        // Create friendship pair (both directions)
        friendships.append([request.fromUid, request.toUid])
    }
    
    func declineFriendRequest(requestId: String) async throws {
        guard var request = friendRequests[requestId] else { return }
        request.status = .declined
        friendRequests[requestId] = request
    }
    
    func getFriends(uid: String) async throws -> [User] {
        // Simplified - would need UserRepository in real impl
        []
    }
    
    func areFriends(uid1: String, uid2: String) async throws -> Bool {
        friendships.contains { pair in
            pair.contains(uid1) && pair.contains(uid2)
        }
    }
    
    func observeFriendRequests(uid: String) -> AsyncStream<[FriendRequest]> {
        AsyncStream { continuation in
            Task {
                if let requests = try? await self.getPendingRequests(uid: uid) {
                    continuation.yield(requests)
                }
                continuation.finish()
            }
        }
    }
    
    func observeFriends(uid: String) -> AsyncStream<[User]> {
        AsyncStream { continuation in
            Task {
                if let friends = try? await self.getFriends(uid: uid) {
                    continuation.yield(friends)
                }
                continuation.finish()
            }
        }
    }
    
    func mirrorFriendRequests(uid: String) async throws {
        // In-memory repo doesn't need mirroring - state is already consistent
    }
}
