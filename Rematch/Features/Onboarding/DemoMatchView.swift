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
                title: saved ? "That's a match." : "Try a match",
                subtitle: saved ? "Every result lands on your feed and your rivalry record. This one was just practice, so nothing was saved."
                                : "Here's how logging a result feels. Pick the game, tap the winner."
            ) {
                if saved { resultCard.transition(.scale(scale: 0.92).combined(with: .opacity)) } else { form }
            } actions: {
                if saved {
                    Button(action: onNext) { Text("Next") }.buttonStyle(.pill)
                } else {
                    Button { save() } label: { Text("Save match") }
                        .buttonStyle(.pill)
                        .disabled(winner == nil)
                    Button(action: onNext) { Text("Skip demo") }.buttonStyle(TextLinkStyle())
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

    private var form: some View {
        VStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("Game")
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(games, id: \.self) { g in
                            Button { game = g } label: {
                                Text(g)
                                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                                    .padding(.horizontal, 16).frame(minHeight: 44)
                                    .foregroundStyle(game == g ? .white : .primary)
                                    .background(
                                        Capsule(style: .continuous).fill(game == g ? AnyShapeStyle(Brand.accent) : AnyShapeStyle(Color.primary.opacity(0.07)))
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                sectionLabel("Who won?")
                HStack(spacing: 12) {
                    contender(name: me, tag: .me)
                    contender(name: rival, tag: .rival)
                }
            }
        }
        .padding(20)
        .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(.background.opacity(0.8)))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Color.primary.opacity(0.08)))
        .shadow(color: Brand.violet.opacity(0.12), radius: 24, y: 10)
    }

    private func sectionLabel(_ text: String) -> some View {
        Text(text).font(.system(.footnote, design: .rounded).weight(.semibold)).foregroundStyle(.secondary)
            .textCase(.uppercase).tracking(0.6)
    }

    private func contender(name: String, tag: Winner) -> some View {
        let selected = winner == tag
        return Button {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { winner = tag }
        } label: {
            VStack(spacing: 10) {
                ZStack(alignment: .topTrailing) {
                    InitialsAvatar(name: name, size: 64, ring: selected)
                    if selected {
                        Image(systemName: "crown.fill")
                            .font(.caption.weight(.bold)).foregroundStyle(.white)
                            .padding(6).background(Brand.warm, in: Circle())
                            .offset(x: 8, y: -8)
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                Text(name)
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .lineLimit(2).multilineTextAlignment(.center)
                    .foregroundStyle(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16).padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(selected ? Brand.violet.opacity(0.14) : Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(selected ? AnyShapeStyle(Brand.accent) : AnyShapeStyle(Color.clear), lineWidth: 2))
            .scaleEffect(selected ? 1.03 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(name)\(selected ? ", winner" : "")")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Result

    private var resultCard: some View {
        let winnerName = winner == .rival ? rival : me
        let loserName = winner == .rival ? me : rival
        return VStack(spacing: 18) {
            HStack {
                Label(game, systemImage: "gamecontroller.fill")
                    .font(.system(.footnote, design: .rounded).weight(.semibold))
                Spacer()
                Text("Just now").font(.system(.footnote, design: .rounded)).opacity(0.8)
            }
            HStack(spacing: 16) {
                InitialsAvatar(name: winnerName, size: 72, ring: true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(winnerName == "You" ? "You win" : "\(winnerName) wins")
                        .font(.system(.title2, design: .rounded).weight(.heavy))
                        .fixedSize(horizontal: false, vertical: true)
                    Text("over \(loserName)")
                        .font(.system(.subheadline, design: .rounded)).opacity(0.85)
                }
                Spacer(minLength: 0)
            }
            Label("Practice run, not saved", systemImage: "checkmark.circle")
                .font(.system(.caption, design: .rounded).weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(.white.opacity(0.2), in: Capsule())
        }
        .foregroundStyle(.white)
        .padding(22)
        .background(LinearGradient(colors: [Brand.violet, Brand.magenta, Brand.orange], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .shadow(color: Brand.magenta.opacity(0.4), radius: 28, y: 14)
    }

    private func save() {
        withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { saved = true }
        if !reduceMotion { showConfetti = true }
    }
}
