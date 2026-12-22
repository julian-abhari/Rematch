//
//  WelcomeView.swift
//  Rematch
//
//  Gradient hero header, app name, two buttons. Everything else is plain system UI.
//

import SwiftUI

struct WelcomeView: View {
    let onCreate: () -> Void
    let onSignIn: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            ScrollView { content }.scrollBounceBehavior(.basedOnSize)
        } else {
            content
        }
    }

    private var content: some View {
        VStack(spacing: 0) {
            hero
            VStack(spacing: 12) {
                Text("Keep score with your friends.")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 12)
                Button(action: onCreate) { Text("Create account") }
                    .buttonStyle(.pill)
                Button(action: onSignIn) { Text("Sign in") }
                    .buttonStyle(.pill(.secondary))
            }
            .padding(.horizontal, 24)
            .padding(.top, 28)
            .padding(.bottom, 16)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var hero: some View {
        VStack(spacing: 14) {
            Image(systemName: "arrow.triangle.2.circlepath")
                .font(.system(size: 56, weight: .semibold))
                .accessibilityHidden(true)
            Text("Rematch")
                .font(.largeTitle.weight(.bold))
                .accessibilityAddTraits(.isHeader)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 280)
        .padding(.top, 60)
        .padding(.bottom, 24)
        .background(
            UnevenRoundedRectangle(bottomLeadingRadius: 36, bottomTrailingRadius: 36, style: .continuous)
                .fill(Brand.accent)
                .ignoresSafeArea(edges: .top)
        )
    }
}

#Preview {
    ZStack { Color(.systemGroupedBackground).ignoresSafeArea(); WelcomeView(onCreate: {}, onSignIn: {}) }
}
