//
//  DemoTournamentView.swift
//  Rematch
//
//  Interactive practice tournament: Start -> Ongoing -> tick games -> Completed. Local state only.
//

import SwiftUI

struct DemoTournamentView: View {
    let myName: String
    let onNext: () -> Void

    private struct DemoGame: Identifiable {
        let id: String
        var winner: String?
    }

    private let rival = "Jordan Lee"
    @State private var started = false
    @State private var games: [DemoGame] = ["Chess", "Mario Kart", "Catan"].map { DemoGame(id: $0) }
    @State private var showConfetti = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var me: String { myName.trimmingCharacters(in: .whitespaces).isEmpty ? "You" : myName }
    private var doneCount: Int { games.filter { $0.winner != nil }.count }
    private var completed: Bool { doneCount == games.count }
    private var myWins: Int { games.filter { $0.winner == me }.count }
    private var champion: String { myWins * 2 >= games.count ? me : rival }

    private var status: String { completed ? "Completed" : (started ? "Ongoing" : "Not started") }

    var body: some View {
        ZStack {
            StepScaffold(
                title: completed ? "Champion Crowned" : "Try a Tournament",
                subtitle: completed ? "Log each game as it's played and the scoreboard keeps itself. Again, nothing here was saved."
                                    : (started ? "Tap each game to play it out. Wins tick the checklist." : "Bundle a few games into one night and track who comes out on top.")
            ) {
                Section {
                    LabeledContent("Status") {
                        Text(status).contentTransition(.interpolate)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        ProgressView(value: Double(doneCount), total: Double(games.count))
                            .tint(completed ? Brand.gold : .accentColor)
                        Text("\(doneCount) of \(games.count) games played")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } header: {
                    HStack(spacing: 8) {
                        Image(systemName: "trophy.fill").foregroundStyle(Brand.gold)
                        Text("Game Night")
                    }
                    .font(.headline).textCase(nil).foregroundStyle(.primary)
                }
                Section("Games") {
                    ForEach($games) { $g in row($g) }
                }
                if completed {
                    Section("Champion") {
                        HStack(spacing: 12) {
                            InitialsAvatar(name: champion, size: 40, ring: true)
                            Text(champion).font(.headline)
                            Spacer()
                            Image(systemName: "trophy.fill").foregroundStyle(Brand.gold).font(.title2)
                        }
                    }
                }
            } actions: {
                if completed {
                    Button(action: onNext) { ActionLabel("Continue") }.primaryAction()
                } else if !started {
                    Button { withAnimation(.snappy) { started = true } } label: { ActionLabel("Start Tournament") }
                        .primaryAction()
                    Button(action: onNext) { Text("Skip Demo").frame(minHeight: 44) }
                        .buttonStyle(.borderless).font(.subheadline)
                } else {
                    Button(action: onNext) { Text("Skip Demo").frame(minHeight: 44) }
                        .buttonStyle(.borderless).font(.subheadline)
                }
            }
            if showConfetti { ConfettiView().ignoresSafeArea() }
        }
        .sensoryFeedback(.selection, trigger: doneCount)
        .sensoryFeedback(.success, trigger: completed)
        .onAppear {
            #if DEBUG
            if DebugLaunch.has("-demoStarted") || DebugLaunch.has("-demoDone") { started = true }
            if DebugLaunch.has("-demoDone") {
                for i in games.indices { games[i].winner = i == 1 ? rival : me }
                showConfetti = true
            }
            #endif
        }
    }

    private func row(_ g: Binding<DemoGame>) -> some View {
        let done = g.wrappedValue.winner != nil
        return Button {
            guard started, !done else { return }
            // Alternate winners so the demo shows a real contest: me, rival, me
            let order = doneCount
            withAnimation(.snappy) {
                g.wrappedValue.winner = order == 1 ? rival : me
            }
            if doneCount == games.count, !reduceMotion { showConfetti = true }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(done ? Brand.forest : .secondary)
                    .contentTransition(.symbolEffect(.replace))
                Text(g.wrappedValue.id).foregroundStyle(.primary)
                Spacer()
                if let w = g.wrappedValue.winner {
                    Text(w == me ? "You won" : "\(rival.split(separator: " ").first ?? "") won")
                        .font(.subheadline).foregroundStyle(.secondary)
                } else if started {
                    Text("Tap to play").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!started)
        .accessibilityLabel("\(g.wrappedValue.id), \(done ? "played" : "not played")")
    }
}
