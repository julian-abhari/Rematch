//
//  FirestoreMatchRepository.swift
//  Rematch
//
//  Firestore implementation of MatchRepository (M2)
//

import Foundation
import FirebaseCore
import FirebaseFirestore

/// Holds a snapshot listener registered asynchronously so stream termination can remove it.
private final class ListenerBox: @unchecked Sendable {
    private let lock = NSLock()
    private var registration: ListenerRegistration?
    private var cancelled = false
    var task: Task<Void, Never>?

    func set(_ r: ListenerRegistration) {
        lock.lock(); defer { lock.unlock() }
        if cancelled { r.remove() } else { registration = r }
    }
    func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
        registration?.remove(); registration = nil
        task?.cancel()
    }
}

/// Firestore implementation of MatchRepository
final class FirestoreMatchRepository: MatchRepository {
    private let db = Firestore.firestore()
    private let tournamentMatchCoordinator = TournamentMatchCoordinator()
    
    init() {}
    
    // MARK: - Create
    
    @discardableResult
    func createMatch(_ match: Match) async throws -> String {
        var data = encodeMatch(match)
        data["createdAt"] = FieldValue.serverTimestamp()
        data["updatedAt"] = FieldValue.serverTimestamp()
        // Auto-generated document id (never document(""))
        let docRef = db.collection("matches").document()
        try await docRef.setData(data)

        // Recompute any tournament this match belongs to (query outside the transaction)
        var created = match
        created.id = docRef.documentID
        try await tournamentMatchCoordinator.updateTournamentOnMatchChange(match: created, isDelete: false)
        return docRef.documentID
    }
    
    // MARK: - Read
    
    func getMatch(id: String) async throws -> Match? {
        let doc = try await db.collection("matches").document(id).getDocument()
        
        guard doc.exists, let data = doc.data() else {
            return nil
        }
        
        return decodeMatch(data, docId: doc.documentID)
    }
    
    func getMatches(for uid: String) async throws -> [Match] {
        let snapshot = try await db.collection("matches")
            .whereField("participantIds", arrayContains: uid)
            .order(by: "playedAt", descending: true)
            .getDocuments()
        
        return snapshot.documents.compactMap { document in
            decodeMatch(document.data(), docId: document.documentID)
        }
    }
    
    func getMatches(for uid: String, gameId: String) async throws -> [Match] {
        let snapshot = try await db.collection("matches")
            .whereField("participantIds", arrayContains: uid)
            .whereField("gameId", isEqualTo: gameId)
            .order(by: "playedAt", descending: true)
            .getDocuments()
        
        return snapshot.documents.compactMap { document in
            decodeMatch(document.data(), docId: document.documentID)
        }
    }
    
    func getMatches(for uid: String, with friendUid: String) async throws -> [Match] {
        let snapshot = try await db.collection("matches")
            .whereField("participantIds", arrayContains: uid)
            .order(by: "playedAt", descending: true)
            .getDocuments()
        
        // Filter client-side to only matches that include the friend
        return snapshot.documents.compactMap { document in
            let data = document.data()
            guard let participantIds = data["participantIds"] as? [String],
                  participantIds.contains(friendUid) else {
                return nil
            }
            return self.decodeMatch(data, docId: document.documentID)
        }
    }
    
    func getMatches(forTournamentId tournamentId: String, round: Int) async throws -> [Match] {
        let snapshot = try await db.collection("matches")
            .whereField("tournamentId", isEqualTo: tournamentId)
            .whereField("tournamentRound", isEqualTo: round)
            .order(by: "playedAt", descending: true)
            .getDocuments()
        
        return snapshot.documents.compactMap { document in
            decodeMatch(document.data(), docId: document.documentID)
        }
    }
    
    func getFriendsFeed(for uid: String, limit: Int) async throws -> [Match] {
        // Get user's friendIds first
        let userDoc = try await db.collection("users").document(uid).getDocument()
        guard let friendIds = userDoc.data()?["friendIds"] as? [String] else {
            return []
        }
        
        // Query matches for friends (limit to first 30 friendIds as per DATA_MODEL.md)
        let friendIdsLimited = Array(friendIds.prefix(30))
        let snapshot = try await db.collection("matches")
            .whereField("participantIds", arrayContainsAny: friendIdsLimited)
            .order(by: "playedAt", descending: true)
            .limit(to: limit)
            .getDocuments()
        
        // Filter out matches where the user is a participant (client-side per DATA_MODEL.md)
        return snapshot.documents.compactMap { document in
            let data = document.data()
            guard let participantIds = data["participantIds"] as? [String],
                  !participantIds.contains(uid) else {
                return nil
            }
            return self.decodeMatch(data, docId: document.documentID)
        }
    }
    
    // MARK: - Update
    
    func updateMatch(_ match: Match) async throws {
        let docRef = db.collection("matches").document(match.id)
        
        // For updates, use updateData (not setData with merge) so we can clear fields
        // Only update non-nil/empty values to avoid overwriting with defaults
        var updates: [String: Any] = [:]
        
        let data = encodeMatch(match)
        
        // Update all top-level fields except timestamps (use server timestamps)
        for (key, value) in data where key != "createdAt" && key != "updatedAt" {
            updates[key] = value
        }
        
        // Optional fields the user cleared must be deleted, not left stale
        for key in ["gameId", "gameTitle", "description", "tournamentId", "tournamentRound"] where data[key] == nil {
            updates[key] = FieldValue.delete()
        }
        if data["media"] == nil { updates["media"] = FieldValue.delete() }
        // participantIds are immutable per rules: never send them on update
        updates.removeValue(forKey: "participantIds")
        updates["updatedAt"] = FieldValue.serverTimestamp()
        
        try await docRef.updateData(updates)

        try await tournamentMatchCoordinator.updateTournamentOnMatchChange(match: match, isDelete: false)
    }
    
    // MARK: - Delete
    
    func deleteMatch(id: String) async throws {
        // First fetch the match to get tournament info before deleting
        guard let match = try await getMatch(id: id) else {
            throw NSError(domain: "MatchRepository", code: 404, userInfo: [NSLocalizedDescriptionKey: "Match not found"])
        }
        
        let tournamentId = match.tournamentId
        let gameId = match.gameId
        
        // Delete the match document
        try await db.collection("matches").document(id).delete()
        
        // Wire tournament update on match deletion (Priority #1 from handoff)
        if let tid = tournamentId, let gid = gameId {
            // Create a minimal match for the coordinator (it will fetch all matches anyway)
            let deletedMatch = Match(
                id: id,
                participantIds: match.participantIds,
                participants: [],
                gameId: gid,
                mode: match.mode,
                result: MatchResult(type: .win, winnerUids: nil, progressPercent: nil, progressLabel: nil),
                createdBy: match.createdBy,
                createdAt: match.createdAt
            )
            try await tournamentMatchCoordinator.updateTournamentOnMatchChange(match: deletedMatch, isDelete: true)
        }
    }
    
    // MARK: - Observe
    
    func observeMatches(for uid: String) -> AsyncStream<[Match]> {
        AsyncStream { continuation in
            let listener = db.collection("matches")
                .whereField("participantIds", arrayContains: uid)
                .order(by: "playedAt", descending: true)
                .addSnapshotListener { snapshot, error in
                    if let error = error {
                        print("Error observing matches for \(uid): \(error)")
                        continuation.finish()
                        return
                    }
                    
                    let matches = snapshot?.documents.compactMap { document in
                        self.decodeMatch(document.data(), docId: document.documentID)
                    } ?? []
                    
                    continuation.yield(matches)
                }
            
            continuation.onTermination = { _ in
                listener.remove()
            }
        }
    }
    
    func observeFriendsFeed(for uid: String) -> AsyncStream<[Match]> {
        AsyncStream { continuation in
            // First get friendIds. The listener is attached asynchronously, so keep it in a box
            // that onTermination can reach (and remove it even if termination came first).
            let box = ListenerBox()
            continuation.onTermination = { _ in box.cancel() }
            let setup = Task {
                do {
                    let userDoc = try await db.collection("users").document(uid).getDocument()
                    guard let friendIds = userDoc.data()?["friendIds"] as? [String] else {
                        continuation.finish()
                        return
                    }
                    
                    let friendIdsLimited = Array(friendIds.prefix(30))
                    
                    if Task.isCancelled { return }
                    let listener = db.collection("matches")
                        .whereField("participantIds", arrayContainsAny: friendIdsLimited)
                        .order(by: "playedAt", descending: true)
                        .addSnapshotListener { snapshot, error in
                            if let error = error {
                                print("Error observing friends feed for \(uid): \(error)")
                                continuation.finish()
                                return
                            }
                            
                            let matches: [Match] = snapshot?.documents.compactMap { document in
                                let data = document.data()
                                guard let participantIds = data["participantIds"] as? [String],
                                      !participantIds.contains(uid) else {
                                    return nil
                                }
                                return self.decodeMatch(data, docId: document.documentID)
                            } ?? []
                            
                            continuation.yield(matches)
                        }
                    box.set(listener)
                } catch {
                    print("Error getting friendIds for feed observation: \(error)")
                    continuation.finish()
                }
            }
            box.task = setup
        }
    }
    
    // MARK: - Helper: Encode Match to Dictionary
    
    private func encodeMatch(_ match: Match) -> [String: Any] {
        var dict: [String: Any] = [
            "participantIds": match.participantIds,
            "participants": match.participants.map { participant -> [String: Any] in
                var p: [String: Any] = ["uid": participant.uid]
                if let score = participant.score {
                    p["score"] = score
                }
                return p
            },
            "mode": match.mode.rawValue,
            // Omit empty progress keys for non-progress matches
            "result": buildResultDict(match.result),
            "playedAt": match.playedAt,
            "createdBy": match.createdBy,
            "createdAt": match.createdAt,
            "updatedAt": match.updatedAt
        ]
        
        if let gameId = match.gameId {
            dict["gameId"] = gameId
        }
        if let gameTitle = match.gameTitle {
            dict["gameTitle"] = gameTitle
        }
        if let description = match.description {
            dict["description"] = description
        }
        if !match.media.isEmpty {
            dict["media"] = match.media.map { media -> [String: Any] in
                var m: [String: Any] = ["type": media.type.rawValue, "path": media.path]
                if let thumbPath = media.thumbPath {
                    m["thumbPath"] = thumbPath
                }
                return m
            }
        }
        if let tournamentId = match.tournamentId {
            dict["tournamentId"] = tournamentId
        }
        if let tournamentRound = match.tournamentRound {
            dict["tournamentRound"] = tournamentRound
        }
        
        return dict
    }
    
    /// Build result dictionary, omitting empty progress keys for non-progress matches
    private func buildResultDict(_ result: MatchResult) -> [String: Any] {
        var dict: [String: Any] = [
            "type": result.type.rawValue,
            "winnerUids": result.winnerUids ?? []
        ]
        
        // Only include progress fields for progress-type results
        if result.type == .progress {
            dict["progressPercent"] = result.progressPercent ?? 0
            dict["progressLabel"] = result.progressLabel ?? ""
        } else {
            // Omit progress keys for non-progress matches (versus win/draw, co-op win/loss)
            // This prevents writing progressPercent: 0 and progressLabel: "" for every match
        }
        
        return dict
    }
    
    // MARK: - Helper: Decode Dictionary to Match
    
    private func decodeMatch(_ data: [String: Any], docId: String) -> Match? {
        // Decode result
        guard let resultDict = data["result"] as? [String: Any],
              let typeRaw = resultDict["type"] as? String,
              let resultType = MatchResult.Kind(rawValue: typeRaw) else {
            return nil
        }
        
        // Decode winnerUids - handle both [String] and NSNumber arrays
        let winnerUids: [String]? = {
            if let uids = resultDict["winnerUids"] as? [String] {
                return uids
            } else if let uids = resultDict["winnerUids"] as? [NSNumber] {
                // Firestore sometimes returns NSNumber for integer-like strings
                return uids.map { "\($0)" }
            }
            return nil
        }()
        
        // Decode progressPercent - handle NSNumber/Int64
        let progressPercent: Int? = {
            if let percent = resultDict["progressPercent"] as? Int {
                return percent
            } else if let percent = resultDict["progressPercent"] as? NSNumber {
                return percent.intValue
            } else if let percent = resultDict["progressPercent"] as? Int64 {
                return Int(percent)
            }
            return nil
        }()
        
        let progressLabel = resultDict["progressLabel"] as? String
        
        let result = MatchResult(
            type: resultType,
            winnerUids: winnerUids,
            progressPercent: progressPercent,
            progressLabel: progressLabel
        )
        
        // Decode participants - handle score as NSNumber/Int64 too
        let participantData = data["participants"] as? [[String: Any]] ?? []
        let participants: [Participant] = participantData.compactMap { p in
            guard let uid = p["uid"] as? String else { return nil }
            // Handle score as Double, NSNumber, or Int
            let score: Double? = {
                if let s = p["score"] as? Double { return s }
                if let s = p["score"] as? NSNumber { return s.doubleValue }
                if let s = p["score"] as? Int { return Double(s) }
                return nil
            }()
            return Participant(uid: uid, score: score)
        }
        
        // Decode media
        let mediaData = data["media"] as? [[String: Any]] ?? []
        let media: [MediaItem] = mediaData.compactMap { m in
            guard let typeRaw = m["type"] as? String,
                  let mediaType = MediaItem.MediaType(rawValue: typeRaw),
                  let path = m["path"] as? String else { return nil }
            let thumbPath = m["thumbPath"] as? String
            return MediaItem(type: mediaType, path: path, thumbPath: thumbPath)
        }
        
        // Decode mode
        guard let modeRaw = data["mode"] as? String,
              let mode = GameMode(rawValue: modeRaw) else {
            return nil
        }
        
        // Decode dates - handle Firestore Timestamp
        let playedAt = decodeDate(data["playedAt"]) ?? Date()
        let createdAt = decodeDate(data["createdAt"]) ?? Date()
        let updatedAt = decodeDate(data["updatedAt"]) ?? Date()
        let createdBy = data["createdBy"] as? String ?? ""
        
        return Match(
            id: docId,
            participantIds: data["participantIds"] as? [String] ?? [],
            participants: participants,
            gameId: data["gameId"] as? String,
            gameTitle: data["gameTitle"] as? String,
            mode: mode,
            result: result,
            description: data["description"] as? String,
            media: media,
            tournamentId: data["tournamentId"] as? String,
            tournamentRound: decodeInt(data["tournamentRound"]),
            playedAt: playedAt,
            createdBy: createdBy,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
    
    // MARK: - Date/Number Decoding Helpers
    
    /// Decode Firestore Timestamp or Date to Swift Date
    private func decodeDate(_ value: Any?) -> Date? {
        guard let value = value else { return nil }
        
        if let date = value as? Date {
            return date
        } else if let timestamp = value as? Timestamp {
            return timestamp.dateValue()
        }
        
        return nil
    }
    
    /// Decode NSNumber/Int64 to Int
    private func decodeInt(_ value: Any?) -> Int? {
        guard let value = value else { return nil }
        
        if let int = value as? Int {
            return int
        } else if let number = value as? NSNumber {
            return number.intValue
        } else if let int64 = value as? Int64 {
            return Int(int64)
        }
        
        return nil
    }
}
