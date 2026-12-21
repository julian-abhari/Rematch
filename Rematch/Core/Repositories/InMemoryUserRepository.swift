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
        // Demo user 1: V. Locity (raptor)
        let user1 = User(
            id: "user_raptor_001",
            displayName: "V. Locity",
            userTag: "vlocity",
            avatar: AvatarConfig(
                species: .raptor,
                outfit: "sunglasses",
                expression: .smug,
                colorway: "green"
            ),
            onboardingComplete: true,
            createdAt: Date().addingTimeInterval(-86400 * 30)
        )
        
        // Demo user 2: Michael Ceratops (triceratops)
        let user2 = User(
            id: "user_tricera_001",
            displayName: "Michael Ceratops",
            userTag: "michael_ceratops",
            avatar: AvatarConfig(
                species: .triceratops,
                outfit: "party hat",
                expression: .shocked,
                colorway: "blue"
            ),
            onboardingComplete: true,
            createdAt: Date().addingTimeInterval(-86400 * 25)
        )
        
        users[user1.id] = user1
        users[user2.id] = user2
        userTags["vlocity"] = user1.id
        userTags["michael_ceratops"] = user2.id
    }
    
    func getUser(uid: String) async throws -> User {
        guard let user = users[uid] else {
            throw UserRepositoryError.notFound(uid)
        }
        return user
    }
    
    func updateUser(_ user: User) async throws {
        users[user.id] = user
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
            avatar: avatar,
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
