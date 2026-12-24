//
//  InMemoryUserRepository.swift
//  Rematch
//
//  In-memory implementation of UserRepository for previews and tests
//

import Foundation

/// In-memory user repository with realistic seed data
final class InMemoryUserRepository: UserRepository {
    private var users: [String: User] = [:]
    private var userTags: [String: String] = [:] // tagLower -> uid
    
    init() {
        seedData()
    }
    
    private func seedData() {
        // Same cast as InMemoryFriendRepository / InMemoryAuthProvider: Alice (me), Bob, Charlie
        let cast: [(String, String, String, AvatarConfig)] = [
            ("user_raptor_001", "Alice", "alice", .dressed("trex", "🎩", "🕶️")),
            ("user_tricera_002", "Bob", "bob", .dressed("triceratops", "👑")),
            ("user_trex_003", "Charlie", "charlie", .dressed("raptor", "🎧", "🧣")),
            ("user_ptero_004", "Dana", "dana", AvatarConfig()), // no dino chosen: initials fallback
        ]
        for (id, name, tag, avatar) in cast {
            let user = User(
                id: id,
                displayName: name,
                userTag: tag,
                avatar: avatar,
                friendIds: id == "user_raptor_001" ? ["user_tricera_002", "user_trex_003"] : (id == "user_ptero_004" ? [] : ["user_raptor_001"]),
                onboardingComplete: true,
                createdAt: Date().addingTimeInterval(-86400 * 30)
            )
            users[id] = user
            userTags[tag] = id
        }
    }
    
    func getUser(uid: String) async throws -> User {
        guard let user = users[uid] else {
            throw UserRepositoryError.notFound(uid)
        }
        return user
    }
    
    func isAdmin(uid: String) async -> Bool {
        DebugLaunch.has("-admin")
    }

    func updateUser(_ user: User) async throws {
        users[user.id] = user
    }
    
    func updateAvatar(uid: String, avatar: AvatarConfig) async throws {
        guard var user = users[uid] else { throw UserRepositoryError.notFound(uid) }
        user.avatar = avatar.sanitized()
        users[uid] = user
    }
    
    func claimUserTag(uid: String, displayName: String, userTag: String, avatar: AvatarConfig) async throws {
        let tagLower = userTag.lowercased()
        if userTags[tagLower] != nil {
            throw UserRepositoryError.tagTaken(userTag)
        }
        
        let user = User(
            id: uid,
            displayName: displayName,
            userTag: userTag,
            avatar: avatar.sanitized(),
            onboardingComplete: true,
            createdAt: Date()
        )
        
        users[uid] = user
        userTags[tagLower] = uid
    }
    
    func isUserTagAvailable(_ userTag: String) async throws -> Bool {
        return userTags[userTag.lowercased()] == nil
    }
    
    func getUserByTag(_ userTag: String) async throws -> User? {
        guard let uid = userTags[userTag.lowercased()] else { return nil }
        return users[uid]
    }
    
    func deleteUser(uid: String) async throws {
        guard let user = users[uid] else { return }
        
        // Remove from users
        users.removeValue(forKey: uid)
        
        // Remove from userTags
        userTags.removeValue(forKey: user.userTag.lowercased())
    }
    
    func observeUser(uid: String) -> AsyncStream<User> {
        AsyncStream { continuation in
            Task {
                if let user = try? await self.getUser(uid: uid) {
                    continuation.yield(user)
                }
                continuation.finish()
            }
        }
    }
}

enum UserRepositoryError: Error {
    case notFound(String)
    case tagTaken(String)
}
