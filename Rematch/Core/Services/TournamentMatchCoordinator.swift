//
//  TournamentMatchCoordinator.swift
//  Rematch
//
//  Single idempotent recompute of tournament state from a round's matches.
//  The call point from FirestoreMatchRepository (create / edit / delete) and from Start.
//

import Foundation
import FirebaseCore
import FirebaseFirestore
import FirebaseAuth

/// Derives tournament state from ALL matches of a round, never from the match that triggered it.
/// - The matches query runs OUTSIDE the transaction (client transactions cannot query).
/// - The transaction re-reads the tournament doc, re-derives the state from those matches
///   (`TournamentEngine.recompute`) and writes only the progress fields, so concurrent Start /
///   edits are not clobbered.
final class TournamentMatchCoordinator {
    
    private let db = Firestore.firestore()
    
    init() {}
    
    // MARK: - Entry points
    
    /// Create / delete path. Only `tournamentId` is required; `tournamentRound` falls back to the
    /// tournament's current round. Kept for source compatibility with FirestoreMatchRepository.
    @discardableResult
    func updateTournamentOnMatchChange(match: Match, isDelete: Bool = false) async throws -> Tournament? {
        guard let tournamentId = match.tournamentId else { return nil }
        return try await recompute(tournamentId: tournamentId, round: match.tournamentRound)
    }
    
    /// Edit path: recomputes the tournament/round the match was in BEFORE the edit and the one it is
    /// in AFTER, so moving a match away, changing its game, or turning a win into progress all
    /// un-cover correctly. `old` is nil when the previous state is unknown.
    @discardableResult
    func updateTournamentOnMatchEdit(old: Match?, new: Match) async throws -> Tournament? {
        var result: Tournament?
        var firstError: Error?
        if let old, let oldId = old.tournamentId,
           oldId != new.tournamentId || old.tournamentRound != new.tournamentRound {
            do { _ = try await recompute(tournamentId: oldId, round: old.tournamentRound) }
            catch { firstError = error }
        }
        if let newId = new.tournamentId {
            do { result = try await recompute(tournamentId: newId, round: new.tournamentRound) }
            catch { firstError = firstError ?? error }
        }
        if let firstError { throw firstError }
        return result
    }
    
    /// Recompute `tournamentId` for `round` (nil = the tournament's current round) from every match
    /// of that round. Returns the resulting tournament, or nil if it no longer exists or `round` is
    /// not its current round (an old round only lives in `history`).
    @discardableResult
    func recompute(tournamentId: String, round: Int?) async throws -> Tournament? {
        let ref = db.collection("tournaments").document(tournamentId)
        let preview = try await ref.getDocument()
        guard preview.exists, let previewData = preview.data() else { return nil }
        let currentRound = TournamentFirestoreCoding.decode(previewData, id: preview.documentID).round
        let targetRound = round ?? currentRound
        guard targetRound == currentRound else { return nil }
        
        // OUTSIDE the transaction: every match of the round (progress ones are ignored by the engine)
        // The rules authorize a match query only when its filters prove the reader may read every result, so the
        // query must be scoped to the signed-in participant (a bare tournamentId/round query, and an
        // array-contains-any over other participants, are always permission-denied). Known limitation: a match
        // between OTHER participants (not including me) is invisible here; see HANDOFF_FIX_e2e.md Rules findings.
        guard let uid = Auth.auth().currentUser?.uid else { return nil }
        let snapshot = try await db.collection("matches")
            .whereField("participantIds", arrayContains: uid)
            .whereField("tournamentId", isEqualTo: tournamentId)
            .whereField("tournamentRound", isEqualTo: targetRound)
            .getDocuments()
        let raw = snapshot.documents.compactMap { Self.rawMatch(from: $0.data()) }
        
        let box = ResultBox()
        _ = try await db.runTransaction { transaction, errorPointer -> Any? in
            let doc: DocumentSnapshot
            do { doc = try transaction.getDocument(ref) } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
            guard doc.exists, let data = doc.data() else { return nil }
            let fresh = TournamentFirestoreCoding.decode(data, id: doc.documentID)
            guard fresh.round == targetRound else { return nil }
            let outcome = TournamentEngine.recompute(tournament: fresh, rawMatches: raw)
            box.tournament = outcome.tournament
            // Upcoming tournaments only track coverage in-memory; Start recomputes (and may complete).
            guard outcome.changed, fresh.status != .upcoming else { box.tournament = fresh; return nil }
            
            // All reads before writes: the next-round doc (re-arm / cleanup).
            let nextId = "\(fresh.id)_r\(fresh.round + 1)"
            let nextRef = self.db.collection("tournaments").document(nextId)
            var nextDoc: DocumentSnapshot?
            if outcome.shouldRearm || outcome.reverted {
                do { nextDoc = try transaction.getDocument(nextRef) } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
            
            let t = outcome.tournament
            var update: [String: Any] = [
                "coveredGameIds": t.coveredGameIds,
                "status": t.status.rawValue,
                "completedAt": t.completedAt.map { Timestamp(date: $0) as Any } ?? FieldValue.delete()
            ]
            update["history"] = TournamentFirestoreCoding.encodeHistory(t.history)
            transaction.updateData(update, forDocument: ref)
            
            if outcome.shouldRearm, let nextDoc, !nextDoc.exists {
                // Never overwrite an existing next round: it may already have progress.
                let next = TournamentEngine.rearmRecurringTournament(t)
                transaction.setData(TournamentFirestoreCoding.encode(next), forDocument: nextRef)
            }
            if outcome.reverted, let nextDoc, nextDoc.exists, let nextData = nextDoc.data(),
               TournamentEngine.isUntouchedNextRound(TournamentFirestoreCoding.decode(nextData, id: nextId)) {
                transaction.deleteDocument(nextRef)
            }
            return nil
        }
        return box.tournament
    }
    
    // MARK: - Parsing
    
    /// Raw match data for the engine; nil for malformed docs. Progress results are kept (engine filters).
    static func rawMatch(from data: [String: Any]) -> TournamentEngine.RawMatchData? {
        guard let resultDict = data["result"] as? [String: Any],
              let typeRaw = resultDict["type"] as? String,
              let kind = MatchResult.Kind(rawValue: typeRaw),
              let gameId = data["gameId"] as? String else { return nil }
        return TournamentEngine.RawMatchData(
            gameId: gameId,
            resultType: kind,
            winnerUids: resultDict["winnerUids"] as? [String],
            participantIds: data["participantIds"] as? [String] ?? [])
    }
    
    private final class ResultBox: @unchecked Sendable { var tournament: Tournament? }
}
