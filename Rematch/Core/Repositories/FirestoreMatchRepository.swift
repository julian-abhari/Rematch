//
//  FirestoreMatchRepository.swift
//  Rematch
//
//  Firestore implementation of MatchRepository (M2)
//

import Foundation
import FirebaseCore
import FirebaseFirestore
import FirebaseAuth

/// Holds a snapshot listener registered asynchronously so stream termination can remove it.
private final class ListenerBox: @unchecked Sendable {
    private let lock = NSLock()
    private var registrations: [ListenerRegistration] = []
    private var cancelled = false
    var task: Task<Void, Never>?

    func add(_ r: ListenerRegistration) {
        lock.lock(); defer { lock.unlock() }
        if cancelled { r.remove() } else { registrations.append(r) }
    }
    func set(_ r: ListenerRegistration) { add(r) }
    func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
        registrations.forEach { $0.remove() }; registrations = []
        task?.cancel()
    }
}

/// Latest snapshot per feed chunk; `update` returns all chunks once every chunk has reported.
private final class ChunkSnapshots: @unchecked Sendable {
    private let lock = NSLock()
    private var slots: [[Match]?]
    init(count: Int) { slots = Array(repeating: nil, count: count) }
    func update(_ index: Int, _ matches: [Match]) -> [[Match]]? {
        lock.lock(); defer { lock.unlock() }
        slots[index] = matches
        guard slots.allSatisfy({ $0 != nil }) else { return nil }
        return slots.compactMap { $0 }
    }
}

/// Lets exactly one of several racing callbacks win.
private final class OnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false
    func fire() -> Bool { lock.lock(); defer { lock.unlock() }; if fired { return false }; fired = true; return true }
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
        // Offline-first: the local cache applies the write immediately; the server ack may
        // take arbitrarily long. A rejection (rules) still surfaces if it arrives quickly.
        try await commit { done in docRef.setData(data, completion: done) }

        // Recompute any tournament this match belongs to. Non-fatal: the match already exists,
        // so throwing here would make a retry create a duplicate.
        var created = match
        created.id = docRef.documentID
        await recomputeTournament(for: created, isDelete: false)
        return docRef.documentID
    }

    // MARK: - Write helpers

    /// Starts a Firestore write and waits briefly for the server's answer. If the ack does not
    /// arrive in time (offline / slow network) the write stays queued in the local cache and
    /// this returns normally. If the server rejects the write quickly, the error is thrown.
    private func commit(timeout: TimeInterval = 2.0, _ start: @escaping (@escaping (Error?) -> Void) -> Void) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let gate = OnceGate()
            start { error in
                if let error { if gate.fire() { cont.resume(throwing: error) } }
                else if gate.fire() { cont.resume() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if gate.fire() { cont.resume() }
            }
        }
    }

    /// Edit path: recompute the old and the new tournament/round. Same non-fatal contract as above.
    private func recomputeTournament(old: Match?, new: Match) async {
        guard new.tournamentId != nil || old?.tournamentId != nil else { return }
        let coordinator = tournamentMatchCoordinator
        let work = Task {
            do { _ = try await coordinator.updateTournamentOnMatchEdit(old: old, new: new) }
            catch { print("Tournament recompute failed (non-fatal) for match \(new.id): \(error)") }
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await work.value }
            group.addTask { try? await Task.sleep(nanoseconds: 3_000_000_000) }
            _ = await group.next()
            group.cancelAll()
        }
    }

    /// Best-effort tournament recompute: never throws, never blocks the caller for long.
    private func recomputeTournament(for match: Match, isDelete: Bool) async {
        guard match.tournamentId != nil else { return }
        let coordinator = tournamentMatchCoordinator
        let work = Task {
            do { _ = try await coordinator.updateTournamentOnMatchChange(match: match, isDelete: isDelete) }
            catch { print("Tournament recompute failed (non-fatal) for match \(match.id): \(error)") }
        }
        // Don't hang the main loop when offline: give it a few seconds, then let it finish in the background.
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await work.value }
            group.addTask { try? await Task.sleep(nanoseconds: 3_000_000_000) }
            _ = await group.next()
            group.cancelAll()
        }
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
        // Scoped to the signed-in participant: a bare tournamentId/round query is permission-denied by the rules.
        // Equality-only filters (no orderBy) need no composite index; sort client-side.
        guard let uid = Auth.auth().currentUser?.uid else { return [] }
        let snapshot = try await db.collection("matches")
            .whereField("participantIds", arrayContains: uid)
            .whereField("tournamentId", isEqualTo: tournamentId)
            .whereField("tournamentRound", isEqualTo: round)
            .getDocuments()
        
        return snapshot.documents
            .compactMap { decodeMatch($0.data(), docId: $0.documentID) }
            .sorted { $0.playedAt > $1.playedAt }
    }
    
    func getFriendsFeed(for uid: String, limit: Int) async throws -> [Match] {
        let userDoc = try await db.collection("users").document(uid).getDocument()
        guard let friendIds = userDoc.data()?["friendIds"] as? [String], !friendIds.isEmpty else {
            return []
        }
        // array-contains-any takes at most 30 values: chunk, over-fetch, dedupe, drop own matches, THEN limit.
        let perChunk = FriendsFeedService.chunkQueryLimit(for: limit)
        let database = db
        return try await FriendsFeedService.fetchFriendsFeed(friendIds: friendIds, currentUserId: uid, limit: limit) { chunk in
            let snapshot = try await database.collection("matches")
                .whereField("participantIds", arrayContainsAny: chunk)
                .order(by: "playedAt", descending: true)
                .limit(to: perChunk)
                .getDocuments()
            return snapshot.documents.compactMap { self.decodeMatch($0.data(), docId: $0.documentID) }
        }
    }
    
    // MARK: - Update
    
    func updateMatch(_ match: Match) async throws {
        let docRef = db.collection("matches").document(match.id)
        // Previous state (tournament / round / game / result) so the coordinator can un-cover the
        // OLD tournament when a match is moved away or turned into non-counting progress.
        // Cache-first read: offline edits must not block on the server.
        let old = await previousMatch(id: match.id)
        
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
        
        try await commit { done in docRef.updateData(updates, completion: done) }

        await recomputeTournament(old: old, new: match)
    }

    /// The stored match before an edit; nil when unknown (offline cold cache, missing doc).
    private func previousMatch(id: String) async -> Match? {
        let ref = db.collection("matches").document(id)
        if let cached = try? await ref.getDocument(source: .cache), cached.exists, let d = cached.data() {
            return decodeMatch(d, docId: cached.documentID)
        }
        return try? await getMatch(id: id)
    }
    
    // MARK: - Delete
    
    func deleteMatch(id: String) async throws {
        // Fetch the full doc first so tournamentId + tournamentRound survive the delete.
        // If the fetch fails (e.g. offline with a cold cache) the delete is still queued; a
        // missing doc is the only case treated as "not found".
        var existing: Match?
        do {
            existing = try await getMatch(id: id)
            if existing == nil {
                throw NSError(domain: "MatchRepository", code: 404, userInfo: [NSLocalizedDescriptionKey: "Match not found"])
            }
        } catch let e as NSError where e.domain == "MatchRepository" {
            throw e
        } catch {
            print("deleteMatch: could not read match before delete (continuing): \(error)")
        }

        let ref = db.collection("matches").document(id)
        try await commit { done in ref.delete(completion: done) }

        // The coordinator recomputes from the remaining matches; it only needs the tournament
        // coordinates. Non-fatal: the doc is already gone.
        if let match = existing, let tid = match.tournamentId {
            let round = match.tournamentRound
            let deletedMatch = Match(
                id: id,
                participantIds: match.participantIds,
                participants: [],
                gameId: match.gameId ?? "",
                mode: match.mode,
                result: MatchResult(type: .win, winnerUids: nil, progressPercent: nil, progressLabel: nil),
                tournamentId: tid,
                tournamentRound: round,
                createdBy: match.createdBy,
                createdAt: match.createdAt
            )
            await recomputeTournament(for: deletedMatch, isDelete: true)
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
            // First get friendIds. Listeners (one per chunk of 30 friends) are attached asynchronously,
            // so keep them in a box that onTermination can reach (and remove even if termination came first).
            let box = ListenerBox()
            continuation.onTermination = { _ in box.cancel() }
            let setup = Task {
                do {
                    let userDoc = try await db.collection("users").document(uid).getDocument()
                    guard let friendIds = userDoc.data()?["friendIds"] as? [String], !friendIds.isEmpty else {
                        continuation.finish()
                        return
                    }
                    let chunks = FriendsFeedService.chunkArray(friendIds, size: FriendsFeedService.maxChunkSize)
                    let latest = ChunkSnapshots(count: chunks.count)
                    
                    if Task.isCancelled { return }
                    for (index, chunk) in chunks.enumerated() {
                        let listener = db.collection("matches")
                            .whereField("participantIds", arrayContainsAny: chunk)
                            .order(by: "playedAt", descending: true)
                            .addSnapshotListener { snapshot, error in
                                if let error = error {
                                    print("Error observing friends feed for \(uid): \(error)")
                                    continuation.finish()
                                    return
                                }
                                let matches: [Match] = snapshot?.documents.compactMap {
                                    self.decodeMatch($0.data(), docId: $0.documentID)
                                } ?? []
                                // Wait until every chunk has reported once, then emit the merged feed.
                                if let all = latest.update(index, matches) {
                                    continuation.yield(FriendsFeedService.merge(chunks: all, currentUserId: uid))
                                }
                            }
                        box.add(listener)
                    }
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
