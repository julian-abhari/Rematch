//
//  DinoEmptyState.swift
//  Rematch
//
//  Friendly empty state: dino, headline, message, optional primary CTA.
//

import SwiftUI

struct DinoEmptyState: View {
    var emoji = "🦖"
    let title: String
    let message: String
    var actionTitle: String?
    var actionSymbol = "plus"
    var action: (() -> Void)?
    var compact = false

    @ScaledMetric(relativeTo: .largeTitle) private var emojiSize: CGFloat = 64

    var body: some View {
        VStack(spacing: GamesTheme.spacingMD) {
            Text(emoji)
                .font(.system(size: compact ? emojiSize * 0.6 : emojiSize))
                .accessibilityHidden(true)
            Text(title).font(.title3.bold()).multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            if let actionTitle, let action {
                Button(action: action) {
                    Label(actionTitle, systemImage: actionSymbol)
                        .frame(minHeight: GamesTheme.minHitSize)
                        .padding(.horizontal, GamesTheme.spacingSM)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding(GamesTheme.spacingXL)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .contain)
    }
}

#Preview("Empty") {
    DinoEmptyState(title: "No games yet", message: "Add a game you play.", actionTitle: "Add your first game") {}
}
