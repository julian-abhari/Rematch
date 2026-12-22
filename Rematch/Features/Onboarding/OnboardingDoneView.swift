//
//  OnboardingDoneView.swift
//  Rematch
//
//  Final step: celebratory hand-off to Home.
//

import SwiftUI

struct OnboardingDoneView: View {
    let name: String
    let onFinish: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var showConfetti = false

    private var firstName: String { name.split(separator: " ").first.map(String.init) ?? "" }

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                Spacer(minLength: 24)
                VStack(spacing: 28) {
                    ZStack {
                        Circle().fill(Brand.accent).frame(width: 132, height: 132)
                            .shadow(color: Brand.violet.opacity(0.5), radius: 30, y: 14)
                        Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1).frame(width: 132, height: 132)
                        Image(systemName: "checkmark")
                            .font(.system(size: 56, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .symbolEffect(.bounce, value: appeared)
                    }
                    .scaleEffect(appeared ? 1 : 0.5)
                    .opacity(appeared ? 1 : 0)

                    VStack(spacing: 10) {
                        Text(firstName.isEmpty ? "You're in." : "You're in, \(firstName).")
                            .font(.system(.largeTitle, design: .rounded).weight(.heavy))
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text("Log your first match, start a tournament, or just see what your friends are up to.")
                            .font(.system(.body, design: .rounded))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .opacity(appeared ? 1 : 0)
                    .offset(y: appeared ? 0 : 16)
                }
                .padding(.horizontal, 24)
                Spacer()
                Button(action: onFinish) { Text("Go to Home") }
                    .buttonStyle(.pill)
                    .padding(.horizontal, 24).padding(.bottom, 12)
                    .opacity(appeared ? 1 : 0)
            }
            if showConfetti { ConfettiView().ignoresSafeArea() }
        }
        .sensoryFeedback(.success, trigger: appeared)
        .onAppear {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.7).delay(0.1)) { appeared = true }
            if !reduceMotion { showConfetti = true }
        }
    }
}
