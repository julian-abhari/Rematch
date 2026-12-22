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
                        Circle().fill(Brand.accent).frame(width: 112, height: 112)
                        Image(systemName: "checkmark")
                            .font(.system(size: 48, weight: .bold))
                            .foregroundStyle(.white)
                            .symbolEffect(.bounce, value: appeared)
                    }
                    .opacity(appeared ? 1 : 0)

                    VStack(spacing: 10) {
                        Text(firstName.isEmpty ? "You're in." : "You're in, \(firstName).")
                            .font(.largeTitle.weight(.bold))
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text("Your account is ready.")
                            .font(.body)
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
