//
//  FriendRequest.swift
//  Rematch
//
//  Friend request model for Firestore
//

import Foundation

/// Friend request stored in Firestore
struct FriendRequest: Codable, Identifiable {
    var id: String
    
    var fromUid: String
    var toUid: String
    var status: FriendRequestStatus
    var createdAt: Date
    
    enum FriendRequestStatus: String, Codable {
        case pending
        case accepted
        case declined
        
        var displayName: String {
            switch self {
            case .pending: "Pending"
            case .accepted: "Accepted"
            case .declined: "Declined"
            }
        }
    }
    
    init(
        id: String = "",
        fromUid: String,
        toUid: String,
        status: FriendRequestStatus = .pending,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.fromUid = fromUid
        self.toUid = toUid
        self.status = status
        self.createdAt = createdAt
    }
}
