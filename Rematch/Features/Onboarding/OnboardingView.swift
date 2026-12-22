//
//  OnboardingView.swift
//  Rematch
//
//  Onboarding container: owns the step state machine, background, progress, and transitions.
//  Steps live in sibling files: WelcomeView, AuthStepView, ProfileStepView, AvatarStepView, DemoMatchView,
//  DemoTournamentView, AddFriendStepView, OnboardingDoneView.
//

import SwiftUI

// MARK: - Steps

enum OnboardingStep: Int, CaseIterable {
    case welcome, auth, profile, avatar, demoMatch, demoTournament, addFriend, done

    /// Steps shown in the progress indicator (everything between welcome and done).
    static let progressSteps: [OnboardingStep] = [.auth, .profile, .avatar, .demoMatch, .demoTournament, .addFriend]
    var progressIndex: Int? { Self.progressSteps.firstIndex(of: self) }

    /// DEBUG: `-onboardingStep <0-7 | name>` (0 welcome, 1 auth, 2 profile, 3 avatar, 4 demoMatch, 5 demoTournament, 6 addFriend, 7 done) jumps straight to a step for screenshots.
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
        ZStack {
            if step == .welcome {
                Color(.systemGroupedBackground).ignoresSafeArea()
            } else {
                GradientBackground()
            }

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
        }
        .sensoryFeedback(.selection, trigger: step)
    }

    // MARK: Header (back + progress)

    private var header: some View {
        ZStack {
            if let idx = step.progressIndex {
                ProgressCapsules(count: OnboardingStep.progressSteps.count, index: idx)
            }
            HStack {
                if step == .auth {
                    Button { go(.welcome, forward: false) } label: {
                        Image(systemName: "chevron.left")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .tint(.primary)
                    .accessibilityLabel("Back")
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
                    .font(.subheadline)
                    .tint(.secondary)
                    .frame(minHeight: 44)
                }
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 44)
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
                            displayName: $displayName, userTag: $userTag) { go(.avatar) }
        case .avatar:
            AvatarStepView(environment: environment, displayName: displayName) { go(.demoMatch) }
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
