//
//  EmptyStateIllustration.swift
//  Rematch
//
//  Friendly empty state: SF Symbol on a soft gradient disc, headline, message, optional CTA.
//

import SwiftUI

/// Symbol composed on a soft gradient disc.
struct EmptyStateArt: View {
    var symbol = "gamecontroller.fill"
    var secondarySymbol: String?
    var size: CGFloat = 96

    var body: some View {
        ZStack {
            Circle()
                .fill(LinearGradient(
                    colors: [Color.accentColor.opacity(0.22), Color.accentColor.opacity(0.07)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(Color.accentColor.opacity(0.15), lineWidth: 1)
            Image(systemName: symbol)
                .font(.system(size: size * 0.4, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .symbolRenderingMode(.hierarchical)
            if let secondarySymbol {
                Image(systemName: secondarySymbol)
                    .font(.system(size: size * 0.2, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(size * 0.08)
                    .background(Circle().fill(Color.accentColor))
                    .overlay(Circle().strokeBorder(Color(.systemBackground), lineWidth: 2))
                    .offset(x: size * 0.3, y: size * 0.3)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct EmptyStateIllustration: View {
    var symbol = "gamecontroller.fill"
    var secondarySymbol: String?
    let title: String
    let message: String
    var actionTitle: String?
    var actionSymbol = "plus"
    var action: (() -> Void)?
    var compact = false

    @ScaledMetric(relativeTo: .largeTitle) private var artSize: CGFloat = 96

    var body: some View {
        VStack(spacing: GamesTheme.spacingMD) {
            EmptyStateArt(symbol: symbol, secondarySymbol: secondarySymbol,
                          size: compact ? artSize * 0.65 : artSize)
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
    EmptyStateIllustration(symbol: "dice.fill", secondarySymbol: "plus", title: "No games yet", message: "Add a game you play.", actionTitle: "Add your first game") {}
}
