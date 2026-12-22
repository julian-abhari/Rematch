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
                title: completed ? "Champion crowned." : "Try a tournament",
                subtitle: completed ? "Brackets and round robins run themselves: just log each game as it's played. Again, nothing here was saved."
                                    : (started ? "Tap each game to play it out. Wins tick the checklist." : "Bundle a few games into one night and track who comes out on top.")
            ) {
                card
            } actions: {
                if completed {
                    Button(action: onNext) { Text("Next") }.buttonStyle(.pill)
                } else if !started {
                    Button { withAnimation(.spring(response: 0.45, dampingFraction: 0.8)) { started = true } } label: { Text("Start tournament") }
                        .buttonStyle(.pill)
                    Button(action: onNext) { Text("Skip demo") }.buttonStyle(TextLinkStyle())
                } else {
                    Button(action: onNext) { Text("Skip demo") }.buttonStyle(TextLinkStyle())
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

    private var card: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Label("Game Night", systemImage: "trophy.fill")
                    .font(.system(.title3, design: .rounded).weight(.heavy))
                Spacer()
                Text(status)
                    .font(.system(.caption, design: .rounded).weight(.bold))
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.white.opacity(0.2), in: Capsule())
                    .contentTransition(.interpolate)
            }

            HStack(spacing: -10) {
                InitialsAvatar(name: me, size: 36, ring: true)
                InitialsAvatar(name: rival, size: 36, ring: true)
            }

            // Gradient progress
            VStack(alignment: .leading, spacing: 6) {
                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.25))
                        Capsule().fill(.white)
                            .frame(width: proxy.size.width * CGFloat(doneCount) / CGFloat(games.count))
                            .animation(.spring(response: 0.5, dampingFraction: 0.8), value: doneCount)
                    }
                }
                .frame(height: 8)
                Text("\(doneCount) of \(games.count) games played")
                    .font(.system(.caption, design: .rounded).weight(.semibold)).opacity(0.9)
            }

            VStack(spacing: 8) {
                ForEach($games) { $g in row($g) }
            }

            if completed {
                HStack(spacing: 12) {
                    InitialsAvatar(name: champion, size: 44, ring: true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Champion").font(.system(.caption, design: .rounded).weight(.semibold)).opacity(0.85)
                        Text(champion).font(.system(.headline, design: .rounded).weight(.heavy))
                    }
                    Spacer()
                    Image(systemName: "trophy.fill").font(.title2)
                }
                .padding(14)
                .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .transition(.scale(scale: 0.9).combined(with: .opacity))
            }
        }
        .foregroundStyle(.white)
        .padding(22)
        .background(LinearGradient(colors: completed ? [Brand.magenta, Brand.orange] : [Brand.violet, Brand.magenta],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: Brand.violet.opacity(0.4), radius: 28, y: 14)
        .animation(.easeInOut(duration: 0.4), value: completed)
    }

    private func row(_ g: Binding<DemoGame>) -> some View {
        let done = g.wrappedValue.winner != nil
        return Button {
            guard started, !done else { return }
            // Alternate winners so the demo shows a real contest: me, rival, me
            let order = doneCount
            withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) {
                g.wrappedValue.winner = order == 1 ? rival : me
            }
            if doneCount == games.count, !reduceMotion { showConfetti = true }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .contentTransition(.symbolEffect(.replace))
                Text(g.wrappedValue.id)
                    .font(.system(.body, design: .rounded).weight(.semibold))
                Spacer()
                if let w = g.wrappedValue.winner {
                    Text(w == me ? "You won" : "\(rival.split(separator: " ").first ?? "") won")
                        .font(.system(.caption, design: .rounded).weight(.bold)).opacity(0.9)
                } else if started {
                    Text("Tap to play").font(.system(.caption, design: .rounded)).opacity(0.75)
                }
            }
            .padding(.horizontal, 14).frame(minHeight: 52)
            .background(.white.opacity(done ? 0.28 : 0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .opacity(started || done ? 1 : 0.65)
        }
        .buttonStyle(.plain)
        .disabled(!started)
        .accessibilityLabel("\(g.wrappedValue.id), \(done ? "played" : "not played")")
    }
}
