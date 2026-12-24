//
//  GamesSelfCheck.swift
//  Rematch
//
//  Launch-time self-checks for pure Games logic (the project has no test target yet).
//  Run: xcrun simctl launch --console-pty booted <bundle id> -useInMemory -runGamesSelfCheck
//  Prints "GAMES_SELF_CHECK: PASS (n checks)" or the failing checks.
//

#if DEBUG
import Foundation
import UIKit
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore

/// Runs one scenario against any GameRepository and returns a transcript of normalized observations.
/// The in-memory and Firestore transcripts must be IDENTICAL (parity), and each must satisfy the expectations.
enum GameRepositoryParity {
    static func run(repo: GameRepository, uid: String, tag: String) async -> (transcript: [String], failures: [String]) {
        var t: [String] = []
        var failures: [String] = []
        func note(_ line: String) { t.append(line) }
        func expect(_ ok: Bool, _ name: String) { if !ok { failures.append(name) } }
        func errorName(_ error: Error) -> String { (error as? GameRepositoryError).map { "\($0)" } ?? "other" }

        let base = "Parity \(tag)"
        let slug = Game.slugId(from: base)

        // 1. create returns the real id (bare slug), keeps display title
        do {
            let g = try await repo.getOrCreateGame(title: "  \(base)!  ", kind: .board, mode: .versus, createdBy: uid)
            note("create id=\(g.id == slug ? "slug" : g.id) title=\(g.title == base + "!" ? "trimmed" : g.title) kind=\(g.kind) mode=\(g.mode)")
            expect(g.id == slug, "create returns real id (got '\(g.id)')")
            // 2. same slug, different casing/kind/mode/creator -> the existing game untouched
            let again = try await repo.getOrCreateGame(title: base.uppercased(), kind: .video, mode: .coop, createdBy: "someone-else")
            note("dedupe same=\(again.id == g.id) kind=\(again.kind) mode=\(again.mode) creatorKept=\(again.createdBy == uid)")
            expect(again.id == g.id && again.kind == .board && again.mode == .versus && again.createdBy == uid, "dedupe returns existing")
            // 3. getGame round trip
            let fetched = try await repo.getGame(id: slug)
            note("get title=\(fetched?.title == g.title) kind=\(String(describing: fetched?.kind))")
            expect(fetched?.id == slug && fetched?.title == g.title, "getGame round trip")
        } catch { failures.append("create/dedupe threw \(error)") }

        // 4. invalid titles rejected identically
        for (label, title) in [("empty", ""), ("symbols", "!!!"), ("long", String(repeating: "a", count: Game.maxTitleLength + 1))] {
            do { _ = try await repo.getOrCreateGame(title: title, kind: .video, mode: .versus, createdBy: uid); note("invalid \(label) accepted"); failures.append("\(label) title accepted") }
            catch { note("invalid \(label) -> \(errorName(error))") }
        }

        // 5. library is merge-safe
        do {
            try await repo.addToLibrary(uid: uid, gameId: slug)
            try await repo.updateHouseRules(uid: uid, gameId: slug, houseRules: "rules A")
            try await repo.addToLibrary(uid: uid, gameId: slug)   // must NOT wipe the rules
            let rules = try await repo.getHouseRules(uid: uid, gameId: slug)
            note("library rules kept=\(rules == "rules A")")
            expect(rules == "rules A", "addToLibrary keeps house rules (got \(String(describing: rules)))")
            try await repo.updateHouseRules(uid: uid, gameId: slug, houseRules: nil)
            let cleared = try await repo.getHouseRules(uid: uid, gameId: slug)
            let still = try await repo.isInLibrary(uid: uid, gameId: slug)
            note("clear rules nil=\(cleared == nil) stillInLibrary=\(still)")
            expect(cleared == nil && still, "clearing rules keeps the entry")
            // writing rules for a game not in the library creates the entry; clearing a missing one is a no-op
            let other = "\(slug)-other"
            try await repo.updateHouseRules(uid: uid, gameId: other, houseRules: nil)
            let noop = try await repo.isInLibrary(uid: uid, gameId: other)
            try await repo.updateHouseRules(uid: uid, gameId: other, houseRules: "x")
            let created = try await repo.isInLibrary(uid: uid, gameId: other)
            note("rules on missing: clearNoop=\(!noop) writeCreates=\(created)")
            expect(!noop && created, "house-rules create/no-op semantics")
            try await repo.updateHouseRules(uid: uid, gameId: other, houseRules: nil)
        } catch { failures.append("library threw \(error)") }

        do { try await repo.addToLibrary(uid: uid, gameId: ""); failures.append("empty gameId accepted"); note("empty gameId accepted") }
        catch { note("addToLibrary empty -> \(errorName(error))") }

        // Remove from My Games: hides it even with a logged match, keeps house rules, re-adding restores
        do {
            try await repo.updateHouseRules(uid: uid, gameId: slug, houseRules: "keep me")
            try await repo.removeFromLibrary(uid: uid, gameId: slug)
            let played = Match(participantIds: [uid], gameId: slug, mode: .versus, result: MatchResult(type: .draw), createdBy: uid)
            let mine = try await repo.getMyGames(uid: uid, matches: [played])
            let lib = try await repo.getLibraryGames(uid: uid)
            let kept = try await repo.getHouseRules(uid: uid, gameId: slug)
            let gone = !mine.contains { $0.id == slug } && !lib.contains { $0.id == slug }
            try await repo.addToLibrary(uid: uid, gameId: slug)
            let back = try await repo.libraryState(uid: uid, gameId: slug)
            note("remove gone=\(gone) rulesKept=\(kept == "keep me") back=\(back == true)")
            expect(gone && kept == "keep me" && back == true, "removeFromLibrary semantics")
            try await repo.updateHouseRules(uid: uid, gameId: slug, houseRules: nil)
        } catch { failures.append("removeFromLibrary threw \(error)") }

        // All Games paging: ordered by title, no repeats across pages, the new game is reachable
        do {
            var listed: [Game] = []
            while listed.count < 500 {
                let page = try await repo.listGames(after: listed.last, limit: 2)
                listed += page
                if page.count < 2 { break }
            }
            let keys = listed.map(\.titleLower)
            let ok = keys == keys.sorted() && Set(listed.map(\.id)).count == listed.count && listed.contains { $0.id == slug }
            note("listGames paged ok=\(ok)")
            expect(ok, "listGames pages the catalog in order without repeats")
        } catch { failures.append("listGames threw \(error)") }

        // 6. search, batch fetch, library listing, My Games union, cover
        do {
            let hits = try await repo.searchGames(query: "  parity \(tag.lowercased().prefix(3))", limit: 5)
            let none = try await repo.searchGames(query: "", limit: 5)
            note("search hit=\(hits.contains { $0.id == slug }) empty=\(none.count)")
            expect(hits.contains { $0.id == slug } && none.isEmpty, "search prefix + empty query")

            let second = try await repo.getOrCreateGame(title: "Aardvark \(tag)", kind: .video, mode: .coop, createdBy: uid)
            let batch = try await repo.getGames(ids: [slug, second.id, "does-not-exist", slug])
            note("batch ids=\(batch.map { $0.id == slug ? "slug" : "second" })")
            expect(batch.count == 2 && batch.first?.id == second.id, "getGames batches, skips missing, sorted by title")

            let m = Match(participantIds: [uid, "friend"], gameId: second.id, mode: .coop, result: MatchResult(type: .coopWin), createdBy: uid)
            let mine = try await repo.getMyGames(uid: uid, matches: [m])
            let lib = try await repo.getLibraryGames(uid: uid)
            note("myGames=\(mine.map { $0.id == slug ? "slug" : "second" }) library=\(lib.map { $0.id == slug ? "slug" : "other" })")
            expect(Set(mine.map(\.id)) == [slug, second.id], "My Games = library ∪ match games")
            expect(lib.map(\.id) == [slug], "library lists only library games")

            try await repo.setCoverPath(gameId: slug, path: "games/\(slug)/cover.jpg")
            let covered = try await repo.getGame(id: slug)
            note("cover=\(covered?.coverPhotoPath == "games/\(slug)/cover.jpg")")
            expect(covered?.coverPhotoPath == "games/\(slug)/cover.jpg", "setCoverPath")
        } catch { failures.append("search/batch/mygames threw \(error)") }
        return (t, failures)
    }
}

enum GamesSelfCheck {
    @MainActor
    static func run() async {
        var failures: [String] = []
        var count = 0
        func check(_ ok: Bool, _ name: String) { count += 1; if !ok { failures.append(name) } }

        // Slug dedupe: casing, punctuation, whitespace all collapse to one id
        check(Game.slugId(from: "Catan") == "catan", "slug basic")
        check(Game.slugId(from: "catan!") == "catan", "slug punctuation")
        check(Game.slugId(from: " CATAN ") == "catan", "slug whitespace/case")
        check(Game.slugId(from: "Mario  Kart 8") == "mario-kart-8", "slug spaces to hyphens")

        // Versus stats
        let me = "me", a = "a", b = "b"
        let t0 = Date(timeIntervalSince1970: 1_000)
        func versus(_ winners: [String], _ others: [String], day: Int, draw: Bool = false) -> Match {
            Match(participantIds: [me] + others, gameId: "g", mode: .versus,
                  result: MatchResult(type: draw ? .draw : .win, winnerUids: draw ? nil : winners),
                  playedAt: t0.addingTimeInterval(Double(day) * 86_400), createdBy: me)
        }
        let matches = [
            versus([me], [a], day: 1),
            versus([a], [a], day: 2),
            versus([me], [b], day: 3),
            versus([me], [a], day: 4),
            versus([], [b], day: 5, draw: true),
            versus([a], [a], day: 6),
            versus([me], [a], day: 7),
            Match(participantIds: ["x", a], gameId: "g", mode: .versus,
                  result: MatchResult(type: .win, winnerUids: ["x"]), createdBy: "x")   // not mine
        ]
        let s = GameStats.compute(matches: matches, uid: me, gameId: "g")
        check(s.versus.wins == 4 && s.versus.losses == 2 && s.versus.draws == 1, "versus record \(s.versus)")
        check(s.versus.winPercent == 57, "win percent")
        check(s.streak == 1, "streak is 1, got \(s.streak)")
        let vsA = s.opponents.first { $0.uid == a }?.record
        check(vsA?.wins == 3 && vsA?.losses == 2, "head-to-head vs a \(String(describing: vsA))")
        check(s.opponents.first?.uid == a, "opponents sorted by games played")
        check(s.cardRecord(mode: .versus) == "4-2-1", "card label includes draws")
        check(GameStats.compute(matches: [], uid: me).cardRecord(mode: .versus) == nil, "empty has no record")

        // A win by someone else is a loss (old bug counted any win)
        let other = Match(participantIds: [me, a], gameId: "g", mode: .versus,
                          result: MatchResult(type: .win, winnerUids: [a]), createdBy: a)
        let s2 = GameStats.compute(matches: [other], uid: me)
        check(s2.versus.wins == 0 && s2.versus.losses == 1 && s2.streak == -1, "loss counted")

        // Co-op
        let coop = [
            Match(participantIds: [me, a], gameId: "c", mode: .coop, result: MatchResult(type: .coopWin), playedAt: t0, createdBy: me),
            Match(participantIds: [me, a], gameId: "c", mode: .coop, result: MatchResult(type: .coopLoss), playedAt: t0.addingTimeInterval(10), createdBy: me),
            Match(participantIds: [me, a], gameId: "c", mode: .coop,
                  result: MatchResult(type: .progress, progressPercent: 40, progressLabel: "Year 2"),
                  playedAt: t0.addingTimeInterval(20), createdBy: me)
        ]
        let s3 = GameStats.compute(matches: coop, uid: me, gameId: "c")
        check(s3.coop.wins == 1 && s3.coop.losses == 1 && s3.versus.isEmpty, "coop record")
        check(s3.latestProgress == "Year 2", "progress is not counted as a win")

        // Upload coordinator: failure, retry with remembered match id, cancel
        let storage = InMemoryStorageService()
        storage.stepDelay = .milliseconds(5)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("selfcheck-\(UUID().uuidString).jpg")
        let jpeg = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 40)).jpegData(withCompressionQuality: 0.8) { ctx in
            UIColor.systemTeal.setFill(); ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        }
        try? jpeg.write(to: tmp)
        let coordinator = MediaUploadCoordinator()
        coordinator.deletesSourceFilesWhenDone = false
        storage.failNextUploads = 1
        coordinator.addItems([PendingMediaItem(url: tmp, type: .photo)])
        await coordinator.startUploads(forMatchId: "m1", storageService: storage)
        check(coordinator.hasFailures, "first upload fails")
        await coordinator.retryFailed()
        let uploaded = coordinator.getSuccessfulUploads()
        check(uploaded.count == 1 && uploaded[0].path.hasPrefix("matches/m1/") && uploaded[0].path.hasSuffix(".jpg"),
              "retry uploads to remembered match as a storage path: \(uploaded.map(\.path))")
        if let path = uploaded.first?.path {
            let bytes = try? await storage.downloadData(path: path)
            check(bytes != nil, "uploaded bytes readable")
        }

        storage.stepDelay = .milliseconds(200)
        coordinator.addItems([PendingMediaItem(url: tmp, type: .photo)])
        let running = Task { await coordinator.startUploads(forMatchId: "m1", storageService: storage) }
        try? await Task.sleep(for: .milliseconds(250))
        if let id = coordinator.pendingItems.last?.id { coordinator.cancelUpload(id) }
        await running.value
        check(coordinator.pendingItems.last?.state == .cancelled, "cancel leaves item cancelled, got \(String(describing: coordinator.pendingItems.last?.state))")
        try? FileManager.default.removeItem(at: tmp)

        // MARK: Repository parity (in-memory always; Firestore emulator when `-gamesEmulator <firestorePort> <authPort>`)
        let tag = String(UUID().uuidString.lowercased().filter(\.isLetter).prefix(8))
        let memory = InMemoryGameRepository()
        let mem = await GameRepositoryParity.run(repo: memory, uid: "parity-user", tag: tag)
        for f in mem.failures { check(false, "in-memory: \(f)") }
        check(mem.failures.isEmpty && !mem.transcript.isEmpty, "in-memory parity scenario")
        var firestoreRan = false
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-gamesEmulator"), i + 2 < args.count, let fsPort = Int(args[i + 1]), let authPort = Int(args[i + 2]) {
            // The app does not configure Firebase in -useInMemory mode (and currently never installs AppDelegate), so do it here.
            FirebaseBootstrap.configureFirebaseIfNeeded()
            let settings = FirestoreSettings()
            settings.cacheSettings = MemoryCacheSettings()
            settings.host = "127.0.0.1:\(fsPort)"
            settings.isSSLEnabled = false
            Firestore.firestore().settings = settings
            Auth.auth().useEmulator(withHost: "127.0.0.1", port: authPort)
            do {
                let uid = try await Auth.auth().signInAnonymously().user.uid
                let fs = await GameRepositoryParity.run(repo: FirestoreGameRepository(), uid: uid, tag: tag)
                for f in fs.failures { check(false, "firestore: \(f)") }
                check(fs.transcript == mem.transcript, "firestore transcript == in-memory transcript\n mem=\(mem.transcript)\n fs=\(fs.transcript)")
                firestoreRan = true
            } catch { check(false, "firestore emulator run: \(error)") }
        }

        // MARK: Upload lifecycle
        let life = InMemoryStorageService()
        life.stepDelay = .milliseconds(30)
        func tempJPEG() -> URL {
            let u = FileManager.default.temporaryDirectory.appendingPathComponent("selfcheck-\(UUID().uuidString).jpg")
            try? jpeg.write(to: u); return u
        }
        // (a) dismiss mid-upload: uploads continue, finished items are attached, temp files are removed
        do {
            let src = tempJPEG()
            var attached: [MediaItem] = []
            var coordinator: MediaUploadCoordinator? = MediaUploadCoordinator()
            coordinator?.addItems([PendingMediaItem(url: src, type: .photo)])
            Task { await coordinator?.startUploads(forMatchId: "life1", storageService: life) }
            try? await Task.sleep(for: .milliseconds(40))
            coordinator?.continueInBackground { attached = $0 }
            coordinator = nil   // the sheet is gone
            await MediaUploadRegistry.shared.waitForAll()
            check(attached.count == 1 && attached[0].thumbPath != nil, "dismissed mid-upload still attaches finished media + thumbnail")
            check(attached.first.map { life.contains(path: $0.path) } == true, "background upload reached storage")
            check(!FileManager.default.fileExists(atPath: src.path), "temp file removed after background upload")
            // (b) deleting the match deletes its media (path + thumbnail)
            let repo = InMemoryMatchRepository()
            let mid = try? await repo.createMatch(Match(participantIds: ["u"], mode: .versus, result: MatchResult(type: .draw), media: attached, createdBy: "u"))
            if let mid, let match = try? await repo.getMatch(id: mid) {
                try? await MediaCleanup.deleteMatchAndMedia(match, matchRepository: repo, storage: life)
                check(life.storedPaths.isEmpty, "match delete removes media objects, left \(life.storedPaths)")
                check((try? await repo.getMatch(id: mid)) == nil, "match deleted")
            } else { check(false, "lifecycle: could not create in-memory match") }
        }
        // (c) Retry while the cancelled attempt is still winding down must not get stuck
        do {
            let src = tempJPEG()
            life.stepDelay = .milliseconds(60)
            let c = MediaUploadCoordinator()
            c.addItems([PendingMediaItem(url: src, type: .photo)])
            Task { await c.startUploads(forMatchId: "life2", storageService: life) }
            try? await Task.sleep(for: .milliseconds(100))
            if let id = c.pendingItems.first?.id { c.cancelUpload(id); c.retry(id) }
            await c.waitUntilSettled()
            if case .done = c.pendingItems.first?.state { check(true, "retry after cancel") } else { check(false, "retry after cancel ends done, got \(String(describing: c.pendingItems.first?.state))") }
            // (d) cancelAndCleanUp deletes uploaded-but-unattached objects and temp files
            let before = life.storedPaths.count
            await c.cancelAndCleanUp(storage: life)
            check(c.pendingItems.isEmpty && life.storedPaths.count < before, "cancelAndCleanUp removes uploaded objects")
            try? FileManager.default.removeItem(at: src)
        }

        let line = failures.isEmpty ? "GAMES_SELF_CHECK: PASS (\(count) checks\(firestoreRan ? ", incl. Firestore emulator parity" : ""))" : "GAMES_SELF_CHECK: FAIL \(failures)"
        NSLog("%@", line)
        // The simulator shares the host filesystem, so this is readable from the Mac.
        let out = args.firstIndex(of: "-selfCheckOut").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "/private/tmp/g5_selfcheck.txt"
        try? line.write(toFile: out, atomically: true, encoding: .utf8)
    }
}
#endif
