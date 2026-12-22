//
//  TournamentRecomputeTests.swift
//  Tests for TournamentEngine.recompute: delete, edit-away, re-arm, round N reopen after N+1 progress.
//  `Sim` mirrors what TournamentMatchCoordinator does inside its transaction (engine outcome ->
//  updates, re-arm only if the next doc is absent, cleanup only if the next doc is untouched).
//

import Foundation

private typealias R = TournamentEngine.RawMatchData

private func raw(_ game: String, _ type: MatchResult.Kind = .win, winners: [String]? = nil, p: [String] = ["a", "b"]) -> R {
    R(gameId: game, resultType: type, winnerUids: type == .win ? (winners ?? [p[0]]) : nil, participantIds: p)
}

private func tournament(id: String = "t", status: TournamentStatus = .ongoing, games: [String] = ["g1", "g2"],
                        recurrence: Recurrence = .none, round: Int = 1) -> Tournament {
    Tournament(id: id, participantIds: ["a", "b"], title: "T", gameIds: games, status: status,
               scheduledDate: Date().addingTimeInterval(3600), recurrence: recurrence, round: round, createdBy: "a")
}

private struct Sim {
    var docs: [String: Tournament] = [:]
    var matches: [String: [R]] = [:]   // tournament id -> matches of its current round
    
    mutating func recompute(_ id: String) {
        guard let fresh = docs[id] else { return }
        let outcome = TournamentEngine.recompute(tournament: fresh, rawMatches: matches[id] ?? [])
        guard outcome.changed, fresh.status != .upcoming else { return }
        docs[id] = outcome.tournament
        let nextId = "\(fresh.id)_r\(fresh.round + 1)"
        if outcome.shouldRearm, docs[nextId] == nil {
            docs[nextId] = TournamentEngine.rearmRecurringTournament(outcome.tournament)
        }
        if outcome.reverted, let next = docs[nextId], TournamentEngine.isUntouchedNextRound(next) {
            docs[nextId] = nil
        }
    }
}

func runTournamentRecomputeTests() {
    print("\n=== TournamentEngine.recompute Tests ===\n")
    
    _test("recompute: ongoing + all covered completes with one history entry; idempotent") {
        let t = tournament()
        let m = [raw("g1"), raw("g2", winners: ["b"]), raw("g1", .progress)]
        let o = TournamentEngine.recompute(tournament: t, rawMatches: m)
        try _assertEqual(o.tournament.status, .completed)
        try _assertEqual(o.tournament.history.count, 1)
        let again = TournamentEngine.recompute(tournament: o.tournament, rawMatches: m)
        try _XCTAssertFalse(again.changed, "second recompute with same matches must be a no-op")
        try _assertEqual(again.tournament.history.count, 1)
    }
    
    _test("recompute: progress matches never cover a game") {
        let o = TournamentEngine.recompute(tournament: tournament(), rawMatches: [raw("g1", .progress), raw("g2", .progress)])
        try _assertEqual(o.tournament.coveredGameIds, [])
        try _assertEqual(o.tournament.status, .ongoing)
    }
    
    _test("delete: removing the only counted match of a completed round reverts it to ongoing") {
        var s = Sim()
        s.docs["t"] = tournament()
        s.matches["t"] = [raw("g1"), raw("g2")]
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.status, .completed)
        s.matches["t"] = [raw("g1")]            // g2's match deleted
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.status, .ongoing)
        try _assertEqual(s.docs["t"]!.coveredGameIds, ["g1"])
        try _assertNil(s.docs["t"]!.completedAt)
        try _assertEqual(s.docs["t"]!.history.count, 0)
    }
    
    _test("delete in an ongoing (not completed) tournament shrinks coverage 2 -> 1 and stays ongoing") {
        var s = Sim()
        s.docs["t"] = tournament(games: ["g1", "g2", "g3"])
        s.matches["t"] = [raw("g1"), raw("g2")]
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.coveredGameIds.count, 2)
        s.matches["t"] = [raw("g1")]
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.coveredGameIds, ["g1"])
        try _assertEqual(s.docs["t"]!.status, .ongoing)
    }
    
    _test("delete with a second counted match for the same game keeps the game covered") {
        var s = Sim()
        s.docs["t"] = tournament()
        s.matches["t"] = [raw("g1"), raw("g1"), raw("g2")]
        s.recompute("t")
        s.matches["t"] = [raw("g1"), raw("g2")]
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.status, .completed)
    }
    
    _test("edit-away: a win edited to progress un-covers the game and reopens the tournament") {
        var s = Sim()
        s.docs["t"] = tournament()
        s.matches["t"] = [raw("g1"), raw("g2")]
        s.recompute("t")
        s.matches["t"] = [raw("g1"), raw("g2", .progress)]
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.status, .ongoing)
        try _assertEqual(s.docs["t"]!.coveredGameIds, ["g1"])
    }
    
    _test("edit-away: changing the game of a counted match un-covers the old game") {
        var s = Sim()
        s.docs["t"] = tournament(games: ["g1", "g2", "g3"])
        s.matches["t"] = [raw("g1"), raw("g2")]
        s.recompute("t")
        s.matches["t"] = [raw("g1"), raw("g3")]     // g2 -> g3
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.coveredGameIds, ["g1", "g3"])
    }
    
    _test("edit away from the tournament: the OLD tournament recomputes without that match") {
        var s = Sim()
        s.docs["old"] = tournament(id: "old")
        s.docs["new"] = tournament(id: "new")
        s.matches["old"] = [raw("g1"), raw("g2")]
        s.recompute("old")
        try _assertEqual(s.docs["old"]!.status, .completed)
        // the g2 match moved to "new"
        s.matches["old"] = [raw("g1")]
        s.matches["new"] = [raw("g2")]
        s.recompute("old"); s.recompute("new")
        try _assertEqual(s.docs["old"]!.status, .ongoing)
        try _assertEqual(s.docs["new"]!.coveredGameIds, ["g2"])
    }
    
    _test("edit that flips the winner of a completed tournament updates the history winner in place") {
        var s = Sim()
        s.docs["t"] = tournament()
        s.matches["t"] = [raw("g1", winners: ["a"]), raw("g2", winners: ["a"])]
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.history.last?.winnerUids ?? [], ["a"])
        s.matches["t"] = [raw("g1", winners: ["b"]), raw("g2", winners: ["b"])]
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.history.count, 1)
        try _assertEqual(s.docs["t"]!.history.last?.winnerUids ?? [], ["b"])
    }
    
    _test("upcoming tournament: coverage is derived but status is untouched; completes after start + recompute") {
        let up = tournament(status: .upcoming)
        let o = TournamentEngine.recompute(tournament: up, rawMatches: [raw("g1"), raw("g2")])
        try _assertEqual(o.tournament.status, .upcoming)
        try _assertEqual(o.tournament.coveredGameIds, ["g1", "g2"])
        var s = Sim()
        s.docs["t"] = TournamentEngine.startTournament(up)
        s.matches["t"] = [raw("g1"), raw("g2")]
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.status, .completed)
    }
    
    _test("re-arm: completing a recurring round creates exactly one next round; re-run does not duplicate") {
        var s = Sim()
        s.docs["t"] = tournament(recurrence: .weekly)
        s.matches["t"] = [raw("g1"), raw("g2")]
        s.recompute("t")
        try _assertNotNil(s.docs["t_r2"])
        try _assertEqual(s.docs["t_r2"]!.round, 2)
        try _assertEqual(s.docs["t_r2"]!.coveredGameIds, [])
        s.recompute("t")
        try _assertEqual(s.docs.count, 2)
    }
    
    _test("re-arm: reverting round 1 removes the untouched next round; re-completing recreates it") {
        var s = Sim()
        s.docs["t"] = tournament(recurrence: .weekly)
        s.matches["t"] = [raw("g1"), raw("g2")]
        s.recompute("t")
        s.matches["t"] = [raw("g1")]
        s.recompute("t")
        try _assertNil(s.docs["t_r2"], "untouched next round must not linger as a duplicate")
        s.matches["t"] = [raw("g1"), raw("g2")]
        s.recompute("t")
        try _assertNotNil(s.docs["t_r2"])
    }
    
    _test("round N reopen after N+1 progress: next round (with progress) is kept and never reset") {
        var s = Sim()
        s.docs["t"] = tournament(recurrence: .weekly)
        s.matches["t"] = [raw("g1"), raw("g2")]
        s.recompute("t")
        // round 2 is ongoing with one covered game
        var r2 = s.docs["t_r2"]!
        r2.status = .ongoing
        s.docs["t_r2"] = r2
        s.matches["t_r2"] = [raw("g1")]
        s.recompute("t_r2")
        try _assertEqual(s.docs["t_r2"]!.coveredGameIds, ["g1"])
        // reopen round 1, then complete again
        s.matches["t"] = [raw("g1")]
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.status, .ongoing)
        try _assertNotNil(s.docs["t_r2"], "round 2 has progress, so it must survive")
        s.matches["t"] = [raw("g1"), raw("g2")]
        s.recompute("t")
        try _assertEqual(s.docs["t"]!.status, .completed)
        try _assertEqual(s.docs["t_r2"]!.coveredGameIds, ["g1"], "re-completing round 1 must not reset round 2 coverage")
    }
    
    _test("winner tally ignores winners who are not participants") {
        let w = TournamentEngine.determineWinner(from: [raw("g1", winners: ["ghost"]), raw("g2", winners: ["a"])], participants: ["a", "b"])
        try _assertEqual(w.winnerUids ?? [], ["a"])
    }
    
    _test("applyCountedMatch / re-arm no longer crash on bad input") {
        let t = tournament()
        let r = TournamentEngine.applyCountedMatch(
            to: t, matchResult: MatchResult(type: .progress, winnerUids: nil, progressPercent: 10, progressLabel: nil), gameId: "g1")
        try _assertEqual(r.tournament.coveredGameIds, [])
        let next = TournamentEngine.rearmRecurringTournament(t)
        try _assertEqual(next.round, 2)
    }
    
    _test("ReminderPlanner.plans: weekly gives 4 weekly occurrences from the first; one-off gives 1") {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "America/New_York")!
        let now = cal.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: 9))!
        let date = cal.date(from: DateComponents(year: 2026, month: 1, day: 5, hour: 0))!
        var t = tournament(recurrence: .weekly)
        t.scheduledDate = date
        t.reminderTime = ReminderTime(hour: 19, minute: 0)
        let plans = ReminderPlanner.plans(for: t, now: now, calendar: cal)
        try _assertEqual(plans.count, 4)
        try _assertEqual(plans[0].components.day ?? 0, 5)
        try _assertEqual(plans[3].components.day ?? 0, 26)
        try _assertEqual(plans[3].components.hour ?? 0, 19)
        t.recurrence = .none
        try _assertEqual(ReminderPlanner.plans(for: t, now: now, calendar: cal).count, 1)
    }
    
    _test("HeadToHead: a win where both players are on the winning side counts for neither") {
        let m = Match(participantIds: ["a", "b"], mode: .versus,
                      result: MatchResult(type: .win, winnerUids: ["a", "b"], progressPercent: nil, progressLabel: nil), createdBy: "a")
        let h = HeadToHeadStats.calculateSummary(from: [m], player1Uid: "a", player2Uid: "b")
        try _assertEqual(h.player1Wins, 0)
        try _assertEqual(h.player2Wins, 0)
    }
    
    _test("CoopStats.getLatestProgress picks the newest regardless of input order") {
        func p(_ pct: Int, _ ago: TimeInterval) -> Match {
            Match(participantIds: ["a", "b"], mode: .coop,
                  result: MatchResult(type: .progress, winnerUids: nil, progressPercent: pct, progressLabel: nil),
                  playedAt: Date().addingTimeInterval(-ago), createdBy: "a")
        }
        let latest = CoopStats.getLatestProgress(from: [p(10, 300), p(60, 10), p(30, 100)])
        try _assertEqual(latest?.result.progressPercent ?? -1, 60)
    }
    
    _test("TournamentCountsOption: only tournaments containing every match player are eligible") {
        let a = Tournament(id: "x", participantIds: ["a", "b"], title: "X", gameIds: ["g1"], status: .ongoing, createdBy: "a")
        let b = Tournament(id: "y", participantIds: ["a", "c"], title: "Y", gameIds: ["g1"], status: .ongoing, createdBy: "a")
        try _assertEqual(TournamentCountsOption.eligible([a, b], matchParticipantIds: ["a", "b"]).map(\.id), ["x"])
    }
}
