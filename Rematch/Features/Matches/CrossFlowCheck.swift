//
//  CrossFlowCheck.swift
//  Rematch
//
//  DEBUG-only: `-useInMemory -runCrossFlowCheck` exercises the same repository calls the UI uses
//  (match create/delete) and checks that tournament progress, game history/head-to-head and the
//  Home rival record follow. Result is written to /private/tmp/i1_crossflow.txt.
//

#if DEBUG
import SwiftUI

enum CrossFlowCheck {
    @MainActor static func run(environment: AppEnvironment) async {
        var lines: [String] = []
        var failures = 0
        func check(_ name: String, _ ok: Bool, _ detail: String = "") {
            lines.append("\(ok ? "PASS" : "FAIL") \(name) \(detail)")
            if !ok { failures += 1 }
        }
        let alice = "user_raptor_001", bob = "user_tricera_002"
        let tid = "tournament_gamenight_001"
        func rival() async -> GameStats.Record {
            let all = (try? await environment.matchRepository.getMatches(for: alice)) ?? []
            return GameStats.compute(matches: all, uid: alice).opponents.first { $0.uid == bob }?.record ?? .init()
        }
        func catan() async -> GameStats {
            let ms = (try? await environment.matchRepository.getMatches(for: alice, gameId: "catan")) ?? []
            return GameStats.compute(matches: ms, uid: alice, gameId: "catan")
        }
        func tournament() async -> Tournament? { try? await environment.tournamentRepository.getTournament(id: tid) }

        let t0 = await tournament(); let r0 = await rival(); let c0 = await catan()
        check("baseline tournament 2/3 ongoing", t0?.coveredGameIds.count == 2 && t0?.status == .ongoing, "\(t0?.coveredGameIds.count ?? -1)/\(t0?.gameIds.count ?? -1) \(String(describing: t0?.status))")

        let now = Date()
        let match = Match(id: "", participantIds: [alice, bob],
                          participants: [Participant(uid: alice, score: nil), Participant(uid: bob, score: nil)],
                          gameId: "catan", gameTitle: "Catan", mode: .versus,
                          result: MatchResult(type: .win, winnerUids: [alice], progressPercent: nil, progressLabel: nil),
                          description: nil, media: [], tournamentId: tid, tournamentRound: 1,
                          playedAt: now, createdBy: alice, createdAt: now, updatedAt: now)
        let id = (try? await environment.matchRepository.createMatch(match)) ?? ""
        check("createMatch returns id", !id.isEmpty, id)

        let t1 = await tournament(); let r1 = await rival(); let c1 = await catan()
        let hist = (try? await environment.matchRepository.getMatches(for: alice, gameId: "catan")) ?? []
        check("tournament progress 3/3 completed after Log match", t1?.coveredGameIds.count == 3 && t1?.status == .completed, "\(t1?.coveredGameIds.count ?? -1) \(String(describing: t1?.status))")
        check("game history contains new match", hist.contains { $0.id == id })
        check("game record wins +1", c1.versus.wins == c0.versus.wins + 1, "\(c0.versus.label)->\(c1.versus.label)")
        check("rival (Home hero) wins +1", r1.wins == r0.wins + 1, "\(r0.label)->\(r1.label)")

        try? await environment.matchRepository.deleteMatch(id: id)
        let t2 = await tournament(); let r2 = await rival(); let c2 = await catan()
        let hist2 = (try? await environment.matchRepository.getMatches(for: alice, gameId: "catan")) ?? []
        check("delete: tournament back to 2/3 ongoing", t2?.coveredGameIds.count == 2 && t2?.status == .ongoing, "\(t2?.coveredGameIds.count ?? -1) \(String(describing: t2?.status))")
        check("delete: game history drops match", !hist2.contains { $0.id == id })
        check("delete: game record restored", c2.versus == c0.versus, "\(c2.versus.label)")
        check("delete: rival record restored", r2 == r0, "\(r2.label)")

        let text = lines.joined(separator: "\n") + "\nCROSSFLOW: \(failures == 0 ? "PASS" : "FAIL") (\(lines.count) checks)\n"
        try? text.write(toFile: "/private/tmp/i1_crossflow.txt", atomically: true, encoding: .utf8)
    }
}
#endif
