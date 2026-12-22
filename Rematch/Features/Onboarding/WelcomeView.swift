//
//  WelcomeView.swift
//  Rematch
//
//  Full-bleed gradient welcome with a floating glass-card hero.
//

import SwiftUI

struct WelcomeView: View {
    let onCreate: () -> Void
    let onSignIn: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 60
    @State private var appeared = false

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                ScrollView { content }.scrollBounceBehavior(.basedOnSize)
            } else {
                content
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, .dark) // hero is always light-on-dark
        .onAppear { withAnimation(.spring(response: 0.8, dampingFraction: 0.85).delay(0.1)) { appeared = true } }
    }

    private var content: some View {
        VStack(spacing: 0) {
            if !typeSize.isAccessibilitySize {
                WelcomeHero()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 12)
                    .opacity(appeared ? 1 : 0)
                    .scaleEffect(appeared ? 1 : 0.92)
            } else {
                Spacer(minLength: 0)
            }

            VStack(spacing: 28) {
                VStack(spacing: 12) {
                    Text("Rematch")
                        .font(.system(size: titleSize, weight: .heavy, design: .rounded))
                        .tracking(-1.5)
                        .minimumScaleFactor(0.5)
                        .lineLimit(1)
                        .foregroundStyle(.white)
                        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
                    Text("Settle it. Keep score.\nRun it back.")
                        .font(.system(.title3, design: .rounded).weight(.medium))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.white.opacity(0.85))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)

                VStack(spacing: 12) {
                    Button(action: onCreate) { Text("Create account") }
                        .buttonStyle(.pill(.white))
                    Button(action: onSignIn) { Text("Sign in") }
                        .buttonStyle(.pill(.glass))
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
            .padding(.top, 8)
            .opacity(appeared ? 1 : 0)
            .offset(y: appeared ? 0 : 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Hero

/// Overlapping glassy cards and chips drifting gently. Respects Reduce Motion.
private struct WelcomeHero: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var float = false

    private let designSize = CGSize(width: 330, height: 330)

    var body: some View {
        GeometryReader { proxy in
            let scale = min(1.15, proxy.size.width / designSize.width, proxy.size.height / designSize.height)
            ZStack {
                tournamentCard
                    .rotationEffect(.degrees(7))
                    .offset(x: 52, y: float ? -108 : -98)
                matchCard
                    .rotationEffect(.degrees(-5))
                    .offset(x: -14, y: float ? 14 : 24)
                streakChip
                    .rotationEffect(.degrees(-8))
                    .offset(x: -96, y: float ? -118 : -128)
                rematchChip
                    .rotationEffect(.degrees(6))
                    .offset(x: 88, y: float ? 126 : 114)
            }
            .frame(width: designSize.width, height: designSize.height)
            .scaleEffect(scale)
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 3.2).repeatForever(autoreverses: true)) { float = true }
        }
        .accessibilityHidden(true)
    }

    private var matchCard: some View {
        VStack(spacing: 14) {
            HStack {
                Label("Chess", systemImage: "crown.fill")
                    .font(.system(.footnote, design: .rounded).weight(.semibold))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                Text("Final")
                    .font(.system(.caption2, design: .rounded).weight(.bold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(.white.opacity(0.18), in: Capsule())
                    .foregroundStyle(.white)
            }
            HStack(spacing: 14) {
                VStack(spacing: 6) {
                    InitialsAvatar(name: "Maya Chen", size: 56, ring: true)
                    Text("Maya").font(.system(.caption, design: .rounded).weight(.semibold))
                }
                Text("3 – 2")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .lineLimit(1).minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
                VStack(spacing: 6) {
                    InitialsAvatar(name: "Theo Park", size: 56)
                    Text("Theo").font(.system(.caption, design: .rounded).weight(.semibold))
                }
            }
            .foregroundStyle(.white)
        }
        .padding(18)
        .frame(width: 250)
        .glassCard(radius: 28)
    }

    private var tournamentCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Game Night", systemImage: "trophy.fill")
                .font(.system(.footnote, design: .rounded).weight(.semibold))
                .foregroundStyle(.white)
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(i < 2 ? AnyShapeStyle(Brand.warm) : AnyShapeStyle(Color.white.opacity(0.25)))
                        .frame(height: 6)
                }
            }
            Text("2 of 3 games played")
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(.white.opacity(0.75))
        }
        .padding(14)
        .frame(width: 170, alignment: .leading)
        .glassCard(radius: 22)
    }

    private var streakChip: some View {
        Label("4 win streak", systemImage: "flame.fill")
            .font(.system(.footnote, design: .rounded).weight(.bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(Brand.warm, in: Capsule())
            .shadow(color: Brand.orange.opacity(0.5), radius: 12, y: 6)
    }

    private var rematchChip: some View {
        Label("Rematch?", systemImage: "arrow.clockwise")
            .font(.system(.subheadline, design: .rounded).weight(.bold))
            .foregroundStyle(Brand.indigo)
            .padding(.horizontal, 14).padding(.vertical, 9)
            .background(.white, in: Capsule())
            .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
    }
}

#Preview {
    ZStack { GradientBackground(style: .hero); WelcomeView(onCreate: {}, onSignIn: {}) }
}
