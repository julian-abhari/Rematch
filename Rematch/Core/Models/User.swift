//
//  User.swift
//  Rematch
//
//  User profile model for Firestore
//

import Foundation
// Note: @DocumentID is from FirebaseFirestore, but we use plain String id for portability

/// User profile stored in Firestore
struct User: Codable, Identifiable {
    var id: String
    
    var displayName: String
    var userTag: String
    var userTagLower: String
    var avatar: AvatarConfig
    var friendIds: [String]
    var onboardingComplete: Bool
    var createdAt: Date
    
    init(
        id: String = "",
        displayName: String,
        userTag: String,
        avatar: AvatarConfig = AvatarConfig(),
        friendIds: [String] = [],
        onboardingComplete: Bool = false,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.displayName = displayName
        self.userTag = userTag
        self.userTagLower = userTag.lowercased()
        self.avatar = avatar
        self.friendIds = friendIds
        self.onboardingComplete = onboardingComplete
        self.createdAt = createdAt
    }
}
