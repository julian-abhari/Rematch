//
//  ReminderStatsTests.swift
//  Rematch - tests for ReminderPlanner, re-arm dates and streak stats
//
//  Run with Tools/run-engine-tests.sh (compiled against the REAL sources).
//

import Foundation

private func nyCalendar() -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/New_York")!
    return c
}

private func nyDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
    nyCalendar().date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

private func tournament(date: Date?, recurrence: Recurrence = .none, status: TournamentStatus = .upcoming,
                        reminder: ReminderTime? = ReminderTime(hour: 19, minute: 0)) -> Tournament {
    Tournament(id: "t1", participantIds: ["a", "b"], title: "Game Night", gameIds: ["chess"],
               status: status, scheduledDate: date, recurrence: recurrence, reminderTime: reminder, createdBy: "a")
}

private func versus(_ id: String, daysAgo: Int, winner: String?, draw: Bool = false) -> Match {
    let when = Date(timeIntervalSince1970: 1_800_000_000 - Double(daysAgo) * 86400)
    let result = draw ? MatchResult(type: .draw, winnerUids: nil, progressPercent: nil, progressLabel: nil)
                      : MatchResult(type: .win, winnerUids: winner.map { [$0] }, progressPercent: nil, progressLabel: nil)
    return Match(id: id, participantIds: ["me", "you"], mode: .versus, result: result,
                 playedAt: when, createdBy: "me", createdAt: when, updatedAt: when)
}

func runReminderAndStatsTests() {
    print("\n=== Reminder planner + stats tests ===\n")
    let cal = nyCalendar()
    
    _test("reminder: completed tournament has no reminder") {
        try _assertNil(ReminderPlanner.plan(for: tournament(date: nyDate(2026, 6, 1), status: .completed), now: nyDate(2026, 5, 1), calendar: cal))
    }
    _test("reminder: no reminderTime means no reminder") {
        try _assertNil(ReminderPlanner.plan(for: tournament(date: nyDate(2026, 6, 1), reminder: nil), now: nyDate(2026, 5, 1), calendar: cal))
    }
    _test("reminder: past one-off date is not scheduled") {
        try _assertNil(ReminderPlanner.plan(for: tournament(date: nyDate(2026, 4, 1)), now: nyDate(2026, 5, 1), calendar: cal))
    }
    _test("reminder: future one-off uses floating wall-clock components (no time zone)") {
        let plan = ReminderPlanner.plan(for: tournament(date: nyDate(2026, 6, 1)), now: nyDate(2026, 5, 1), calendar: cal)
        try _assertEqual(plan?.components.month, 6)
        try _assertEqual(plan?.components.day, 1)
        try _assertEqual(plan?.components.hour, 19)
        try _assertNil(plan?.components.timeZone)
    }
    _test("reminder: no scheduled date reminds tomorrow at the reminder time") {
        let plan = ReminderPlanner.plan(for: tournament(date: nil), now: nyDate(2026, 5, 1, 20), calendar: cal)
        try _assertEqual(plan?.components.day, 2)
        try _assertEqual(plan?.components.hour, 19)
    }
    _test("reminder: past weekly anchor rolls to next same weekday in the future") {
        let anchor = nyDate(2026, 3, 2)  // Monday
        let now = nyDate(2026, 5, 6)     // Wednesday
        let plan = ReminderPlanner.plan(for: tournament(date: anchor, recurrence: .weekly), now: now, calendar: cal)!
        let fire = cal.date(from: plan.components)!
        try _assertTrue(fire > now, "must be in the future")
        try _assertEqual(cal.component(.weekday, from: fire), 2, "still Monday")
        try _assertEqual(plan.components.hour, 19)
    }
    _test("reminder: 19:00 stays 19:00 across the spring-forward DST change") {
        // Anchor Sunday Mar 1 (EST). Next occurrence is Sunday Mar 8, the DST day (EDT).
        let plan = ReminderPlanner.plan(for: tournament(date: nyDate(2026, 3, 1), recurrence: .weekly), now: nyDate(2026, 3, 4), calendar: cal)!
        try _assertEqual(plan.components.day, 8)
        try _assertEqual(plan.components.hour, 19, "wall clock preserved")
        try _assertEqual(plan.components.minute, 0)
    }
    _test("reminder: 19:00 stays 19:00 across the fall-back DST change") {
        let plan = ReminderPlanner.plan(for: tournament(date: nyDate(2026, 10, 25), recurrence: .weekly), now: nyDate(2026, 10, 28), calendar: cal)!
        try _assertEqual(plan.components.month, 11)
        try _assertEqual(plan.components.day, 1)
        try _assertEqual(plan.components.hour, 19)
    }
    _test("reminder: monthly anchor on the 31st rolls forward without going to the past") {
        let now = nyDate(2026, 2, 10)
        let plan = ReminderPlanner.plan(for: tournament(date: nyDate(2026, 1, 31), recurrence: .monthly), now: now, calendar: cal)!
        try _assertTrue(cal.date(from: plan.components)! > now)
        try _assertEqual(plan.components.hour, 19)
    }
    _test("re-arm: late completion yields a future scheduled date") {
        var t = tournament(date: nyDate(2026, 1, 5), recurrence: .weekly, status: .completed)
        t.round = 1
        let now = nyDate(2026, 3, 1)
        let next = TournamentEngine.rearmRecurringTournament(t, now: now)
        try _assertTrue(next.scheduledDate! > now)
        try _assertEqual(next.round, 2)
        try _assertEqual(next.id, "t1_r2", "deterministic id")
    }
    _test("re-arm: monthly on the 31st does not drift (stepped from the original date)") {
        let t = tournament(date: nyDate(2026, 1, 31), recurrence: .monthly, status: .completed)
        let next = TournamentEngine.rearmRecurringTournament(t, now: nyDate(2026, 3, 15))
        let comps = Calendar.current.dateComponents([.month, .day], from: next.scheduledDate!)
        try _assertTrue(next.scheduledDate! > nyDate(2026, 3, 15))
        try _assertTrue((comps.day ?? 0) >= 28)
    }
    
    // MARK: Stats
    
    _test("stats: current win streak is the latest run regardless of input order") {
        let ms = [versus("1", daysAgo: 4, winner: "you"), versus("2", daysAgo: 3, winner: "me"),
                  versus("3", daysAgo: 2, winner: "me"), versus("4", daysAgo: 1, winner: "me")]
        try _assertEqual(HeadToHeadStats.calculateCurrentStreak(from: ms, playerUid: "me"), 3)
        try _assertEqual(HeadToHeadStats.calculateCurrentStreak(from: ms.reversed(), playerUid: "me"), 3)
    }
    _test("stats: loss streak accumulates (L3) and longest loss is tracked") {
        let ms = [versus("1", daysAgo: 5, winner: "me"), versus("2", daysAgo: 4, winner: "you"),
                  versus("3", daysAgo: 3, winner: "you"), versus("4", daysAgo: 2, winner: "you")]
        let info = HeadToHeadStats.calculateStreakInfo(from: ms, playerUid: "me")
        try _assertEqual(info.currentStreak, -3)
        try _assertEqual(info.longestLossStreak, 3)
        try _assertEqual(info.longestWinStreak, 1)
        let overall = StreakStats.calculateOverallStreaks(from: ms, playerUid: "me")
        try _assertEqual(overall.currentLossStreak, -3)
        try _assertEqual(overall.displayString, "L3")
    }
    _test("stats: a draw resets the current streak") {
        let ms = [versus("1", daysAgo: 3, winner: "me"), versus("2", daysAgo: 2, winner: "me"),
                  versus("3", daysAgo: 1, winner: nil, draw: true)]
        try _assertEqual(HeadToHeadStats.calculateCurrentStreak(from: ms, playerUid: "me"), 0)
        try _assertEqual(StreakStats.calculateOverallStreaks(from: ms, playerUid: "me").longestWinStreak, 2)
    }
    _test("stats: progress results and matches without the player are ignored") {
        let progress = Match(id: "p", participantIds: ["me", "you"], mode: .coop,
                             result: MatchResult(type: .progress, winnerUids: nil, progressPercent: 40, progressLabel: nil),
                             playedAt: Date(timeIntervalSince1970: 1_800_000_000), createdBy: "me")
        let other = Match(id: "o", participantIds: ["x", "y"], mode: .versus,
                          result: MatchResult(type: .win, winnerUids: ["x"], progressPercent: nil, progressLabel: nil),
                          playedAt: Date(timeIntervalSince1970: 1_800_000_100), createdBy: "x")
        let ms = [versus("1", daysAgo: 2, winner: "me"), progress, other]
        try _assertEqual(StreakStats.calculateOverallStreaks(from: ms, playerUid: "me").currentWinStreak, 1)
    }
    _test("stats: co-op wins/losses count for overall streaks but not head-to-head") {
        let w = Match(id: "w", participantIds: ["me", "you"], mode: .coop,
                      result: MatchResult(type: .coopWin, winnerUids: ["me", "you"], progressPercent: nil, progressLabel: nil),
                      playedAt: Date(timeIntervalSince1970: 1_800_000_000), createdBy: "me")
        try _assertEqual(StreakStats.calculateOverallStreaks(from: [w], playerUid: "me").currentWinStreak, 1)
        try _assertEqual(HeadToHeadStats.calculateCurrentStreak(from: [w], playerUid: "me"), 0)
    }
    
    _test("lifetime stats: matches, win rate and best streak; draws count as played, progress is ignored") {
        let ms = [versus("a", daysAgo: 5, winner: "me"), versus("b", daysAgo: 4, winner: "me"), versus("c", daysAgo: 3, winner: "x"),
                  versus("d", daysAgo: 2, winner: nil, draw: true), versus("e", daysAgo: 1, winner: "me")]
        let all = ms.map { m -> Match in var c = m; c.participantIds = ["me", "x"]; return c }
        let s = LifetimeStats.calculate(from: all, playerUid: "me")
        try _assertEqual(s.matches, 5); try _assertEqual(s.wins, 3); try _assertEqual(s.bestStreak, 2)
        try _assertEqual(s.winRate, 0.6)
        try _assertEqual(LifetimeStats.calculate(from: [], playerUid: "me").winRate, nil)
    }

    // MARK: Friends feed
    
    _test("feed: matches returned by two chunks are deduped and own matches dropped") {
        let a = versus("m1", daysAgo: 1, winner: "x")
        var fm = a; fm.participantIds = ["f1", "f2"]
        var mn = a; mn.id = "m2"; mn.participantIds = ["me", "f1"]
        let friendsMatch = fm, mine = mn
        let result = try? awaitSync { try await FriendsFeedService.fetchFriendsFeed(friendIds: ["f1", "f2"], currentUserId: "me") { _ in [friendsMatch, mine] } }
        try _assertEqual(result?.count, 1)
        try _assertEqual(result?.first?.id, "m1")
    }

    _test("feed: 65 friends are queried in 3 chunks of <=30; limit is applied AFTER merge, newest first") {
        let friends = (0..<65).map { "f\($0)" }
        let seenChunks = ChunkLog()
        let result = try? awaitSync {
            try await FriendsFeedService.fetchFriendsFeed(friendIds: friends, currentUserId: "me", limit: 3) { chunk in
                seenChunks.add(chunk.count)
                // each chunk returns its own friend's match; the NEWEST one lives in the LAST chunk
                let idx = Int(chunk[0].dropFirst())! / 30
                var m = versus("m\(idx)", daysAgo: 10 - idx, winner: "x")
                m.participantIds = [chunk[0], "other"]
                return [m]
            }
        }
        try _assertEqual(seenChunks.sizes.sorted(), [5, 30, 30])
        try _assertEqual(result?.map(\.id), ["m2", "m1", "m0"])
        let limited = try? awaitSync {
            try await FriendsFeedService.fetchFriendsFeed(friendIds: friends, currentUserId: "me", limit: 1) { chunk in
                let idx = Int(chunk[0].dropFirst())! / 30
                var m = versus("m\(idx)", daysAgo: 10 - idx, winner: "x"); m.participantIds = [chunk[0], "other"]
                return [m]
            }
        }
        try _assertEqual(limited?.map(\.id), ["m2"])
    }

    _test("feed: merge of live chunk snapshots dedupes, drops own matches, sorts and limits") {
        var shared = versus("s", daysAgo: 2, winner: "x"); shared.participantIds = ["f1", "f40"]
        var mine = versus("mine", daysAgo: 0, winner: "x"); mine.participantIds = ["me", "f1"]
        var newer = versus("n", daysAgo: 1, winner: "x"); newer.participantIds = ["f40", "f41"]
        let merged = FriendsFeedService.merge(chunks: [[shared, mine], [shared, newer]], currentUserId: "me")
        try _assertEqual(merged.map(\.id), ["n", "s"])
        try _assertEqual(FriendsFeedService.merge(chunks: [[shared, mine], [shared, newer]], currentUserId: "me", limit: 1).map(\.id), ["n"])
        try _assertEqual(FriendsFeedService.chunkQueryLimit(for: 30), 90)
    }
}

/// Blocks on an async call (test harness only).
private func awaitSync<T>(_ body: @escaping () async throws -> T) throws -> T {
    var out: Result<T, Error>?
    let sem = DispatchSemaphore(value: 0)
    Task {
        do { out = .success(try await body()) } catch { out = .failure(error) }
        sem.signal()
    }
    sem.wait()
    return try out!.get()
}

private final class ChunkLog: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var sizes: [Int] = []
    func add(_ n: Int) { lock.lock(); sizes.append(n); lock.unlock() }
}
