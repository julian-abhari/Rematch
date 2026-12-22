//
//  OnboardingDoneView.swift
//  Rematch
//
//  Final step: hand-off to Home.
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
            ScrollView {
                VStack(spacing: 20) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 80))
                        .foregroundStyle(Brand.forest)
                        .symbolEffect(.bounce, value: appeared)
                        .accessibilityHidden(true)
                    VStack(spacing: 8) {
                        Text(firstName.isEmpty ? "You're All Set" : "You're All Set, \(firstName)")
                            .font(.largeTitle.bold())
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text("Log your first match, start a tournament, or see what your friends are up to.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 96)
                .frame(maxWidth: .infinity)
                .opacity(appeared ? 1 : 0)
            }
            .scrollBounceBehavior(.basedOnSize)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button(action: onFinish) { ActionLabel("Go to Home") }
                    .primaryAction()
                    .padding(.horizontal, 24).padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                    .background(Brand.parchment)
            }
            if showConfetti { ConfettiView().ignoresSafeArea() }
        }
        .sensoryFeedback(.success, trigger: appeared)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { appeared = true }
            if !reduceMotion { showConfetti = true }
        }
    }
}
