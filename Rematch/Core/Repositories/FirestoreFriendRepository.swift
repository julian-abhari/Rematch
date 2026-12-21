//
//  FirestoreFriendRepository.swift
//  Rematch
//
//  Firestore implementation of FriendRepository for M1+
//

import Foundation
import FirebaseCore
import FirebaseFirestore

/// Firestore implementation of FriendRepository
final class FirestoreFriendRepository: FriendRepository {
    private let db = Firestore.firestore()
    
    init() {}
    
    // MARK: - Friend Requests
    
    /// Send a friend request (M1)
    func sendFriendRequest(fromUid: String, toUserTag: String) async throws {
        // Look up the target user by tag
        guard let toUid = try await getUserUidByTag(toUserTag) else {
            throw FriendRepositoryError.userNotFound(toUserTag)
        }
        
        guard fromUid != toUid else {
            throw FriendRepositoryError.cannotAddSelf
        }
        
        let requestId = "\(fromUid)_\(toUid)"
        
        // Check if request already exists
        let existingRequest = try await db.collection("friendRequests").document(requestId).getDocument()
        if existingRequest.exists {
            throw FriendRepositoryError.requestAlreadyExists
        }
        
        // Check if already friends (both directions)
        let fromDoc = try await db.collection("users").document(fromUid).getDocument()
        if let fromData = fromDoc.data(),
           let friendIds = fromData["friendIds"] as? [String],
           friendIds.contains(toUid) {
            throw FriendRepositoryError.alreadyFriends
        }
        
        // Create friend request
        let request = FriendRequest(
            id: requestId,
            fromUid: fromUid,
            toUid: toUid,
            status: .pending,
            createdAt: Date()
        )
        
        let data = try Firestore.Encoder().encode(request)
        try await db.collection("friendRequests").document(requestId).setData(data)
    }
    
    /// Get pending friend requests for a user (M1)
    func getPendingRequests(uid: String) async throws -> [FriendRequest] {
        let snapshot = try await db.collection("friendRequests")
            .whereField("toUid", isEqualTo: uid)
            .whereField("status", isEqualTo: "pending")
            .order(by: "createdAt", descending: true)
            .getDocuments()
        
        return snapshot.documents.compactMap { doc -> FriendRequest? in
            do {
                var request = try doc.data(as: FriendRequest.self)
                request.id = doc.documentID
                return request
            } catch {
                print("Error decoding friend request: \(error)")
                return nil
            }
        }
    }
    
    /// Accept a friend request (M1) - accepter writes to their own friendIds
    func acceptFriendRequest(requestId: String) async throws {
        let requestDoc = try await db.collection("friendRequests").document(requestId).getDocument()
        guard requestDoc.exists else {
            throw FriendRepositoryError.requestNotFound
        }
        
        let data = requestDoc.data()!
        guard let fromUid = data["fromUid"] as? String,
              let toUid = data["toUid"] as? String,
              let status = data["status"] as? String,
              status == "pending" else {
            throw FriendRepositoryError.invalidRequestState
        }
        
        // Update request status
        try await db.collection("friendRequests").document(requestId).updateData([
            "status": "accepted"
        ])
        
        // Accepter (toUid) writes to their own friendIds
        try await db.collection("users").document(toUid).updateData([
            "friendIds": FieldValue.arrayUnion([fromUid])
        ])
        
        // Note: Requester's friendIds will be mirrored on their next launch (v1)
        // A Cloud Function can handle this instantly later
    }
    
    /// Decline a friend request (M1)
    func declineFriendRequest(requestId: String) async throws {
        try await db.collection("friendRequests").document(requestId).updateData([
            "status": "declined"
        ])
    }
    
    /// Get friends list (M1) - reads from user's friendIds array
    func getFriends(uid: String) async throws -> [User] {
        // Get user document to fetch friendIds
        let userDoc = try await db.collection("users").document(uid).getDocument()
        guard let userData = userDoc.data(),
              let friendUids = userData["friendIds"] as? [String] else {
            return []
        }
        
        // Fetch all friend users
        guard !friendUids.isEmpty else { return [] }
        
        var friends: [User] = []
        for friendUid in friendUids {
            do {
                let doc = try await db.collection("users").document(friendUid).getDocument()
                if doc.exists {
                    var friend = try doc.data(as: User.self)
                    friend.id = doc.documentID
                    friends.append(friend)
                }
            } catch {
                print("Error fetching friend \(friendUid): \(error)")
            }
        }
        
        return friends
    }
    
    /// Check if two users are friends (M1)
    func areFriends(uid1: String, uid2: String) async throws -> Bool {
        // Check uid1's friendIds for uid2 (more efficient than fetching all friends)
        let doc = try await db.collection("users").document(uid1).getDocument()
        guard let data = doc.data(),
              let friendIds = data["friendIds"] as? [String] else {
            return false
        }
        
        return friendIds.contains(uid2)
    }
    
    /// Mirror friend requests (M1) - call on app launch to sync pending accepts
    func mirrorFriendRequests(uid: String) async throws {
        // Get all accepted requests where uid is the fromUid (we sent and they accepted)
        let snapshot = try await db.collection("friendRequests")
            .whereField("fromUid", isEqualTo: uid)
            .whereField("status", isEqualTo: "accepted")
            .getDocuments()
        
        // Get current user's friendIds
        let userDoc = try await db.collection("users").document(uid).getDocument()
        var currentFriendIds: [String] = []
        
        if let data = userDoc.data(),
           let friendIds = data["friendIds"] as? [String] {
            currentFriendIds = friendIds
        }
        
        // Find new friends to add
        var newFriendUids: [String] = []
        for doc in snapshot.documents {
            let data = doc.data()
            guard let toUid = data["toUid"] as? String else { continue }
            
            if !currentFriendIds.contains(toUid) {
                newFriendUids.append(toUid)
            }
        }
        
        // Add ONE friend per write: security rules only allow friendIds to grow by a single
        // uid at a time, and only when an accepted friendRequest exists with that uid.
        for friendUid in newFriendUids {
            try await db.collection("users").document(uid).updateData([
                "friendIds": FieldValue.arrayUnion([friendUid])
            ])
        }
    }
    
    // MARK: - Observables
    
    /// Observe pending friend requests (real-time)
    func observeFriendRequests(uid: String) -> AsyncStream<[FriendRequest]> {
        AsyncStream { continuation in
            let listener = db.collection("friendRequests")
                .whereField("toUid", isEqualTo: uid)
                .whereField("status", isEqualTo: "pending")
                .order(by: "createdAt", descending: true)
                .addSnapshotListener { snapshot, error in
                    if let error = error {
                        print("Error observing friend requests: \(error)")
                        continuation.finish()
                        return
                    }
                    
                    let requests = snapshot?.documents.compactMap { doc -> FriendRequest? in
                        do {
                            var request = try doc.data(as: FriendRequest.self)
                            request.id = doc.documentID
                            return request
                        } catch {
                            return nil
                        }
                    } ?? []
                    
                    continuation.yield(requests)
                }
            
            continuation.onTermination = { _ in
                // Listener auto-removes on termination
            }
        }
    }
    
    /// Observe friends list (real-time) - simplified version
    func observeFriends(uid: String) -> AsyncStream<[User]> {
        AsyncStream { continuation in
            // Initial load
            Task {
                if let friends = try? await self.getFriends(uid: uid) {
                    continuation.yield(friends)
                }
            }
            
            // Listen to user document changes
            let listener = db.collection("users").document(uid)
                .addSnapshotListener { snapshot, error in
                    guard let snapshot = snapshot,
                          let data = snapshot.data(),
                          let friendUids = data["friendIds"] as? [String] else {
                        continuation.yield([])
                        return
                    }
                    
                    // Fetch friends (simplified - in production would batch or use collection group)
                    Task {
                        var friends: [User] = []
                        for friendUid in friendUids {
                            do {
                                let doc = try await self.db.collection("users").document(friendUid).getDocument()
                                if doc.exists {
                                    var friend = try doc.data(as: User.self)
                                    friend.id = doc.documentID
                                    friends.append(friend)
                                }
                            } catch {}
                        }
                        continuation.yield(friends)
                    }
                }
            
            continuation.onTermination = { _ in
                listener.remove()
            }
        }
    }
    
    // MARK: - Helpers
    
    private func getUserUidByTag(_ userTag: String) async throws -> String? {
        let tagLower = userTag.lowercased()
        let doc = try await db.collection("usernames").document(tagLower).getDocument()
        
        guard doc.exists,
              let data = doc.data(),
              let uid = data["uid"] as? String else {
            return nil
        }
        
        return uid
    }
}

// MARK: - Friend Repository Errors

enum FriendRepositoryError: LocalizedError {
    case userNotFound(String)
    case requestAlreadyExists
    case alreadyFriends
    case requestNotFound
    case invalidRequestState
    case cannotAddSelf
    
    var errorDescription: String? {
        switch self {
        case .userNotFound(let tag): "User not found: \(tag)"
        case .requestAlreadyExists: "Friend request already exists"
        case .alreadyFriends: "Already friends with this user"
        case .requestNotFound: "Friend request not found"
        case .invalidRequestState: "Invalid friend request state"
        case .cannotAddSelf: "Cannot add yourself as a friend"
        }
    }
}
