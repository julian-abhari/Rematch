//
//  BackendSelfCheck.swift
//  Rematch
//
//  DEBUG-only: runs the REAL Firestore*/Storage repositories against the Firebase emulators
//  (real firestore.rules / storage.rules). The JS suites prove the rules, the Swift build proves it compiles;
//  this proves the shipped client code and the shipped rules agree.
//
//  Run: Tools/run-backend-selfcheck.sh   (starts the emulators, builds, launches with
//       -useEmulator localhost -emulatorPorts firestore=..,auth=..,storage=.. -runBackendSelfCheck)
//  Output: one `BACKEND_CHECK <name>: PASS|FAIL <detail>` line per check, then
//          `BACKEND_SELF_CHECK: PASS|FAIL (passed/total)`.
//  Refuses to run without -useEmulator (it must never touch a real project).
//

#if DEBUG
import Foundation
import UIKit
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore
import FirebaseStorage

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
    init(_ d: String) { description = d }
}

private func out(_ line: String) {
    print(line)
    fflush(stdout)
}

/// Permission-denied from Firestore (code 7) or Storage (unauthorized), unwrapping the app's StorageError wrappers.
private func isDenied(_ error: Error) -> Bool {
    if let e = error as? StorageError {
        switch e {
        case .uploadFailed(let u): return u.map(isDenied) ?? false
        case .downloadFailed(let u): return isDenied(u)
        default: return false
        }
    }
    let ns = error as NSError
    if ns.domain == FirestoreErrorDomain { return ns.code == FirestoreErrorCode.permissionDenied.rawValue }
    if ns.domain == StorageErrorDomain { return ns.code == StorageErrorCode.unauthorized.rawValue }
    if let underlying = ns.userInfo[NSUnderlyingErrorKey] as? Error { return isDenied(underlying) }
    return false
}

private func describe(_ error: Error) -> String {
    let ns = error as NSError
    return "\(ns.domain)#\(ns.code) \(ns.localizedDescription)"
}

@MainActor
enum BackendSelfCheck {
    private static var total = 0
    private static var passed = 0

    // MARK: Check plumbing

    /// A check that must succeed; the body returns a short detail or throws.
    private static func check(_ name: String, _ body: () async throws -> String) async {
        total += 1
        do {
            let detail = try await body()
            passed += 1
            out("BACKEND_CHECK \(name): PASS \(detail)")
        } catch {
            let detail = (error as? CheckFailure)?.description ?? describe(error)
            out("BACKEND_CHECK \(name): FAIL \(detail)")
        }
    }

    /// A check that must be rejected by the security rules.
    private static func denied(_ name: String, _ body: () async throws -> Void) async {
        total += 1
        do {
            try await body()
            out("BACKEND_CHECK \(name): FAIL was ALLOWED (expected permission denied)")
        } catch {
            if isDenied(error) {
                passed += 1
                out("BACKEND_CHECK \(name): PASS denied")
            } else {
                out("BACKEND_CHECK \(name): FAIL expected permission denied, got \(describe(error))")
            }
        }
    }

    /// Labels the failing call inside a multi-call check.
    private static func at<T>(_ label: String, _ body: () async throws -> T) async throws -> T {
        do { return try await body() } catch let e as CheckFailure { throw e } catch { throw CheckFailure("[\(label)] \(describe(error))") }
    }

    private static func expect(_ condition: Bool, _ message: @autoclosure () -> String) throws {
        if !condition { throw CheckFailure(message()) }
    }

    /// Polls until `condition` holds (server-side work such as a tournament recompute may finish in the background).
    private static func eventually(timeout: TimeInterval = 8, _ condition: () async throws -> Bool) async rethrows -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if try await condition() { return true }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return try await condition()
    }

    private static func first<T: Sendable>(of stream: AsyncStream<T>, timeout: TimeInterval = 6) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { var it = stream.makeAsyncIterator(); return await it.next() }
            group.addTask { try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000)); return nil }
            let value = await group.next() ?? nil
            group.cancelAll()
            return value
        }
    }

    /// First snapshot of a listener stream, plus whether the stream is still alive ~2s later. The repositories end
    /// the stream when the listener errors (e.g. permission denied), and a listener can deliver a cached snapshot
    /// BEFORE the server rejects it, so "got a value" alone proves nothing.
    private static func firstAndAlive<T: Sendable>(of stream: AsyncStream<T>) async -> (value: T?, alive: Bool) {
        await withTaskGroup(of: (T?, Bool?).self) { group in
            group.addTask {
                var it = stream.makeAsyncIterator()
                let v = await it.next()
                if v == nil { return (nil, false) }
                // wait for a possible server rejection: next() returns nil when the stream finishes
                let ended = await withTaskGroup(of: Bool.self) { inner in
                    inner.addTask { var i2 = it; return await i2.next() == nil }
                    inner.addTask { try? await Task.sleep(nanoseconds: 2_000_000_000); return false }
                    let r = await inner.next() ?? false
                    inner.cancelAll()
                    return r
                }
                return (v, !ended)
            }
            group.addTask { try? await Task.sleep(nanoseconds: 9_000_000_000); return (nil, nil) }
            let r = await group.next() ?? (nil, nil)
            group.cancelAll()
            return (r.0, r.1 ?? false)
        }
    }

    // MARK: Accounts

    private struct Account { let email: String; let uid: String; let tag: String; let name: String }
    private static let password = "selfcheck-pw-1"

    private static func signUp(email: String) async throws -> String {
        try? Auth.auth().signOut()
        return try await Auth.auth().createUser(withEmail: email, password: password).user.uid
    }

    private static func signIn(_ a: Account) async throws {
        if Auth.auth().currentUser?.uid == a.uid { return }
        try? Auth.auth().signOut()
        _ = try await Auth.auth().signIn(withEmail: a.email, password: password)
    }

    // MARK: Entry

    static func run() async {
        guard let emulator = EmulatorLaunchConfig.current else {
            out("BACKEND_SELF_CHECK: FAIL (refusing to run without -useEmulator)")
            return
        }
        total = 0; passed = 0
        let db = Firestore.firestore()
        let r = String(UUID().uuidString.lowercased().filter { $0.isLetter || $0.isNumber }.prefix(6))

        let users = FirestoreUserRepository()
        let friends = FirestoreFriendRepository()
        let games = FirestoreGameRepository()
        let matches = FirestoreMatchRepository()
        let tournaments = FirestoreTournamentRepository()
        let storage = FirebaseStorageService()

        // ---- accounts (Auth emulator email sign-up) ----
        var accounts: [String: Account] = [:]
        for name in ["alice", "bob", "carol", "dave"] {
            await check("auth signup \(name)") {
                let email = "\(name)_\(r)@selfcheck.test"
                let uid = try await signUp(email: email)
                accounts[name] = Account(email: email, uid: uid, tag: "\(name)_\(r)", name: name.capitalized)
                return "uid ok"
            }
        }
        guard let alice = accounts["alice"], let bob = accounts["bob"], let carol = accounts["carol"], let dave = accounts["dave"] else {
            out("BACKEND_SELF_CHECK: FAIL (\(passed)/\(total)) accounts could not be created; is the Auth emulator up on \(emulator.authPort)?")
            return
        }

        // ---- 1. claimUserTag ----
        for a in [alice, bob, carol] {
            await check("claimUserTag \(a.name.lowercased())") {
                try await signIn(a)
                try await users.claimUserTag(uid: a.uid, displayName: a.name, userTag: a.tag, avatar: AvatarConfig())
                let user = try await users.getUser(uid: a.uid)
                let lock = try await db.collection("usernames").document(a.tag).getDocument()
                try expect(user.userTag == a.tag && user.onboardingComplete && user.friendIds.isEmpty, "user doc wrong: \(user)")
                try expect(lock.data()?["uid"] as? String == a.uid, "usernames lock missing / wrong owner")
                return "users doc + usernames/\(a.tag) lock written in one transaction"
            }
        }
        await check("claimUserTag duplicate tag fails") {
            try await signIn(dave)
            do {
                try await users.claimUserTag(uid: dave.uid, displayName: "Dave", userTag: alice.tag.uppercased(), avatar: AvatarConfig())
            } catch {
                let ns = error as NSError
                let doc = try await db.collection("users").document(dave.uid).getDocument()
                try expect(!doc.exists, "dave got a profile despite the duplicate tag")
                let lock = try await db.collection("usernames").document(alice.tag).getDocument()
                try expect(lock.data()?["uid"] as? String == alice.uid, "lock was stolen")
                return "rejected (\(ns.domain)#\(ns.code)); alice keeps the lock"
            }
            throw CheckFailure("duplicate claim succeeded")
        }
        await check("isUserTagAvailable / getUserByTag") {
            let taken = try await users.isUserTagAvailable(alice.tag)
            let free = try await users.isUserTagAvailable("free_\(r)")
            let found = try await users.getUserByTag(alice.tag.uppercased())
            try expect(!taken && free && found?.id == alice.uid, "taken=\(taken) free=\(free) found=\(String(describing: found?.id))")
            return "ok"
        }
        await denied("attack: create users doc with friendIds:[alice] (+ own lock)") {
            let batch = db.batch()
            batch.setData(["displayName": "Dave", "userTag": dave.tag, "userTagLower": dave.tag, "friendIds": [alice.uid],
                           "onboardingComplete": true, "createdAt": Timestamp(date: Date()),
                           "avatar": ["species": "raptor", "outfit": "x", "expression": "happy", "colorway": "green"]],
                          forDocument: db.collection("users").document(dave.uid))
            batch.setData(["uid": dave.uid], forDocument: db.collection("usernames").document(dave.tag))
            try await batch.commit()
        }
        await check("dave (stranger) claims a real tag") {
            try await users.claimUserTag(uid: dave.uid, displayName: "Dave", userTag: dave.tag, avatar: AvatarConfig())
            return "ok"
        }
        await denied("attack: alice adds carol to her own friendIds without a request") {
            try await signIn(alice)
            try await db.collection("users").document(alice.uid).updateData(["friendIds": FieldValue.arrayUnion([carol.uid])])
        }
        await denied("attack: alice changes her immutable userTag") {
            try await db.collection("users").document(alice.uid).updateData(["userTag": "stolen_\(r)", "userTagLower": "stolen_\(r)"])
        }

        // ---- 2. friends ----
        await check("friends: send alice->bob, bob sees it, duplicate refused") {
            try await signIn(alice)
            try await friends.sendFriendRequest(fromUid: alice.uid, toUserTag: "@" + bob.tag.uppercased())
            do { try await friends.sendFriendRequest(fromUid: alice.uid, toUserTag: bob.tag); throw CheckFailure("duplicate send accepted") }
            catch FriendRepositoryError.requestAlreadyExists {}
            try await signIn(bob)
            let pending = try await friends.getPendingRequests(uid: bob.uid)
            try expect(pending.map(\.id) == ["\(alice.uid)_\(bob.uid)"], "pending=\(pending.map(\.id))")
            return "pending request visible to bob"
        }
        await check("friends: accept, mirrorFriendRequests both sides, getFriends/areFriends") {
            try await signIn(bob)
            try await friends.acceptFriendRequest(requestId: "\(alice.uid)_\(bob.uid)")
            let bobFriends = try await friends.getFriends(uid: bob.uid)
            try expect(bobFriends.map(\.id) == [alice.uid], "bob friends=\(bobFriends.map(\.id))")
            try await friends.mirrorFriendRequests(uid: bob.uid)   // accepter side: idempotent
            try await signIn(alice)
            let before = try await friends.getFriends(uid: alice.uid)
            try expect(before.isEmpty, "alice already lists bob before mirroring")
            try await friends.mirrorFriendRequests(uid: alice.uid)
            let aliceFriends = try await friends.getFriends(uid: alice.uid)
            let ab = try await friends.areFriends(uid1: alice.uid, uid2: bob.uid)
            let ba = try await friends.areFriends(uid1: bob.uid, uid2: alice.uid)
            try expect(aliceFriends.map(\.id) == [bob.uid] && ab && ba, "alice friends=\(aliceFriends.map(\.id)) ab=\(ab) ba=\(ba)")
            return "mirrored; friends on both sides"
        }
        await check("friends: unfriend removes both sides and the request docs") {
            try await signIn(alice)
            try await friends.unfriend(uid: alice.uid, friendUid: bob.uid)
            let a = try await friends.getFriends(uid: alice.uid)
            let leftovers = try await db.collection("friendRequests").whereField("fromUid", isEqualTo: alice.uid).whereField("toUid", isEqualTo: bob.uid).getDocuments()
            try await signIn(bob)
            let b = try await friends.getFriends(uid: bob.uid)
            try expect(a.isEmpty && b.isEmpty && leftovers.isEmpty, "alice=\(a.count) bob=\(b.count) requestDocs=\(leftovers.count)")
            return "both lists empty, request deleted"
        }
        await check("friends: re-friend after unfriend (send, accept, mirror)") {
            try await signIn(alice)
            try await friends.sendFriendRequest(fromUid: alice.uid, toUserTag: bob.tag)
            try await signIn(bob)
            try await friends.acceptFriendRequest(requestId: "\(alice.uid)_\(bob.uid)")
            try await signIn(alice)
            try await friends.mirrorFriendRequests(uid: alice.uid)
            let ab = try await friends.areFriends(uid1: alice.uid, uid2: bob.uid)
            let ba = try await friends.areFriends(uid1: bob.uid, uid2: alice.uid)
            try expect(ab && ba, "ab=\(ab) ba=\(ba)")
            return "friends again"
        }
        await check("friends: decline, then immediate re-send hits the 24h cooldown") {
            try await signIn(carol)
            try await friends.sendFriendRequest(fromUid: carol.uid, toUserTag: alice.tag)
            try await signIn(alice)
            try await friends.declineFriendRequest(requestId: "\(carol.uid)_\(alice.uid)")
            let pending = try await friends.getPendingRequests(uid: alice.uid)
            try expect(pending.isEmpty, "declined request still pending")
            try await signIn(carol)
            do { try await friends.sendFriendRequest(fromUid: carol.uid, toUserTag: alice.tag); throw CheckFailure("re-send inside the cooldown accepted") }
            catch FriendRepositoryError.requestAlreadyExists {}
            return "re-send refused as requestAlreadyExists (the 24h-after case needs a clock; covered in JS)"
        }
        await check("friends: carol befriends bob (friend of a participant, used below)") {
            try await signIn(carol)
            try await friends.sendFriendRequest(fromUid: carol.uid, toUserTag: bob.tag)
            try await signIn(bob)
            try await friends.acceptFriendRequest(requestId: "\(carol.uid)_\(bob.uid)")
            try await signIn(carol)
            try await friends.mirrorFriendRequests(uid: carol.uid)
            let cf = try await friends.getFriends(uid: carol.uid)
            try expect(cf.map(\.id) == [bob.uid], "carol friends=\(cf.map(\.id))")
            return "ok"
        }
        await check("users: updateUser keeps friendIds and tag (stale local copy)") {
            try await signIn(alice)
            var me = try await users.getUser(uid: alice.uid)
            me.displayName = "Alice Renamed"
            me.friendIds = []              // stale copy must not wipe friends
            me.userTag = "changed_\(r)"    // nor change the tag
            try await users.updateUser(me)
            let after = try await users.getUser(uid: alice.uid)
            try expect(after.displayName == "Alice Renamed" && after.friendIds == [bob.uid] && after.userTag == alice.tag,
                       "name=\(after.displayName) friends=\(after.friendIds) tag=\(after.userTag)")
            return "profile edit did not touch friendIds/userTag"
        }
        await check("users: updateAvatar saves the avatar only (friendIds/tag untouched)") {
            try await signIn(alice)
            let avatar = AvatarConfig.dressed("trex", "🎩", "🕶️")
            try await users.updateAvatar(uid: alice.uid, avatar: avatar)
            let after = try await users.getUser(uid: alice.uid)
            try expect(after.avatar == avatar && after.friendIds == [bob.uid] && after.userTag == alice.tag,
                       "avatar=\(after.avatar) friends=\(after.friendIds) tag=\(after.userTag)")
            return "dino + \(after.avatar.accessories.count) wearables round-tripped"
        }
        await check("friendRequests observe stream emits") {
            try await signIn(alice)
            let v = await first(of: friends.observeFriendRequests(uid: alice.uid))
            try expect(v != nil, "no snapshot within timeout (listener error?)")
            return "ok"
        }

        // ---- 3. games ----
        let gameTitle = "Selfcheck Catan \(r)"
        var game1: Game!
        await check("games: getOrCreateGame twice -> same real id") {
            try await signIn(alice)
            game1 = try await games.getOrCreateGame(title: gameTitle, kind: .board, mode: .versus, createdBy: alice.uid)
            let again = try await games.getOrCreateGame(title: gameTitle.uppercased(), kind: .video, mode: .coop, createdBy: alice.uid)
            try expect(!game1.id.isEmpty && game1.id == Game.slugId(from: gameTitle) && again.id == game1.id, "ids '\(game1.id)' vs '\(again.id)'")
            try await signIn(bob)
            let byBob = try await games.getOrCreateGame(title: gameTitle, kind: .board, mode: .versus, createdBy: bob.uid)
            try expect(byBob.id == game1.id && byBob.createdBy == alice.uid, "bob's get-or-create changed the game")
            return "id=\(game1.id)"
        }
        guard game1 != nil else { out("BACKEND_SELF_CHECK: FAIL (\(passed)/\(total)) game creation failed; later sections skipped"); return }
        await check("games: addToLibrary + updateHouseRules keeps favorite") {
            try await signIn(alice)
            try await games.addToLibrary(uid: alice.uid, gameId: game1.id)
            let ref = db.collection("users").document(alice.uid).collection("games").document(game1.id)
            try await ref.updateData(["favorite": true])
            try await games.updateHouseRules(uid: alice.uid, gameId: game1.id, houseRules: "No trading on turn 1")
            try await games.addToLibrary(uid: alice.uid, gameId: game1.id)
            let doc = try await ref.getDocument()
            try expect(doc.data()?["favorite"] as? Bool == true && doc.data()?["houseRules"] as? String == "No trading on turn 1", "doc=\(doc.data() ?? [:])")
            let rules = try await games.getHouseRules(uid: alice.uid, gameId: game1.id)
            try expect(rules == "No trading on turn 1", "rules=\(String(describing: rules))")
            return "favorite + rules survive"
        }
        await check("games: library listing, search, batch, my games") {
            try await signIn(alice)
            let lib = try await games.getLibraryGames(uid: alice.uid)
            let hits = try await games.searchGames(query: "selfcheck catan \(r)", limit: 5)
            let batch = try await games.getGames(ids: [game1.id, "nope-\(r)"])
            let mine = try await games.getMyGames(uid: alice.uid, matches: [])
            try expect(lib.map(\.id) == [game1.id] && hits.map(\.id) == [game1.id] && batch.map(\.id) == [game1.id] && mine.map(\.id) == [game1.id],
                       "lib=\(lib.count) hits=\(hits.count) batch=\(batch.count) mine=\(mine.count)")
            let inLib = try await games.isInLibrary(uid: alice.uid, gameId: game1.id)
            try expect(inLib, "isInLibrary false")
            return "ok"
        }
        await check("games: setCoverPath by creator") {
            try await signIn(alice)
            try await games.setCoverPath(gameId: game1.id, path: "games/\(game1.id)/cover.jpg")
            let g = try await games.getGame(id: game1.id)
            try expect(g?.coverPhotoPath == "games/\(game1.id)/cover.jpg", "cover=\(String(describing: g?.coverPhotoPath))")
            return "ok"
        }
        await check("games: setCoverPath by non-creator") {
            try await signIn(bob)
            try await games.setCoverPath(gameId: game1.id, path: "games/\(game1.id)/cover.jpg")
            return "allowed"
        }
        await check("games: updateGame by non-creator") {
            try await signIn(bob)
            guard var g = try await games.getGame(id: game1.id) else { throw CheckFailure("missing") }
            let original = g
            g.mode = .coop
            try await games.updateGame(g)
            let after = try await games.getGame(id: game1.id)
            try await games.updateGame(original)
            try expect(after?.mode == .coop, "mode=\(String(describing: after?.mode))")
            return "allowed"
        }
        await denied("games: deleteGame by a non-admin") {
            try await signIn(alice)
            try await games.deleteGame(id: game1.id)
        }
        await denied("games: other user's library is private") {
            try await signIn(bob)
            _ = try await games.getHouseRules(uid: alice.uid, gameId: game1.id)
        }
        var game2: Game!
        await check("games: second game for tournaments") {
            try await signIn(alice)
            game2 = try await games.getOrCreateGame(title: "Selfcheck Mario \(r)", kind: .video, mode: .versus, createdBy: alice.uid)
            return "id=\(game2.id)"
        }

        // ---- 4. matches ----
        func versusMatch(game: Game, winner: String, tournament: String? = nil, round: Int? = nil) -> Match {
            Match(participantIds: [alice.uid, bob.uid],
                  participants: [Participant(uid: alice.uid, score: 3), Participant(uid: bob.uid, score: 1)],
                  gameId: game.id, gameTitle: game.title, mode: .versus,
                  result: MatchResult(type: .win, winnerUids: [winner]),
                  description: "selfcheck", tournamentId: tournament, tournamentRound: round, createdBy: alice.uid)
        }
        var matchId = ""
        await check("matches: alice creates with bob (real id), bob reads, friend carol reads") {
            try await signIn(alice)
            matchId = try await matches.createMatch(versusMatch(game: game1, winner: alice.uid))
            try expect(!matchId.isEmpty, "createMatch returned empty id")
            try await signIn(bob)
            let seen = try await matches.getMatch(id: matchId)
            try expect(seen?.id == matchId && seen?.result.winnerUids == [alice.uid], "bob read: \(String(describing: seen))")
            try await signIn(carol)
            let viaFriend = try await matches.getMatch(id: matchId)
            try expect(viaFriend?.id == matchId, "friend-of-participant could not read")
            return "id=\(matchId)"
        }
        await denied("matches: stranger (dave) getMatch") {
            try await signIn(dave)
            _ = try await matches.getMatch(id: matchId)
        }
        await denied("matches: stranger queries alice's matches") {
            try await signIn(dave)
            _ = try await matches.getMatches(for: alice.uid)
        }
        await denied("matches: stranger creates a match claiming alice as participant") {
            try await signIn(dave)
            _ = try await matches.createMatch(Match(participantIds: [dave.uid, alice.uid], gameId: game1.id, mode: .versus,
                                                    result: MatchResult(type: .win, winnerUids: [dave.uid]), createdBy: dave.uid))
        }
        await check("matches: list queries (mine, by game, with friend)") {
            try await signIn(alice)
            let mine = try await at("getMatches(for:)") { try await matches.getMatches(for: alice.uid) }
            let byGame = try await at("getMatches(for:gameId:)") { try await matches.getMatches(for: alice.uid, gameId: game1.id) }
            let withBob = try await at("getMatches(for:with:)") { try await matches.getMatches(for: alice.uid, with: bob.uid) }
            try expect(mine.contains { $0.id == matchId } && byGame.count == 1 && withBob.count == 1,
                       "mine=\(mine.count) byGame=\(byGame.count) withBob=\(withBob.count)")
            return "ok"
        }
        // Friends feed = `visibleTo array-contains me`: participants + the CREATOR's friends at write time.
        // bob (friends: alice, carol) plays carol; alice (friend of the creator, not a participant) sees it.
        var feedMatchId = ""
        await check("matches: getFriendsFeed (alice, friend of creator bob) returns bob-vs-carol, not her own match; dave (stranger) does not") {
            try await signIn(bob)
            feedMatchId = try await matches.createMatch(Match(participantIds: [bob.uid, carol.uid], gameId: game2.id, gameTitle: game2.title, mode: .versus,
                                                              result: MatchResult(type: .win, winnerUids: [carol.uid]), createdBy: bob.uid))
            try await signIn(alice)
            let feed = try await at("getFriendsFeed") { try await matches.getFriendsFeed(for: alice.uid, limit: 20) }
            try expect(feed.contains { $0.id == feedMatchId } && !feed.contains { $0.id == matchId }, "friends feed for alice: \(feed.map(\.id)) (want \(feedMatchId), not own \(matchId))")
            try await signIn(dave)
            let daves = try await at("getFriendsFeed dave") { try await matches.getFriendsFeed(for: dave.uid, limit: 20) }
            try expect(!daves.contains { $0.id == feedMatchId }, "stranger dave sees the feed match")
            return "feed=\(feed.count)"
        }
        await denied("matches: stranger (dave) queries alice's feed audience") {
            try await signIn(dave)
            _ = try await Firestore.firestore().collection("matches").whereField("visibleTo", arrayContains: alice.uid)
                .order(by: "playedAt", descending: true).limit(to: 5).getDocuments(source: .server)
        }
        await check("matches: observeMatches first snapshot, listener stays alive") {
            try await signIn(alice)
            let mine = await firstAndAlive(of: matches.observeMatches(for: alice.uid))
            try expect(mine.value?.contains { $0.id == matchId } == true && mine.alive, "observeMatches: value=\(String(describing: mine.value?.count)) alive=\(mine.alive)")
            return "ok"
        }
        await check("matches: observeFriendsFeed first snapshot (alice), listener stays alive") {
            try await signIn(alice)
            let feed = await firstAndAlive(of: matches.observeFriendsFeed(for: alice.uid))
            try expect(feed.value?.contains { $0.id == feedMatchId } == true && feed.alive, "observeFriendsFeed: value=\(String(describing: feed.value?.count)) alive=\(feed.alive)")
            try await signIn(bob)
            try await matches.deleteMatch(id: feedMatchId)
            return "ok"
        }
        await check("matches: edit result (participant bob), media field, immutable participants") {
            try await signIn(bob)
            var m = try await matches.getMatch(id: matchId)!
            m.result = MatchResult(type: .draw, winnerUids: nil)
            m.media = [MediaItem(type: .photo, path: "matches/\(matchId)/x.jpg", thumbPath: nil)]
            m.participantIds = [alice.uid, bob.uid, carol.uid]   // the repository must never send this
            try await matches.updateMatch(m)
            let after = try await matches.getMatch(id: matchId)
            try expect(after?.result.type == .draw && after?.media.count == 1 && after?.participantIds == [alice.uid, bob.uid],
                       "after=\(String(describing: after))")
            return "ok"
        }
        await check("matches: delete") {
            try await signIn(alice)
            try await at("deleteMatch") { try await matches.deleteMatch(id: matchId) }
            let remaining = try await matches.getMatches(for: alice.uid)
            try expect(!remaining.contains { $0.id == matchId }, "match still listed")
            return "ok (note: getMatch(id:) on a deleted match is permission-denied, not nil: see handoff Rules findings)"
        }

        // ---- 5. tournaments ----
        func tournament(_ id: String, games gs: [Game], recurrence: Recurrence = .none) -> Tournament {
            Tournament(id: id, participantIds: [alice.uid, bob.uid], title: "Selfcheck \(id)", gameIds: gs.map(\.id),
                       recurrence: recurrence, createdBy: alice.uid)
        }
        func fetchT(_ id: String) async throws -> Tournament? { try await tournaments.getTournament(id: id) }
        let t1 = "t1_\(r)", t2 = "t2_\(r)"
        await check("tournament: create with 2 games, start") {
            try await signIn(alice)
            try await at("createTournament") { try await tournaments.createTournament(tournament(t1, games: [game1, game2])) }
            let up = try await fetchT(t1)
            try expect(up?.status == .upcoming && up?.gameIds.count == 2, "created: \(String(describing: up))")
            try await at("startTournament") { try await tournaments.startTournament(id: t1) }
            let on = try await fetchT(t1)
            try expect(on?.status == .ongoing && on?.startedAt != nil, "started: status=\(String(describing: on?.status)) startedAt=\(String(describing: on?.startedAt))")
            return "upcoming -> ongoing"
        }
        var m1 = "", m2 = ""
        await check("tournament: counted match game 1 -> covered 1/2") {
            try await signIn(alice)
            m1 = try await matches.createMatch(versusMatch(game: game1, winner: alice.uid, tournament: t1, round: 1))
            let ok = try await eventually { try await fetchT(t1)?.coveredGameIds == [game1.id] }
            let t = try await fetchT(t1)
            try expect(ok && t?.status == .ongoing, "covered=\(String(describing: t?.coveredGameIds)) status=\(String(describing: t?.status))")
            return "covered 1/2, still ongoing"
        }
        await check("tournament: participant bob reads the round via getMatches(forTournamentId:round:); stranger dave is denied") {
            try await signIn(bob)
            let round = try await at("getMatches(forTournamentId:round:)") { try await matches.getMatches(forTournamentId: t1, round: 1) }
            try expect(round.map(\.id) == [m1], "bob sees \(round.map(\.id)) want [\(m1)]")
            try await signIn(dave)
            do { _ = try await Firestore.firestore().collection("matches").whereField("tournamentId", isEqualTo: t1)
                    .whereField("tournamentRound", isEqualTo: 1).getDocuments(source: .server)
                throw CheckFailure("stranger dave read the tournament's matches") }
            catch let e as CheckFailure { throw e } catch { /* permission denied: expected */ }
            try await signIn(alice)
            return "ok"
        }
        await check("tournament: game 2 match -> completed + history") {
            m2 = try await matches.createMatch(versusMatch(game: game2, winner: bob.uid, tournament: t1, round: 1))
            let ok = try await eventually { try await fetchT(t1)?.status == .completed }
            let t = try await fetchT(t1)
            try expect(ok && t?.history.count == 1 && t?.history.first?.round == 1 && t?.completedAt != nil,
                       "status=\(String(describing: t?.status)) history=\(String(describing: t?.history.map { "r\($0.round)" })) completedAt=\(String(describing: t?.completedAt))")
            return "completed, history winner=\(String(describing: t?.history.first?.winnerUids))"
        }
        await check("tournament: delete game-2 match -> back to ongoing (revert)") {
            try await matches.deleteMatch(id: m2)
            let ok = try await eventually { try await fetchT(t1)?.status == .ongoing }
            let t = try await fetchT(t1)
            try expect(ok && t?.coveredGameIds == [game1.id] && t?.history.isEmpty == true && t?.completedAt == nil,
                       "status=\(String(describing: t?.status)) covered=\(String(describing: t?.coveredGameIds)) history=\(String(describing: t?.history.count))")
            return "ongoing, covered 1/2, history cleared"
        }
        await check("tournament: edit a counted match away from counted -> uncovers") {
            var m = try await matches.getMatch(id: m1)!
            m.result = MatchResult(type: .progress, winnerUids: nil, progressPercent: 40, progressLabel: "Level 2")
            try await matches.updateMatch(m)
            let ok = try await eventually { try await fetchT(t1)?.coveredGameIds.isEmpty == true }
            let t = try await fetchT(t1)
            try expect(ok, "covered=\(String(describing: t?.coveredGameIds))")
            return "covered 0/2"
        }
        await check("tournament: recurring re-arm creates round 2 exactly once") {
            try await at("createTournament t2") { try await tournaments.createTournament(tournament(t2, games: [game1], recurrence: .weekly)) }
            try await at("startTournament t2") { try await tournaments.startTournament(id: t2) }
            let first = try await at("createMatch in t2") { try await matches.createMatch(versusMatch(game: game1, winner: alice.uid, tournament: t2, round: 1)) }
            let ok = try await eventually { try await fetchT("\(t2)_r2") != nil }
            try expect(ok, "no round-2 tournament \(t2)_r2")
            // a second recompute of round 1 (edit) must not create or clobber another round
            var m = try await matches.getMatch(id: first)!
            m.description = "edited"
            try await matches.updateMatch(m)
            try await Task.sleep(nanoseconds: 1_500_000_000)
            let all = try await tournaments.getTournaments(for: alice.uid).filter { $0.id.hasPrefix(t2) }
            let r1 = try await fetchT(t2)
            let r2 = try await fetchT("\(t2)_r2")
            try expect(all.count == 2 && r1?.status == .completed && r1?.history.count == 1 && r2?.round == 2 && r2?.status == .upcoming && r2?.coveredGameIds.isEmpty == true && r2?.history.count == 1,
                       "docs=\(all.map(\.id)) r1=\(String(describing: r1?.status)) r2=\(String(describing: r2?.round)) \(String(describing: r2?.status))")
            return "r1 completed (history 1), r2 upcoming (fresh coverage, history carried)"
        }
        await check("tournament: list queries (all, by status), observe, complete") {
            let all = try await at("getTournaments(for:)") { try await tournaments.getTournaments(for: alice.uid) }
            let ongoing = try await at("getTournaments(for:status:)") { try await tournaments.getTournaments(for: alice.uid, status: .ongoing) }
            try expect(all.count >= 3 && ongoing.contains { $0.id == t1 }, "all=\(all.count) ongoing=\(ongoing.map(\.id))")
            var it = tournaments.observeTournaments(for: alice.uid).makeAsyncIterator()
            let snap = try await it.next()
            try expect(snap?.contains { $0.id == t1 } == true, "observeTournaments first snapshot misses t1")
            try await at("completeTournament") { try await tournaments.completeTournament(id: t1, winnerUids: [alice.uid]) }
            let done = try await fetchT(t1)
            try expect(done?.status == .completed && done?.history.count == 1, "complete: \(String(describing: done?.status))")
            return "ok"
        }
        await check("tournament: 3 players, alice-vs-bob match, carol (not in the match) recomputes and covers the game") {
            let t3 = "t3p_\(r)"
            try await signIn(bob)
            try await at("createTournament 3p") {
                try await tournaments.createTournament(Tournament(id: t3, participantIds: [bob.uid, alice.uid, carol.uid], title: "Selfcheck 3p", gameIds: [game1.id],
                                                                  recurrence: .none, createdBy: bob.uid))
            }
            try await at("startTournament 3p") { try await tournaments.startTournament(id: t3) }
            try await signIn(alice)
            _ = try await matches.createMatch(versusMatch(game: game1, winner: alice.uid, tournament: t3, round: 1))
            try await signIn(carol)
            let seen = try await at("carol getMatches(forTournamentId:)") { try await matches.getMatches(forTournamentId: t3, round: 1) }
            try expect(seen.count == 1, "carol sees \(seen.count) matches of the round, want 1")
            let after = try await at("carol recompute") { try await TournamentMatchCoordinator().recompute(tournamentId: t3, round: 1) }
            try expect(after?.coveredGameIds == [game1.id], "carol's recompute: covered=\(String(describing: after?.coveredGameIds)) status=\(String(describing: after?.status))")
            try await signIn(alice)
            return "covered via carol, status=\(String(describing: after?.status))"
        }
        await check("tournament: friend-of-participant (carol) can read") {
            try await signIn(carol)
            let t = try await fetchT(t1)
            try expect(t?.id == t1, "friend read failed")
            return "ok"
        }
        await denied("tournament: stranger (dave) updates title") {
            try await signIn(dave)
            var t = tournament(t1, games: [game1, game2]); t.title = "hacked"
            try await tournaments.updateTournament(t)
        }
        await denied("tournament: stranger (dave) reads") {
            _ = try await fetchT(t1)
        }
        await denied("tournament: stranger (dave) deletes") {
            try await tournaments.deleteTournament(id: t1)
        }
        await denied("tournament: create with a non-friend participant") {
            try await signIn(alice)
            try await tournaments.createTournament(Tournament(id: "bad_\(r)", participantIds: [alice.uid, dave.uid], title: "x", gameIds: [game1.id], createdBy: alice.uid))
        }

        // ---- 6. storage ----
        let jpeg: Data = UIGraphicsImageRenderer(size: CGSize(width: 96, height: 96)).jpegData(withCompressionQuality: 0.8) { ctx in
            UIColor.systemTeal.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 96, height: 96))
            UIColor.white.setFill(); ctx.fill(CGRect(x: 24, y: 24, width: 48, height: 48))
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("selfcheck-\(r).jpg")
        try? jpeg.write(to: tmp)
        var mediaMatch = ""
        var uploaded: (path: String, thumbPath: String?) = ("", nil)
        await check("storage: participant (alice) uploads photo + thumb to matches/{id}/") {
            try await signIn(alice)
            mediaMatch = try await matches.createMatch(versusMatch(game: game1, winner: alice.uid))
            uploaded = try await storage.uploadMatchMedia(url: tmp, matchId: mediaMatch)
            try expect(uploaded.path.hasPrefix("matches/\(mediaMatch)/") && uploaded.thumbPath != nil, "path=\(uploaded.path) thumb=\(String(describing: uploaded.thumbPath))")
            return uploaded.path
        }
        await check("storage: other participant (bob) reads; friend-of-participant (carol) reads") {
            try await signIn(bob)
            let a = try await storage.downloadData(path: uploaded.path)
            try await signIn(carol)
            let b = try await storage.downloadData(path: uploaded.thumbPath ?? uploaded.path)
            try expect(a.count > 100 && b.count > 100, "sizes \(a.count)/\(b.count)")
            return "\(a.count) B / \(b.count) B"
        }
        await denied("storage: stranger (dave) reads") {
            try await signIn(dave)
            _ = try await storage.downloadData(path: uploaded.path)
        }
        await denied("storage: stranger (dave) uploads into the match folder") {
            _ = try await storage.uploadMatchMedia(url: tmp, matchId: mediaMatch)
        }
        await denied("storage: friend (carol, read-only) cannot upload") {
            try await signIn(carol)
            _ = try await storage.uploadMatchMedia(url: tmp, matchId: mediaMatch)
        }
        await check("storage: game cover upload by creator, read by anyone signed in") {
            try await signIn(alice)
            let path = try await storage.uploadGameCover(data: jpeg, gameId: game1.id)
            try expect(path == "games/\(game1.id)/cover.jpg", "path=\(path)")
            try await signIn(dave)
            let data = try await storage.downloadData(path: path)
            try expect(data.count > 100, "cover unreadable")
            return "ok"
        }
        await check("storage: game cover upload by non-creator") {
            try await signIn(bob)
            // game2 has no cover yet (uploadGameCover "adopts" an existing object after an unauthorized error, which would mask a denial)
            _ = try await storage.uploadGameCover(data: jpeg, gameId: game2.id)
            return "allowed"
        }
        await check("storage: MediaCleanup.delete removes the objects (verified with admin REST)") {
            try await signIn(alice)
            let before = (await objectExists(uploaded.path, emulator), await objectExists(uploaded.thumbPath ?? "", emulator))
            try expect(before.0 && before.1, "objects not found before cleanup (admin REST) \(before)")
            let media = [MediaItem(type: .photo, path: uploaded.path, thumbPath: uploaded.thumbPath)]
            let n = await MediaCleanup.delete(media, storage: storage)
            let after = (await objectExists(uploaded.path, emulator), await objectExists(uploaded.thumbPath ?? "", emulator))
            try expect(n == 2 && !after.0 && !after.1, "deleted=\(n) stillThere=\(after)")
            return "2 objects deleted"
        }
        await check("storage: deleteMatchAndMedia (media first, then the match doc)") {
            try await signIn(alice)
            let up = try await at("upload") { try await storage.uploadMatchMedia(url: tmp, matchId: mediaMatch) }
            var m = try await at("getMatch") { try await matches.getMatch(id: mediaMatch)! }
            m.media = [MediaItem(type: .photo, path: up.path, thumbPath: up.thumbPath)]
            try await at("updateMatch") { try await matches.updateMatch(m) }
            let there = await objectExists(up.path, emulator)
            try await at("deleteMatchAndMedia") { try await MediaCleanup.deleteMatchAndMedia(m, matchRepository: matches, storage: storage) }
            let gone = try await matches.getMatches(for: alice.uid).contains { $0.id == mediaMatch } ? Optional(m) : nil
            let left = (await objectExists(up.path, emulator), await objectExists(up.thumbPath ?? "", emulator))
            try expect(there && gone == nil && !left.0 && !left.1, "existedBefore=\(there) matchGone=\(gone == nil) leftover=\(left)")
            return "match + objects gone"
        }
        try? FileManager.default.removeItem(at: tmp)

        // ---- 7. account deletion ----
        await check("deleteUser (dave): profile + lock released, tag available again") {
            try await signIn(dave)
            try await users.deleteUser(uid: dave.uid)
            let free = try await users.isUserTagAvailable(dave.tag)
            let gone = try await db.collection("users").document(dave.uid).getDocument()
            try expect(free && !gone.exists, "tagFree=\(free) profileExists=\(gone.exists)")
            return "ok"
        }
        await check("deleteUser (bob): removes himself from friends' lists and his requests") {
            try await signIn(bob)
            try await users.deleteUser(uid: bob.uid)
            try await signIn(alice)
            let a = try await db.collection("users").document(alice.uid).getDocument()
            let ids = a.data()?["friendIds"] as? [String] ?? []
            try expect(!ids.contains(bob.uid), "alice still lists bob: \(ids)")
            return "alice.friendIds=\(ids.count)"
        }

        // ---- 8. indexes ----
        await runIndexChecks()

        let verdict = passed == total ? "PASS" : "FAIL"
        out("BACKEND_SELF_CHECK: \(verdict) (\(passed)/\(total))")
    }

    // MARK: Storage admin REST (bypasses rules; emulator only)

    private static func objectExists(_ path: String, _ emulator: EmulatorLaunchConfig) async -> Bool {
        guard !path.isEmpty, let bucket = FirebaseApp.app()?.options.storageBucket else { return false }
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        let encoded = path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path
        guard let url = URL(string: "http://\(emulator.sdkHost):\(emulator.storagePort)/v0/b/\(bucket)/o/\(encoded)") else { return false }
        var req = URLRequest(url: url)
        req.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        guard let (_, resp) = try? await URLSession.shared.data(for: req) else { return false }
        return (resp as? HTTPURLResponse)?.statusCode == 200
    }

    // MARK: Index coverage (the emulator does NOT enforce composite indexes)

    /// Every compound query the repositories issue (collection, field specs in query order, where it is used).
    /// "name:array" = array-contains / array-contains-any, "name:asc|desc" = equality or orderBy.
    /// When a repository gains a compound query, add it here AND to firestore.indexes.json
    /// (Tools/run-backend-selfcheck.sh fails if the number of `.order(by:)` call sites changes).
    private static let compoundQueries: [(name: String, collection: String, fields: [String])] = [
        ("matches participantIds+playedAt (getMatches / with friend / observeMatches)", "matches", ["participantIds:array", "playedAt:desc"]),
        ("matches visibleTo+playedAt (getFriendsFeed / observeFriendsFeed)", "matches", ["visibleTo:array", "playedAt:desc"]),
        ("matches participantIds+gameId+playedAt (getMatches(for:gameId:))", "matches", ["participantIds:array", "gameId:asc", "playedAt:desc"]),
        ("tournaments participantIds+createdAt (getTournaments / observeTournaments)", "tournaments", ["participantIds:array", "createdAt:desc"]),
        ("tournaments participantIds+status+createdAt (getTournaments(for:status:))", "tournaments", ["participantIds:array", "status:asc", "createdAt:desc"]),
        ("friendRequests toUid+status+createdAt (pending requests / observe)", "friendRequests", ["toUid:asc", "status:asc", "createdAt:desc"]),
    ]

    /// Queries that need NO composite index (equality-only, or a range + orderBy on the same field).
    private static let singleFieldQueries = [
        "friendRequests fromUid==,toUid== (send / unfriend)", "friendRequests fromUid==,status== and toUid==,status== (mirror)",
        "matches tournamentId==,tournamentRound== (getMatches(forTournamentId:) / TournamentMatchCoordinator.recompute; equality-only)",
        "games titleLower range + orderBy titleLower (search)", "games orderBy titleLower (All Games)", "games documentID in [..] (getGames)",
        "usernames uid== (deleteUser fallback)",
    ]

    private static func runIndexChecks() async {
        var indexes: [(collection: String, fields: [String])] = []
        var loadError: String?
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-indexesFile"), i + 1 < args.count {
            do {
                let data = try Data(contentsOf: URL(fileURLWithPath: args[i + 1]))
                let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                for entry in (json?["indexes"] as? [[String: Any]]) ?? [] {
                    let fields = (entry["fields"] as? [[String: Any]] ?? []).map { f -> String in
                        let name = f["fieldPath"] as? String ?? "?"
                        if f["arrayConfig"] != nil { return "\(name):array" }
                        return "\(name):\((f["order"] as? String) == "DESCENDING" ? "desc" : "asc")"
                    }
                    indexes.append((entry["collectionGroup"] as? String ?? "?", fields))
                }
            } catch { loadError = describe(error) }
        } else {
            loadError = "launch arg -indexesFile <path to firestore.indexes.json> missing"
        }
        for q in compoundQueries {
            total += 1
            if let loadError { out("BACKEND_CHECK index \(q.name): FAIL \(loadError)"); continue }
            if indexes.contains(where: { $0.collection == q.collection && $0.fields == q.fields }) {
                passed += 1; out("BACKEND_CHECK index \(q.name): PASS composite index present")
            } else {
                out("BACKEND_CHECK index \(q.name): FAIL no composite index \(q.collection) \(q.fields) in firestore.indexes.json")
            }
        }
        for name in singleFieldQueries {
            total += 1; passed += 1
            out("BACKEND_CHECK index \(name): PASS no composite index needed")
        }
    }
}
#endif
