//
//  GameStats.swift
//  Rematch
//
//  Pure stats logic for a game (record, win %, streak, per-opponent head-to-head).
//  No UI or Firebase here so it can be self-checked (see GamesSelfCheck.swift).
//

import Foundation

struct GameStats: Equatable {
    struct Record: Equatable {
        var wins = 0
        var losses = 0
        var draws = 0

        var total: Int { wins + losses + draws }
        var isEmpty: Bool { total == 0 }
        /// Win percentage 0...100, nil when there are no games.
        var winPercent: Int? {
            total == 0 ? nil : Int((Double(wins) / Double(total) * 100).rounded())
        }
        /// "12-4" (or "12-4-1" when draws exist).
        var label: String { draws > 0 ? "\(wins)-\(losses)-\(draws)" : "\(wins)-\(losses)" }
    }

    struct Opponent: Identifiable, Equatable {
        let uid: String
        var record = Record()
        var id: String { uid }
    }

    enum Outcome { case win, loss, draw }

    var versus = Record()
    var coop = Record()
    /// Positive: current win streak; negative: current loss streak; 0: none (or last result was a draw).
    var streak = 0
    var latestProgress: String?
    /// Head-to-head vs each other participant, most games first.
    var opponents: [Opponent] = []

    /// Record shown on cards: versus W-L for versus games, team W-L for co-op.
    func cardRecord(mode: GameMode) -> String? {
        let r = mode == .coop ? coop : versus
        return r.isEmpty ? nil : r.label
    }

    static func compute(matches: [Match], uid: String, gameId: String? = nil) -> GameStats {
        var stats = GameStats()
        var opponents: [String: Opponent] = [:]
        var timeline: [(date: Date, outcome: Outcome)] = []
        var latestProgressDate = Date.distantPast

        for match in matches where match.participantIds.contains(uid) {
            if let gameId, match.gameId != gameId { continue }
            let winners = match.result.winnerUids ?? []

            switch match.result.type {
            case .win, .draw:
                let outcome: Outcome
                if match.result.type == .draw {
                    outcome = .draw
                } else {
                    outcome = winners.contains(uid) ? .win : .loss
                }
                apply(outcome, to: &stats.versus)
                timeline.append((match.playedAt, outcome))

                for other in match.participantIds where other != uid {
                    var opp = opponents[other] ?? Opponent(uid: other)
                    switch outcome {
                    case .draw: opp.record.draws += 1
                    case .win:
                        // Same team win (both listed as winners) is not head-to-head.
                        if winners.contains(other) { continue }
                        opp.record.wins += 1
                    case .loss:
                        if !winners.contains(other) { continue }
                        opp.record.losses += 1
                    }
                    opponents[other] = opp
                }
            case .coopWin:
                apply(.win, to: &stats.coop)
                timeline.append((match.playedAt, .win))
            case .coopLoss:
                apply(.loss, to: &stats.coop)
                timeline.append((match.playedAt, .loss))
            case .progress:
                if match.playedAt >= latestProgressDate {
                    latestProgressDate = match.playedAt
                    stats.latestProgress = match.result.progressLabel
                        ?? match.result.progressPercent.map { "\($0)%" }
                }
            }
        }

        stats.opponents = opponents.values.sorted {
            $0.record.total != $1.record.total ? $0.record.total > $1.record.total : $0.uid < $1.uid
        }

        let ordered = timeline.sorted { $0.date > $1.date }
        if let first = ordered.first, first.outcome != .draw {
            let run = ordered.prefix { $0.outcome == first.outcome }.count
            stats.streak = first.outcome == .win ? run : -run
        }
        return stats
    }

    private static func apply(_ outcome: Outcome, to record: inout Record) {
        switch outcome {
        case .win: record.wins += 1
        case .loss: record.losses += 1
        case .draw: record.draws += 1
        }
    }
}
