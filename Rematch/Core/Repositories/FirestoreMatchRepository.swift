//
//  FirestoreMatchRepository.swift
//  Rematch
//
//  Firestore implementation of MatchRepository (M2)
//

import Foundation
import FirebaseCore
import FirebaseFirestore

/// Firestore implementation of MatchRepository
final class FirestoreMatchRepository: MatchRepository {
    private let db = Firestore.firestore()
    private let tournamentMatchCoordinator = TournamentMatchCoordinator()
    
    init() {}
    
    // MARK: - Create
    
    func createMatch(_ match: Match) async throws {
        let data = encodeMatch(match)
        let docRef = db.collection("matches").document(match.id)
        try await docRef.setData(data, merge: true)
        
        // Wire tournament update on match save (Priority #1 from handoff)
        try await tournamentMatchCoordinator.updateTournamentOnMatchChange(match: match, isDelete: false)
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
        let data = encodeMatch(match)
        let docRef = db.collection("matches").document(match.id)
        try await docRef.setData(data, merge: true)
        
        // Wire tournament update on match edit (Priority #1 from handoff)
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
                // Note: In production, we'd track and remove this listener
            }
        }
    }
    
    func observeFriendsFeed(for uid: String) -> AsyncStream<[Match]> {
        AsyncStream { continuation in
            // First get friendIds
            Task {
                do {
                    let userDoc = try await db.collection("users").document(uid).getDocument()
                    guard let friendIds = userDoc.data()?["friendIds"] as? [String] else {
                        continuation.finish()
                        return
                    }
                    
                    let friendIdsLimited = Array(friendIds.prefix(30))
                    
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
                    
                    continuation.onTermination = { _ in
                        // Note: In production, we'd track and remove this listener
                    }
                } catch {
                    print("Error getting friendIds for feed observation: \(error)")
                    continuation.finish()
                }
            }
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
            "result": [
                "type": match.result.type.rawValue,
                "winnerUids": match.result.winnerUids ?? [],
                "progressPercent": match.result.progressPercent ?? 0,
                "progressLabel": match.result.progressLabel ?? ""
            ],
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
    
    // MARK: - Helper: Decode Dictionary to Match
    
    private func decodeMatch(_ data: [String: Any], docId: String) -> Match? {
        // Decode result
        guard let resultDict = data["result"] as? [String: Any],
              let typeRaw = resultDict["type"] as? String,
              let resultType = MatchResult.Kind(rawValue: typeRaw) else {
            return nil
        }
        
        let winnerUids = resultDict["winnerUids"] as? [String]
        let progressPercent = resultDict["progressPercent"] as? Int
        let progressLabel = resultDict["progressLabel"] as? String
        
        let result = MatchResult(
            type: resultType,
            winnerUids: winnerUids,
            progressPercent: progressPercent,
            progressLabel: progressLabel
        )
        
        // Decode participants
        let participantData = data["participants"] as? [[String: Any]] ?? []
        let participants: [Participant] = participantData.compactMap { p in
            guard let uid = p["uid"] as? String else { return nil }
            let score = p["score"] as? Double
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
        
        let playedAt = data["playedAt"] as? Date ?? Date()
        let createdAt = data["createdAt"] as? Date ?? Date()
        let updatedAt = data["updatedAt"] as? Date ?? Date()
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
            tournamentRound: data["tournamentRound"] as? Int,
            playedAt: playedAt,
            createdBy: createdBy,
            createdAt: createdAt,
            updatedAt: updatedAt
        )
    }
}
