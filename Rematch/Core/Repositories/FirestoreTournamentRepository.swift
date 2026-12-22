//
//  FirestoreTournamentRepository.swift
//  Rematch
//
//  Firestore implementation of TournamentRepository
//

import Foundation
import FirebaseCore
import FirebaseFirestore

final class FirestoreTournamentRepository: TournamentRepository {
    private let db = Firestore.firestore()
    private let coordinator = TournamentMatchCoordinator()
    
    func createTournament(_ tournament: Tournament) async throws {
        let id = tournament.id.isEmpty ? UUID().uuidString : tournament.id
        var data = TournamentFirestoreCoding.encode(tournament)
        data["id"] = id
        try await db.collection("tournaments").document(id).setData(data)
    }
    
    func getTournament(id: String) async throws -> Tournament? {
        let doc = try await db.collection("tournaments").document(id).getDocument()
        guard doc.exists, let data = doc.data() else { return nil }
        return TournamentFirestoreCoding.decode(data, id: doc.documentID)
    }
    
    /// Field-level edit (never a whole-doc setData): a friend's concurrent progress write
    /// (coveredGameIds/status/history) cannot be erased by an edit.
    func updateTournament(_ tournament: Tournament) async throws {
        var update: [String: Any] = [
            "title": tournament.title,
            "scheduledDate": tournament.scheduledDate.map { Timestamp(date: $0) as Any } ?? FieldValue.delete(),
            "recurrence": tournament.recurrence == .none ? FieldValue.delete() : tournament.recurrence.rawValue as Any,
            "reminderTime": tournament.reminderTime.map { ["hour": $0.hour, "minute": $0.minute] as Any } ?? FieldValue.delete()
        ]
        if tournament.status == .upcoming { update["gameIds"] = tournament.gameIds }
        try await db.collection("tournaments").document(tournament.id).updateData(update)
    }
    
    func deleteTournament(id: String) async throws {
        try await db.collection("tournaments").document(id).delete()
    }
    
    func getTournaments(for uid: String) async throws -> [Tournament] {
        let snapshot = try await db.collection("tournaments")
            .whereField("participantIds", arrayContains: uid)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        return snapshot.documents.map { TournamentFirestoreCoding.decode($0.data(), id: $0.documentID) }
    }
    
    func getTournaments(for uid: String, status: TournamentStatus) async throws -> [Tournament] {
        let snapshot = try await db.collection("tournaments")
            .whereField("participantIds", arrayContains: uid)
            .whereField("status", isEqualTo: status.rawValue)
            .order(by: "createdAt", descending: true)
            .getDocuments()
        return snapshot.documents.map { TournamentFirestoreCoding.decode($0.data(), id: $0.documentID) }
    }
    
    /// Transactional upcoming -> ongoing (a concurrent progress write is not overwritten),
    /// then a recompute so a tournament whose games already have matches completes immediately.
    func startTournament(id: String) async throws {
        let ref = db.collection("tournaments").document(id)
        _ = try await db.runTransaction { transaction, errorPointer -> Any? in
            let doc: DocumentSnapshot
            do { doc = try transaction.getDocument(ref) } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
            guard doc.exists, (doc.data()?["status"] as? String) == TournamentStatus.upcoming.rawValue else { return nil }
            transaction.updateData(["status": TournamentStatus.ongoing.rawValue, "startedAt": Timestamp(date: Date())], forDocument: ref)
            return nil
        }
        try await coordinator.recompute(tournamentId: id, round: nil)
    }
    
    func completeTournament(id: String, winnerUids: [String]?) async throws {
        let ref = db.collection("tournaments").document(id)
        _ = try await db.runTransaction { transaction, errorPointer -> Any? in
            let doc: DocumentSnapshot
            do { doc = try transaction.getDocument(ref) } catch {
                errorPointer?.pointee = error as NSError
                return nil
            }
            guard doc.exists, let data = doc.data() else { return nil }
            var tournament = TournamentFirestoreCoding.decode(data, id: doc.documentID)
            guard tournament.status != .completed else { return nil }
            let now = Date()
            tournament.history.removeAll { $0.round == tournament.round }
            tournament.history.append(TournamentHistoryEntry(round: tournament.round, completedAt: now, winnerUids: winnerUids))
            transaction.updateData([
                "status": TournamentStatus.completed.rawValue,
                "completedAt": Timestamp(date: now),
                "history": TournamentFirestoreCoding.encodeHistory(tournament.history)
            ], forDocument: ref)
            return nil
        }
    }
    
    /// Tournament recompute on match save/edit/delete is performed by `TournamentMatchCoordinator`,
    /// which `FirestoreMatchRepository` calls on createMatch/updateMatch/deleteMatch. These protocol
    /// hooks are intentionally no-ops for Firestore.
    func onMatchSaved(_ match: Match) async throws {}
    func onMatchDeleted(matchId: String, gameId: String?) async throws {}
    
    func observeTournaments(for uid: String) -> AsyncThrowingStream<[Tournament], Error> {
        AsyncThrowingStream { continuation in
            let listener = db.collection("tournaments")
                .whereField("participantIds", arrayContains: uid)
                .order(by: "createdAt", descending: true)
                .addSnapshotListener { snapshot, error in
                    if let error { continuation.finish(throwing: error); return }
                    guard let snapshot else { return }
                    continuation.yield(snapshot.documents.map { TournamentFirestoreCoding.decode($0.data(), id: $0.documentID) })
                }
            continuation.onTermination = { _ in listener.remove() }
        }
    }
    
    func observeTournament(id: String) -> AsyncThrowingStream<Tournament, Error> {
        AsyncThrowingStream { continuation in
            let listener = db.collection("tournaments")
                .document(id)
                .addSnapshotListener { document, error in
                    if let error { continuation.finish(throwing: error); return }
                    if let document, document.exists, let data = document.data() {
                        continuation.yield(TournamentFirestoreCoding.decode(data, id: document.documentID))
                    }
                }
            continuation.onTermination = { _ in listener.remove() }
        }
    }
}
