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
    
    func isAdmin(uid: String) async -> Bool {
        guard !uid.isEmpty else { return false }
        let doc = try? await db.collection("users").document(uid).getDocument()
        return doc?.data()?["role"] as? String == "admin"
    }

    func updateUser(_ user: User) async throws {
        var data = try Firestore.Encoder().encode(user)
        // `friendIds` is owned by the friend flows (accept / mirror / unfriend). A profile edit that
        // carries a stale local copy would silently drop friends (the rules allow shrinking), so it is
        // never part of a profile write. `userTag`/`userTagLower` are immutable (the usernames lock
        // points at them; the rules reject changes).
        data.removeValue(forKey: "friendIds")
        data.removeValue(forKey: "userTag")
        data.removeValue(forKey: "userTagLower")
        try await db.collection("users").document(user.id).setData(data, merge: true)
    }
    
    /// Replaces the whole `avatar` map (drops legacy species/outfit fields) and nothing else.
    func updateAvatar(uid: String, avatar: AvatarConfig) async throws {
        let data = try Firestore.Encoder().encode(avatar.sanitized())
        try await db.collection("users").document(uid).updateData(["avatar": data])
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
                avatar: avatar.sanitized(),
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
    
    /// Delete user account (Firestore cleanup + usernames lock removal).
    ///
    /// Best-effort cleanup first (each step may fail without blocking deletion), then ONE transaction that
    /// deletes the user doc and the tag lock together (the rules only release a lock together with its
    /// user doc):
    /// - remove me from every friend's `friendIds` (a user may remove only themselves from another's list)
    /// - delete friend requests I can delete (all I received; the ones I sent unless they were declined)
    /// - delete my private library (`users/{uid}/games`)
    /// Works even when the user doc is already gone (then the lock is found by `uid`).
    func deleteUser(uid: String) async throws {
        let userDocRef = db.collection("users").document(uid)
        let userSnapshot = try await userDocRef.getDocument()
        
        // Tag lock: from the profile, or (profile missing) by querying the lock that points at this uid
        var lockRefs: [DocumentReference] = []
        if let tag = userSnapshot.data()?["userTag"] as? String {
            lockRefs.append(db.collection("usernames").document(tag.lowercased()))
        } else {
            let locks = try await db.collection("usernames").whereField("uid", isEqualTo: uid).getDocuments()
            lockRefs = locks.documents.map { $0.reference }
        }
        
        // 1) friends: remove myself from their lists (skip those that do not list me)
        let friendUids = (userSnapshot.data()?["friendIds"] as? [String]) ?? []
        for friendUid in friendUids {
            if let friendDoc = try? await db.collection("users").document(friendUid).getDocument(),
               let theirs = friendDoc.data()?["friendIds"] as? [String], theirs.contains(uid) {
                try? await db.collection("users").document(friendUid).updateData([
                    "friendIds": FieldValue.arrayRemove([uid])
                ])
            }
        }
        
        // 2) friend requests
        if let received = try? await db.collection("friendRequests").whereField("toUid", isEqualTo: uid).getDocuments() {
            for doc in received.documents { try? await doc.reference.delete() }
        }
        if let sent = try? await db.collection("friendRequests").whereField("fromUid", isEqualTo: uid).getDocuments() {
            for doc in sent.documents where (doc.data()["status"] as? String) != "declined" {
                try? await doc.reference.delete()
            }
        }
        
        // 3) private library
        if let library = try? await userDocRef.collection("games").getDocuments() {
            for doc in library.documents { try? await doc.reference.delete() }
        }
        
        // 4) user doc + lock, atomically
        let batch = db.batch()
        batch.deleteDocument(userDocRef)
        for lock in lockRefs { batch.deleteDocument(lock) }
        try await batch.commit()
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
