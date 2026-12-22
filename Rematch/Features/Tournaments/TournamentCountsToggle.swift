//
//  TournamentCountsToggle.swift
//  Rematch
//
//  PRD §3: logging any match for a game that is in an ongoing tournament offers a
//  "Counts toward <tournament>" option (default on). Drop-in row for NewMatchSheet.
//

import SwiftUI

/// One tournament -> a toggle; several -> a picker with "None". `selection` is the chosen tournament id
/// (nil = does not count). Renders nothing when there are no candidates.
struct TournamentCountsToggle: View {
    let candidates: [Tournament]
    @Binding var selection: String?
    
    var body: some View {
        if candidates.count == 1, let tournament = candidates.first {
            Toggle(isOn: Binding(
                get: { selection == tournament.id },
                set: { selection = $0 ? tournament.id : nil }
            )) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Counts toward \(tournament.title)")
                    Text("Round \(tournament.round) · \(tournament.coveredGameIds.count)/\(tournament.gameIds.count) games played")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 44)
            .accessibilityHint("When on, this match counts toward the tournament")
        } else if candidates.count > 1 {
            Picker("Counts toward", selection: $selection) {
                Text("No tournament").tag(String?.none)
                ForEach(candidates) { t in Text(t.title).tag(String?.some(t.id)) }
            }
            .frame(minHeight: 44)
        }
    }
}

#Preview {
    Form {
        TournamentCountsToggle(
            candidates: [Tournament(id: "t", participantIds: ["a", "b"], title: "Game Night", gameIds: ["chess", "catan"], coveredGameIds: ["chess"], status: .ongoing, createdBy: "a")],
            selection: .constant("t"))
    }
}
