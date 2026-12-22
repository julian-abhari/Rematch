//
//  OnboardingView.swift
//  Rematch
//
//  Onboarding container: owns the step state machine, background, progress, and transitions.
//  Steps live in sibling files: WelcomeView, AuthStepView, ProfileStepView, DemoMatchView,
//  DemoTournamentView, AddFriendStepView, OnboardingDoneView.
//

import SwiftUI

// MARK: - Steps

enum OnboardingStep: Int, CaseIterable {
    case welcome, auth, profile, demoMatch, demoTournament, addFriend, done

    /// Steps shown in the progress indicator (everything between welcome and done).
    static let progressSteps: [OnboardingStep] = [.auth, .profile, .demoMatch, .demoTournament, .addFriend]
    var progressIndex: Int? { Self.progressSteps.firstIndex(of: self) }

    /// DEBUG: `-onboardingStep <0-6 | name>` jumps straight to a step for screenshots.
    static var debugStart: OnboardingStep? {
        #if DEBUG
        guard let v = DebugLaunch.value(after: "-onboardingStep") else { return nil }
        if let n = Int(v) { return OnboardingStep(rawValue: n) }
        return Self.allCases.first { "\($0)".lowercased() == v.lowercased() }
        #else
        return nil
        #endif
    }
}

enum AuthMode { case signUp, signIn }

// MARK: - Container

struct OnboardingView: View {
    @ObservedObject var environment: AppEnvironment
    @State private var step: OnboardingStep
    @State private var forward = true
    @State private var authMode: AuthMode = .signUp
    /// Name Apple handed us on first sign-in; prefills the profile step.
    @State private var suggestedName = ""
    /// Profile values carried to later steps.
    @State private var displayName = ""
    @State private var userTag = ""

    init(environment: AppEnvironment) {
        self.environment = environment
        // Signed in but profile incomplete -> resume at the first incomplete step (claim your tag).
        let initial: OnboardingStep = environment.isSignedIn ? .profile : .welcome
        _step = State(initialValue: OnboardingStep.debugStart ?? initial)
    }

    var body: some View {
        VStack(spacing: 0) {
            if step != .welcome && step != .done {
                header
                    .transition(.opacity)
            }
            ZStack {
                stepView
                    .id(step)
                    .transition(.asymmetric(
                        insertion: .push(from: forward ? .trailing : .leading).combined(with: .opacity),
                        removal: .push(from: forward ? .trailing : .leading).combined(with: .opacity)))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Brand.parchment.ignoresSafeArea())
        .sensoryFeedback(.selection, trigger: step)
    }

    // MARK: Header (back + progress)

    private var header: some View {
        VStack(spacing: 4) {
            HStack {
                if step == .auth {
                    Button { go(.welcome, forward: false) } label: {
                        Label("Back", systemImage: "chevron.backward")
                    }
                    .buttonStyle(.borderless)
                }
                Spacer()
                if step == .profile && environment.isSignedIn {
                    // Wrong Apple ID / email? Don't strand the user on the profile step.
                    Button("Not you? Sign out") {
                        try? environment.authProvider.signOut()
                        environment.refreshAuth()
                        environment.needsOnboarding = true
                        go(.welcome, forward: false)
                    }
                    .buttonStyle(.borderless)
                    .font(.subheadline)
                }
            }
            .frame(minHeight: 44)
            if let idx = step.progressIndex {
                StepProgress(count: OnboardingStep.progressSteps.count, index: idx)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    // MARK: Steps

    @ViewBuilder private var stepView: some View {
        switch step {
        case .welcome:
            WelcomeView(
                onCreate: { authMode = .signUp; go(.auth) },
                onSignIn: { authMode = .signIn; go(.auth) })
        case .auth:
            AuthStepView(environment: environment, mode: $authMode, suggestedName: $suggestedName) { alreadyComplete in
                if alreadyComplete {
                    environment.needsOnboarding = false
                } else {
                    go(.profile)
                }
            }
        case .profile:
            ProfileStepView(environment: environment, suggestedName: suggestedName,
                            displayName: $displayName, userTag: $userTag) { go(.demoMatch) }
        case .demoMatch:
            DemoMatchView(myName: displayName) { go(.demoTournament) }
        case .demoTournament:
            DemoTournamentView(myName: displayName) { go(.addFriend) }
        case .addFriend:
            AddFriendStepView(environment: environment, myTag: userTag) { go(.done) }
        case .done:
            OnboardingDoneView(name: displayName) {
                // Flips RootView to TabNavigationView
                environment.needsOnboarding = false
            }
        }
    }

    private func go(_ next: OnboardingStep, forward: Bool = true) {
        self.forward = forward
        withAnimation(.spring(response: 0.5, dampingFraction: 0.88)) { step = next }
    }
}

// MARK: - Preview

#Preview {
    OnboardingView(environment: AppEnvironment(useInMemory: true))
}
