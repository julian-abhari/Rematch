//
//  WelcomeView.swift
//  Rematch
//
//  First-run welcome in the style of a system setup screen: title, three feature rows,
//  primary action pinned at the bottom.
//

import SwiftUI

struct WelcomeView: View {
    let onCreate: () -> Void
    let onSignIn: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @ScaledMetric(relativeTo: .title) private var iconWidth: CGFloat = 40

    private struct Feature: Identifiable {
        let id: String
        let symbol: String
        let tint: Color
        let text: String
    }

    private let features: [Feature] = [
        Feature(id: "Keep score", symbol: "person.2.fill", tint: Brand.forest,
                text: "Track who beats who, in video games and board games."),
        Feature(id: "Run tournaments", symbol: "trophy.fill", tint: Brand.gold,
                text: "Bundle a few games into one night and crown a champion."),
        Feature(id: "Play together", symbol: "gamecontroller.fill", tint: Brand.shield,
                text: "Log co-op progress and see what your friends are up to."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Welcome to Rematch")
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Settle it. Keep score. Run it back.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 48)

                VStack(alignment: .leading, spacing: 24) {
                    ForEach(Array(features.enumerated()), id: \.element.id) { i, f in
                        HStack(alignment: .top, spacing: 16) {
                            Image(systemName: f.symbol)
                                .font(.title)
                                .foregroundStyle(f.tint)
                                .frame(width: iconWidth)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(f.id).font(.headline)
                                Text(f.text).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .opacity(appeared ? 1 : 0)
                        .offset(y: appeared || reduceMotion ? 0 : 12)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.4).delay(0.1 + Double(i) * 0.08), value: appeared)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
            if typeSize.isAccessibilitySize { actions.padding(.horizontal, 24) }
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !typeSize.isAccessibilitySize {
                actions
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(Brand.parchment)
            }
        }
        .onAppear { appeared = true }
    }

    private var actions: some View {
        VStack(spacing: 8) {
            Button(action: onCreate) { ActionLabel("Create Account") }
                .primaryAction()
            Button(action: onSignIn) { ActionLabel("Sign In") }
                .secondaryAction()
        }
    }
}

#Preview {
    WelcomeView(onCreate: {}, onSignIn: {})
        .background(Brand.parchment)
}
