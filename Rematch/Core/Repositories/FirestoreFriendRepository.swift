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
    ///
    /// Rules-aware call sequence (see firebase-tests/core/signup-friends.test.js, which models it):
    /// 1. `usernames/{tag}` get (any signed-in user may read locks)
    /// 2. existing-request check is a QUERY on `fromUid == me && toUid == them`. It must NOT be a
    ///    `document(id).getDocument()`: the read rule dereferences `resource.data`, so a get() of a
    ///    request that does not exist yet is denied, which used to break every first request.
    /// 3. own profile read (already friends?)
    /// 4. `setData` on `friendRequests/{from_to}`. For a previously DECLINED request this same write
    ///    is the re-send; the rules accept it once 24h have passed since the decline.
    func sendFriendRequest(fromUid: String, toUserTag: String) async throws {
        // Look up the target user by tag
        guard let toUid = try await getUserUidByTag(toUserTag) else {
            throw FriendRepositoryError.userNotFound(toUserTag)
        }
        
        guard fromUid != toUid else {
            throw FriendRepositoryError.cannotAddSelf
        }
        
        let requestId = "\(fromUid)_\(toUid)"
        
        // Check if a request already exists (pending/accepted block; declined may be re-sent after the cooldown)
        let existing = try await db.collection("friendRequests")
            .whereField("fromUid", isEqualTo: fromUid)
            .whereField("toUid", isEqualTo: toUid)
            .getDocuments()
        if let prior = existing.documents.first, (prior.data()["status"] as? String) != "declined" {
            throw FriendRepositoryError.requestAlreadyExists
        }
        
        // Check if already friends
        let fromDoc = try await db.collection("users").document(fromUid).getDocument()
        if let fromData = fromDoc.data(),
           let friendIds = fromData["friendIds"] as? [String],
           friendIds.contains(toUid) {
            throw FriendRepositoryError.alreadyFriends
        }
        
        // Create friend request (or re-send a declined one)
        let request = FriendRequest(
            id: requestId,
            fromUid: fromUid,
            toUid: toUid,
            status: .pending,
            createdAt: Date()
        )
        
        let data = try Firestore.Encoder().encode(request)
        do {
            try await db.collection("friendRequests").document(requestId).setData(data)
        } catch let error as NSError where error.domain == FirestoreErrorDomain
                    && error.code == FirestoreErrorCode.Code.permissionDenied.rawValue
                    && !existing.documents.isEmpty {
            // Re-send of a declined request inside the 24h cooldown
            throw FriendRepositoryError.requestAlreadyExists
        }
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
    
    /// Pending requests the user sent. Two equality filters only (no composite index) and the read
    /// rule already allows `fromUid == me`; sorted client-side.
    func getOutgoingRequests(uid: String) async throws -> [FriendRequest] {
        let snapshot = try await db.collection("friendRequests")
            .whereField("fromUid", isEqualTo: uid)
            .whereField("status", isEqualTo: "pending")
            .getDocuments()
        return snapshot.documents.compactMap { doc -> FriendRequest? in
            guard var request = try? doc.data(as: FriendRequest.self) else { return nil }
            request.id = doc.documentID
            return request
        }.sorted { $0.createdAt > $1.createdAt }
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
            "status": "accepted",
            "respondedAt": FieldValue.serverTimestamp()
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
            "status": "declined",
            "respondedAt": FieldValue.serverTimestamp()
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
        
        // Fetch all friend users in parallel (order of friendIds is kept)
        guard !friendUids.isEmpty else { return [] }
        return await fetchUsers(friendUids)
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
    
    /// Mirror friend requests (M1) - call on app launch / when Home loads to sync accepted requests.
    /// Both directions: requests I sent that were accepted (sender side), and requests I received that I
    /// accepted but whose second write (my own `friendIds`) never landed, e.g. offline (accepter side).
    func mirrorFriendRequests(uid: String) async throws {
        async let sentSnapshot = db.collection("friendRequests")
            .whereField("fromUid", isEqualTo: uid)
            .whereField("status", isEqualTo: "accepted")
            .getDocuments()
        async let receivedSnapshot = db.collection("friendRequests")
            .whereField("toUid", isEqualTo: uid)
            .whereField("status", isEqualTo: "accepted")
            .getDocuments()
        async let userDocument = db.collection("users").document(uid).getDocument()
        let (sent, received, userDoc) = try await (sentSnapshot, receivedSnapshot, userDocument)
        
        let currentFriendIds = (userDoc.data()?["friendIds"] as? [String]) ?? []
        
        // Counterparts of accepted requests, in a stable order, without duplicates
        var counterparts: [String] = []
        for doc in sent.documents {
            if let other = doc.data()["toUid"] as? String { counterparts.append(other) }
        }
        for doc in received.documents {
            if let other = doc.data()["fromUid"] as? String { counterparts.append(other) }
        }
        var seen = Set(currentFriendIds)
        let newFriendUids = counterparts.filter { seen.insert($0).inserted }
        
        // Add ONE friend per write: security rules only allow friendIds to grow by a single
        // uid at a time, and only when an accepted friendRequest exists with that uid.
        for friendUid in newFriendUids {
            try await db.collection("users").document(uid).updateData([
                "friendIds": FieldValue.arrayUnion([friendUid])
            ])
        }
    }
    
    /// Unfriend (two-sided). Removes each from the other's `friendIds` and deletes the request
    /// docs between them, in ONE batch, so the ex-friend loses read access immediately and the stale
    /// accepted request cannot be used to re-add. Rules: a user may remove only THEMSELVES from
    /// someone else's `friendIds`; a sender may not delete a request the other side declined.
    func unfriend(uid: String, friendUid: String) async throws {
        async let sentSnapshot = db.collection("friendRequests")
            .whereField("fromUid", isEqualTo: uid)
            .whereField("toUid", isEqualTo: friendUid)
            .getDocuments()
        async let receivedSnapshot = db.collection("friendRequests")
            .whereField("fromUid", isEqualTo: friendUid)
            .whereField("toUid", isEqualTo: uid)
            .getDocuments()
        async let friendDocument = db.collection("users").document(friendUid).getDocument()
        let (sent, received, friendDoc) = try await (sentSnapshot, receivedSnapshot, friendDocument)
        
        let batch = db.batch()
        batch.updateData(["friendIds": FieldValue.arrayRemove([friendUid])],
                         forDocument: db.collection("users").document(uid))
        // The rules only let me remove myself from their list when I am in it (one-sided leftovers skip this)
        if let theirFriendIds = friendDoc.data()?["friendIds"] as? [String], theirFriendIds.contains(uid) {
            batch.updateData(["friendIds": FieldValue.arrayRemove([uid])],
                             forDocument: db.collection("users").document(friendUid))
        }
        for doc in sent.documents where (doc.data()["status"] as? String) != "declined" {
            batch.deleteDocument(doc.reference)
        }
        for doc in received.documents {
            batch.deleteDocument(doc.reference)
        }
        try await batch.commit()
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
                listener.remove()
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
                    
                    // Fetch friends in parallel
                    Task {
                        continuation.yield(await self.fetchUsers(friendUids))
                    }
                }
            
            continuation.onTermination = { _ in
                listener.remove()
            }
        }
    }
    
    // MARK: - Helpers
    
    /// Fetch user profiles for the given uids in parallel; missing/unreadable profiles are skipped,
    /// the order of `uids` is preserved.
    private func fetchUsers(_ uids: [String]) async -> [User] {
        let db = self.db
        return await withTaskGroup(of: (Int, User?).self) { group in
            for (index, friendUid) in uids.enumerated() {
                group.addTask {
                    do {
                        let doc = try await db.collection("users").document(friendUid).getDocument()
                        guard doc.exists else { return (index, nil) }
                        var friend = try doc.data(as: User.self)
                        friend.id = doc.documentID
                        return (index, friend)
                    } catch {
                        print("Error fetching friend \(friendUid): \(error)")
                        return (index, nil)
                    }
                }
            }
            var found: [(Int, User)] = []
            for await (index, user) in group {
                if let user { found.append((index, user)) }
            }
            return found.sorted { $0.0 < $1.0 }.map { $0.1 }
        }
    }
    
    private func getUserUidByTag(_ userTag: String) async throws -> String? {
        // Same normalization as the in-memory repository and onboarding: trim, drop a leading "@", lowercase
        var tagLower = userTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if tagLower.hasPrefix("@") { tagLower.removeFirst() }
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
