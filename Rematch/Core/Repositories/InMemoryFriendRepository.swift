//
//  InMemoryFriendRepository.swift
//  Rematch
//
//  In-memory implementation of FriendRepository for previews and tests

import Foundation

/// Friend request errors for in-memory implementation
enum FriendRequestError: LocalizedError {
    case userNotFound
    case requestAlreadyExists
    case alreadyFriends
    case cannotAddSelf
    case requestNotFound
    case invalidRequestState
    
    var errorDescription: String? {
        switch self {
        case .userNotFound: "User not found"
        case .requestAlreadyExists: "Friend request already sent"
        case .alreadyFriends: "Already friends with this user"
        case .cannotAddSelf: "Cannot add yourself as a friend"
        case .requestNotFound: "Friend request not found"
        case .invalidRequestState: "Invalid friend request state"
        }
    }
}

/// In-memory friend repository with realistic seed data
final class InMemoryFriendRepository: FriendRepository {
    private var friendRequests: [String: FriendRequest] = [:]
    private var friendships: Set<String> = [] // Set of "uid1|uid2" sorted pairs
    private var users: [String: User] = [:] // User tag -> User mapping
    private var respondedAt: [String: Date] = [:] // requestId -> when it was accepted/declined
    /// A declined request can be re-sent by the sender once this long has passed (matches firestore.rules)
    private let resendCooldown: TimeInterval = 24 * 60 * 60
    
    init() {
        seedData()
    }
    
    private func seedData() {
        // Pre-seed demo users with proper tags
        let alice = User(
            id: "user_raptor_001",
            displayName: "Alice",
            userTag: "alice",
            avatar: AvatarConfig(),
            friendIds: ["user_tricera_002"],
            onboardingComplete: true,
            createdAt: Date()
        )
        
        let bob = User(
            id: "user_tricera_002",
            displayName: "Bob",
            userTag: "bob",
            avatar: AvatarConfig(),
            friendIds: ["user_raptor_001"],
            onboardingComplete: true,
            createdAt: Date()
        )
        
        let charlie = User(
            id: "user_trex_003",
            displayName: "Charlie",
            userTag: "charlie",
            avatar: AvatarConfig(),
            friendIds: ["user_raptor_001"],
            onboardingComplete: true,
            createdAt: Date()
        )
        
        let dana = User(
            id: "user_ptero_004",
            displayName: "Dana",
            userTag: "dana",
            avatar: AvatarConfig(species: .pterodactyl, outfit: "party hat", expression: .happy, colorway: "purple"),
            friendIds: [],
            onboardingComplete: true,
            createdAt: Date()
        )
        users["dana"] = dana
        // Seed one pending request (Dana -> Alice) so the accept flow is demoable
        friendRequests["user_ptero_004_user_raptor_001"] = FriendRequest(
            id: "user_ptero_004_user_raptor_001",
            fromUid: "user_ptero_004",
            toUid: "user_raptor_001",
            status: .pending,
            createdAt: Date().addingTimeInterval(-3600)
        )

        users["alice"] = alice
        users["bob"] = bob
        users["charlie"] = charlie
        
        // Pre-seed friendship between alice and bob
        friendships.insert(sortFriendship(["user_raptor_001", "user_tricera_002"]))
        friendships.insert(sortFriendship(["user_raptor_001", "user_trex_003"]))
    }
    
    private func sortFriendship(_ uids: [String]) -> String {
        uids.sorted().joined(separator: "|")
    }
    
    func sendFriendRequest(fromUid: String, toUserTag: String) async throws {
        let trimmedTag = toUserTag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        
        // Strip leading @ if present
        let tagWithoutAt = trimmedTag.hasPrefix("@") ? String(trimmedTag.dropFirst()) : trimmedTag
        
        guard let toUser = users[tagWithoutAt] else {
            throw FriendRequestError.userNotFound
        }
        
        let toUid = toUser.id
        
        // Validate: cannot add self
        guard fromUid != toUid else {
            throw FriendRequestError.cannotAddSelf
        }
        
        let requestId = "\(fromUid)_\(toUid)"
        
        // Check if request already exists (pending/accepted always block; a declined one only within
        // the cooldown, like the Firestore rules)
        if let prior = friendRequests[requestId] {
            let cooledDown = prior.status == .declined
                && Date().timeIntervalSince(respondedAt[requestId] ?? .distantPast) > resendCooldown
            guard cooledDown else {
                throw FriendRequestError.requestAlreadyExists
            }
        }
        
        // Check if already friends
        let friendshipKey = sortFriendship([fromUid, toUid])
        guard !friendships.contains(friendshipKey) else {
            throw FriendRequestError.alreadyFriends
        }
        
        let request = FriendRequest(
            id: requestId,
            fromUid: fromUid,
            toUid: toUid,
            status: .pending,
            createdAt: Date()
        )
        
        friendRequests[requestId] = request
        respondedAt.removeValue(forKey: requestId)
    }
    
    func getPendingRequests(uid: String) async throws -> [FriendRequest] {
        friendRequests.values.filter { $0.toUid == uid && $0.status == .pending }
    }
    
    func getOutgoingRequests(uid: String) async throws -> [FriendRequest] {
        friendRequests.values.filter { $0.fromUid == uid && $0.status == .pending }.sorted { $0.createdAt > $1.createdAt }
    }
    
    func acceptFriendRequest(requestId: String) async throws {
        guard var request = friendRequests[requestId] else {
            throw FriendRequestError.requestNotFound
        }
        
        guard request.status == .pending else {
            throw FriendRequestError.invalidRequestState
        }
        
        // Update status
        request.status = .accepted
        friendRequests[requestId] = request
        respondedAt[requestId] = Date()
        
        // Create friendship pair (both directions)
        friendships.insert(sortFriendship([request.fromUid, request.toUid]))
    }
    
    func declineFriendRequest(requestId: String) async throws {
        guard var request = friendRequests[requestId] else { return }
        request.status = .declined
        friendRequests[requestId] = request
        respondedAt[requestId] = Date()
    }
    
    func getFriends(uid: String) async throws -> [User] {
        // Find all friendship keys containing this uid
        // Keys are "uidA_uidB" and uids themselves contain underscores, so strip by prefix/suffix.
        let friendUids = friendships.compactMap { key -> String? in
            let parts = key.components(separatedBy: "|")
            if parts.first == uid { return parts.last }
            if parts.last == uid { return parts.first }
            return nil
        }
        
        // Return user objects for friend uids
        return friendUids.compactMap { fid in users.values.first { $0.id == fid } }
            .sorted { $0.displayName < $1.displayName }
    }
    
    func areFriends(uid1: String, uid2: String) async throws -> Bool {
        friendships.contains(sortFriendship([uid1, uid2]))
    }
    
    /// Search user by tag (for friend search)
    func searchUser(byTag tag: String) -> User? {
        let trimmedTag = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tagWithoutAt = trimmedTag.hasPrefix("@") ? String(trimmedTag.dropFirst()) : trimmedTag
        return users[tagWithoutAt]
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
    
    func unfriend(uid: String, friendUid: String) async throws {
        friendships.remove(sortFriendship([uid, friendUid]))
        // Clear the request docs between the two, like the Firestore batch (so they can re-add later).
        // A request the other side declined stays: a sender cannot delete it.
        for id in ["\(uid)_\(friendUid)", "\(friendUid)_\(uid)"] {
            guard let request = friendRequests[id] else { continue }
            if request.fromUid == uid && request.status == .declined { continue }
            friendRequests.removeValue(forKey: id)
            respondedAt.removeValue(forKey: id)
        }
    }
}
