//
//  DemoMatchView.swift
//  Rematch
//
//  Interactive practice match. Pure local state: nothing is saved.
//

import SwiftUI

struct DemoMatchView: View {
    let myName: String
    let onNext: () -> Void

    private let rival = "Jordan Lee"
    private let games = ["Chess", "Mario Kart", "Catan"]

    @State private var game = "Chess"
    @State private var winner: Winner?
    @State private var saved = false
    @State private var showConfetti = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Winner { case me, rival }

    private var me: String { myName.trimmingCharacters(in: .whitespaces).isEmpty ? "You" : myName }

    var body: some View {
        ZStack {
            StepScaffold(
                title: saved ? "That's a Match" : "Try a Match",
                subtitle: saved ? "Every result lands on your feed and your rivalry record. This one was just practice, so nothing was saved."
                                : "Here's how logging a result feels. Pick the game, tap the winner."
            ) {
                if saved { result } else { form }
            } actions: {
                if saved {
                    Button(action: onNext) { ActionLabel("Continue") }.primaryAction()
                } else {
                    Button { save() } label: { ActionLabel("Save Match") }
                        .primaryAction()
                        .disabled(winner == nil)
                    Button(action: onNext) { Text("Skip Demo").frame(minHeight: 44) }
                        .buttonStyle(.borderless)
                        .font(.subheadline)
                }
            }
            if showConfetti { ConfettiView().ignoresSafeArea() }
        }
        .sensoryFeedback(.selection, trigger: winner)
        .sensoryFeedback(.selection, trigger: game)
        .sensoryFeedback(.success, trigger: saved)
        .onAppear {
            #if DEBUG
            if DebugLaunch.has("-demoDone") { winner = .me; saved = true; showConfetti = true }
            if DebugLaunch.has("-demoPicked") { winner = .me }
            #endif
        }
    }

    // MARK: Form

    @ViewBuilder private var form: some View {
        Section("Game") {
            Picker("Game", selection: $game) {
                ForEach(games, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        Section("Who Won?") {
            contender(name: me, tag: .me)
            contender(name: rival, tag: .rival)
        }
    }

    private func contender(name: String, tag: Winner) -> some View {
        let selected = winner == tag
        return Button {
            withAnimation(.snappy) { winner = tag }
        } label: {
            HStack(spacing: 12) {
                InitialsAvatar(name: name, size: 36)
                Text(name).foregroundStyle(.primary)
                Spacer()
                if selected {
                    Image(systemName: "trophy.fill").foregroundStyle(Brand.gold)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name)\(selected ? ", winner" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Result

    @ViewBuilder private var result: some View {
        let winnerName = winner == .rival ? rival : me
        let loserName = winner == .rival ? me : rival
        Section {
            HStack(spacing: 12) {
                InitialsAvatar(name: winnerName, size: 44, ring: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(winnerName == "You" ? "You win" : "\(winnerName) wins").font(.headline)
                    Text("over \(loserName)").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "trophy.fill").foregroundStyle(Brand.gold).font(.title2)
            }
            LabeledContent("Game", value: game)
            LabeledContent("Played", value: "Just now")
        } footer: {
            Label("Practice run, not saved", systemImage: "checkmark.circle")
        }
    }

    private func save() {
        withAnimation(.snappy) { saved = true }
        if !reduceMotion { showConfetti = true }
    }
}
