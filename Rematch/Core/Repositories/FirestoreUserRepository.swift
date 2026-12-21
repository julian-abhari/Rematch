//
//  FirestoreUserRepository.swift
//  Rematch
//
//  Firestore implementation of UserRepository for M1+
//

import Foundation
import FirebaseCore
import FirebaseFirestore
import FirebaseAuth

/// Firestore implementation of UserRepository
final class FirestoreUserRepository: UserRepository {
    private let db = Firestore.firestore()
    
    init() {}
    
    // MARK: - User CRUD
    
    func getUser(uid: String) async throws -> User {
        let doc = try await db.collection("users").document(uid).getDocument()
        
        guard doc.exists else {
            throw UserRepositoryError.notFound(uid)
        }
        
        var user = try doc.data(as: User.self)
        user.id = doc.documentID // Map Firestore document ID to model id
        return user
    }
    
    func updateUser(_ user: User) async throws {
        let data = try Firestore.Encoder().encode(user)
        // Don't overwrite the id - use server timestamp for updatedAt if needed
        try await db.collection("users").document(user.id).setData(data, merge: true)
    }
    
    /// Claim a user tag in a transaction (M1)
    func claimUserTag(uid: String, displayName: String, userTag: String, avatar: AvatarConfig) async throws {
        let tagLower = userTag.lowercased()
        
        try await db.runTransaction { (transaction, errorPointer) -> Any? in
            let usernamesDocRef = self.db.collection("usernames").document(tagLower)
            let usersDocRef = self.db.collection("users").document(uid)
            
            // Check if tag is taken
            do {
                let usernamesDoc = try transaction.getDocument(usernamesDocRef)
                if usernamesDoc.exists {
                    errorPointer?.pointee = NSError(
                        domain: "UserRepository",
                        code: 1001,
                        userInfo: [NSLocalizedDescriptionKey: "User tag already taken"]
                    )
                    return nil
                }
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
            
            // Create user document
            let user = User(
                id: uid,
                displayName: displayName,
                userTag: userTag,
                avatar: avatar,
                onboardingComplete: true,
                createdAt: Date()
            )
            
            // Encode user data (catch any encoding errors)
            let userData: [String: Any]
            do {
                userData = try Firestore.Encoder().encode(user)
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
            
            // Set user data (catch any errors)
            do {
                try transaction.setData(userData, forDocument: usersDocRef)
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
            
            // Create username lock document
            do {
                try transaction.setData(["uid": uid], forDocument: usernamesDocRef)
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
            
            return nil
        }
    }
    
    /// Check if a user tag is available
    func isUserTagAvailable(_ userTag: String) async throws -> Bool {
        let tagLower = userTag.lowercased()
        let doc = try await db.collection("usernames").document(tagLower).getDocument()
        return !doc.exists
    }
    
    /// Get user by tag (M1)
    func getUserByTag(_ userTag: String) async throws -> User? {
        let tagLower = userTag.lowercased()
        
        // Get the uid from usernames collection
        let usernameDoc = try await db.collection("usernames").document(tagLower).getDocument()
        guard usernameDoc.exists,
              let data = usernameDoc.data(),
              let uid = data["uid"] as? String else {
            return nil
        }
        
        // Get the user document
        return try await getUser(uid: uid)
    }
    
    /// Delete user account (Firestore cleanup + usernames lock removal)
    func deleteUser(uid: String) async throws {
        // Get user document first to get the userTag
        let user = try await getUser(uid: uid)
        
        // Delete in a transaction to ensure consistency
        try await db.runTransaction { (transaction, errorPointer) -> Any? in
            let userDocRef = self.db.collection("users").document(uid)
            let usernamesDocRef = self.db.collection("usernames").document(user.userTag.lowercased())
            
            // Delete user document
            do {
                try transaction.deleteDocument(userDocRef)
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
            
            // Delete username lock document
            do {
                try transaction.deleteDocument(usernamesDocRef)
            } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
            
            return nil
        }
    }
    
    /// Observe user changes (for real-time updates)
    func observeUser(uid: String) -> AsyncStream<User> {
        AsyncStream { continuation in
            let listener = db.collection("users").document(uid)
                .addSnapshotListener { snapshot, error in
                    if let error = error {
                        print("Error observing user \(uid): \(error)")
                        continuation.finish()
                        return
                    }
                    
                    guard let snapshot = snapshot, snapshot.exists else {
                        continuation.finish()
                        return
                    }
                    
                    do {
                        var user = try snapshot.data(as: User.self)
                        user.id = snapshot.documentID
                        continuation.yield(user)
                    } catch {
                        print("Error decoding user \(uid): \(error)")
                    }
                }
            
            // Cancel listener when stream finishes
            continuation.onTermination = { _ in
                listener.remove()
            }
        }
    }
}
