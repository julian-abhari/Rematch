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

        let line = failures.isEmpty ? "GAMES_SELF_CHECK: PASS (\(count) checks)" : "GAMES_SELF_CHECK: FAIL \(failures)"
        NSLog("%@", line)
        // The simulator shares the host filesystem, so this is readable from the Mac.
        try? line.write(toFile: "/private/tmp/g5_selfcheck.txt", atomically: true, encoding: .utf8)
    }
}
#endif
