//
//  ProfileView.swift
//  Rematch
//
//  Profile tab with user info, sign out, and account deletion (M1)
//

import SwiftUI
import AuthenticationServices

struct ProfileView: View {
    let environment: AppEnvironment
    @State private var user: User?
    @State private var isLoading = true
    @State private var showSignOutConfirm = false
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?
    @State private var copied = false
    @State private var showReauth = false
    @State private var isDeleting = false
    @State private var lifetime: LifetimeStats?
    @State private var showAvatarEditor = false
    
    var body: some View {
        NavigationStack {
            List {
                if user == nil && isLoading {
                    ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
                } else if let user {
                    Section {
                        VStack(spacing: Spacing.md.rawValue) {
                            Button { showAvatarEditor = true } label: {
                                AvatarView(config: user.avatar, size: 100, name: user.displayName, id: user.id)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Edit avatar")
                            .accessibilityHint("Opens the avatar editor")
                            Text(user.displayName).font(.title2.weight(.semibold))
                            Button {
                                copyUserTag(user.userTag)
                            } label: {
                                // Tag then icon, centered as one unit (a Label spreads icon and title apart in a wide row)
                                HStack(spacing: Spacing.xs.rawValue) {
                                    Text("@\(user.userTag)")
                                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                                        .contentTransition(.symbolEffect(.replace))
                                        .accessibilityHidden(true)
                                }
                                .font(.subheadline)
                                .frame(minHeight: 44)
                            }
                            .accessibilityLabel("Copy user tag \(user.userTag)")
                            Button { showAvatarEditor = true } label: {
                                Label("Edit avatar", systemImage: "face.smiling")
                                    .font(.subheadline)
                                    .frame(minHeight: 44)
                            }
                            ShareLink(item: "Add me on Rematch: @\(user.userTag)") {
                                Label("Share my tag", systemImage: "square.and.arrow.up")
                                    .font(.subheadline)
                                    .frame(minHeight: 44)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                    }

                    Section {
                        LifetimeStatsCard(stats: lifetime)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }

                    if let errorMessage {
                        Section {
                            Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                                .font(.footnote).foregroundStyle(.red)
                        }
                    }

                    Section {
                        NavigationLink {
                            FriendsView(environment: environment, embedded: true)
                        } label: {
                            Label("Friends", systemImage: "person.2")
                                .frame(minHeight: 44)
                        }
                    }

                    Section {
                        Button { showSignOutConfirm = true } label: {
                            Label("Sign Out", systemImage: "rectangle.portrait.and.arrow.right")
                                .frame(minHeight: 44)
                        }
                        Button(role: .destructive) { showDeleteConfirm = true } label: {
                            Label(isDeleting ? "Deleting…" : "Delete Account", systemImage: "trash").frame(minHeight: 44)
                        }
                        .disabled(isDeleting)
                    }
                } else {
                    ContentUnavailableView("Not signed in", systemImage: "person.crop.circle.badge.exclamationmark",
                                           description: Text("Please sign in to view your profile."))
                }
            }
            .navigationTitle("Me")
            .refreshable { await loadUser() }
            .task {
                await loadUser()
                #if DEBUG
                if DebugLaunch.has("-openAvatarEditor") { showAvatarEditor = true }
                if DebugLaunch.has("-deleteAccount") {
                    try? await Task.sleep(for: .seconds(2)); await handleDeleteAccount()
                }
                #endif
            }
            .sheet(isPresented: $showAvatarEditor) {
                if let user {
                    AvatarEditorSheet(environment: environment, user: user) { saved in
                        self.user?.avatar = saved
                    }
                }
            }
            .sheet(isPresented: $showReauth) {
                ReauthSheet(environment: environment) {
                    showReauth = false
                    Task { await handleDeleteAccount() }
                }
                .presentationDetents([.medium])
            }
            .confirmationDialog("Sign Out", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
                Button("Sign Out", role: .destructive) { Task { await handleSignOut() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to sign out?")
            }
            .confirmationDialog("Delete Account", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("Delete Account", role: .destructive) { Task { await handleDeleteAccount() } }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will permanently delete your account. This action cannot be undone.")
            }
            .sensoryFeedback(.success, trigger: copied) { _, new in new }
        }
    }
    
    /// Keeps the current profile on screen while refreshing (no spinner flicker on tab appear/pull),
    /// and awaits the work so `.refreshable` shows its spinner for the real duration.
    private func loadUser() async {
        guard let uid = environment.authProvider.currentUserUid else {
            user = nil
            isLoading = false
            return
        }
        if user == nil { isLoading = true }
        defer { isLoading = false }
        do {
            user = try await environment.userRepository.getUser(uid: uid)
            errorMessage = nil
            if let matches = try? await environment.matchRepository.getMatches(for: uid) {
                lifetime = LifetimeStats.calculate(from: matches, playerUid: uid)
            }
        } catch {
            if user == nil { errorMessage = "Couldn't load your profile. Pull to retry." }
        }
    }

    private func handleSignOut() async {
        do {
            try environment.authProvider.signOut()
            environment.refreshAuth()
        } catch {
            errorMessage = "Failed to sign out"
        }
    }
    
    /// Order matters: Firestore rules need an authenticated user, so cleanup happens BEFORE the
    /// auth user is deleted. Firebase demands a recent sign-in for deletion, so when ours is stale
    /// we re-authenticate first (Apple or password) and only then touch any data.
    private func handleDeleteAccount() async {
        guard let uid = environment.authProvider.currentUserUid, !isDeleting else { return }
        errorMessage = nil

        guard environment.authProvider.hasRecentSignIn else {
            showReauth = true
            return
        }

        isDeleting = true
        defer { isDeleting = false }
        do {
            // 1. Firestore cleanup (user document + user-tag lock) while still authenticated.
            //    A missing profile doc must not block deleting the sign-in itself.
            do { try await environment.userRepository.deleteUser(uid: uid) }
            catch UserRepositoryError.notFound { /* nothing to clean up */ }
            // 2. Delete the auth user
            try await environment.authProvider.deleteCurrentUser()
            // 3. Route to onboarding
            try? environment.authProvider.signOut()
            environment.refreshAuth()
        } catch AuthError.requiresRecentLogin {
            showReauth = true
        } catch {
            Haptics.error()
            errorMessage = "Couldn't delete your account: \(error.localizedDescription)"
        }
    }

    private func copyUserTag(_ tag: String) {
        #if os(iOS)
        UIPasteboard.general.string = "@\(tag)"
        #endif
        withAnimation(.snappy) { copied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(.snappy) { copied = false }
        }
    }
}

// MARK: - Re-authentication (before account deletion)

struct ReauthSheet: View {
    let environment: AppEnvironment
    let onReauthenticated: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var errorMessage: String?
    @State private var isWorking = false
    @State private var appleNonce: String?

    private var method: SignInMethod { environment.authProvider.primarySignInMethod }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: Spacing.lg.rawValue) {
                Text("For your security, confirm it's you before we delete your account.")
                    .font(.subheadline).foregroundStyle(.secondary)

                if method == .apple {
                    SignInWithAppleButton(.continue) { request in
                        let nonce = environment.authProvider.generateNonce()
                        appleNonce = nonce
                        request.requestedScopes = []
                        request.nonce = environment.authProvider.hashNonce(nonce)
                    } onCompletion: { result in
                        handleApple(result)
                    }
                    .frame(height: 50)
                } else {
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .padding(.horizontal, Spacing.md.rawValue)
                        .frame(minHeight: 48)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Radius.md.rawValue, style: .continuous))
                    Button {
                        Task { await reauthWithPassword() }
                    } label: {
                        Group { if isWorking { ProgressView() } else { Text("Confirm") } }
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(password.isEmpty || isWorking)
                }

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.red)
                }
                Spacer(minLength: 0)
            }
            .padding(Spacing.lg.rawValue)
            .navigationTitle("Confirm it's you")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    private func reauthWithPassword() async {
        isWorking = true; errorMessage = nil
        defer { isWorking = false }
        do {
            try await environment.authProvider.reauthenticate(password: password)
            onReauthenticated()
        } catch let e as AuthError {
            errorMessage = e.errorDescription
            Haptics.error()
        } catch {
            errorMessage = "Couldn't confirm. Please try again."
            Haptics.error()
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let auth):
            guard let cred = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = cred.identityToken, let token = String(data: tokenData, encoding: .utf8),
                  let nonce = appleNonce else { errorMessage = "Couldn't read the Apple credential."; return }
            let credential = environment.authProvider.createAppleCredential(idToken: token, rawNonce: nonce)
            Task {
                isWorking = true; defer { isWorking = false }
                do {
                    try await environment.authProvider.reauthenticate(appleCredential: credential)
                    onReauthenticated()
                } catch let e as AuthError {
                    errorMessage = e.errorDescription; Haptics.error()
                } catch {
                    errorMessage = "Couldn't confirm. Please try again."; Haptics.error()
                }
            }
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code == .canceled { return }
            errorMessage = "Apple sign-in failed. Please try again."
        }
    }
}

#Preview {
    ProfileView(environment: AppEnvironment(useInMemory: true))
}


/// Matches, win rate and best streak from the shared stats services.
struct LifetimeStatsCard: View {
    let stats: LifetimeStats?

    var body: some View {
        HStack(spacing: 0) {
            stat(value: stats.map { "\($0.matches)" }, label: "Matches")
            Divider().frame(height: 36)
            stat(value: stats?.winRate.map { "\(Int(($0 * 100).rounded()))%" } ?? (stats == nil ? nil : "–"), label: "Win rate")
            Divider().frame(height: 36)
            stat(value: stats.map { "\($0.bestStreak)" }, label: "Best streak")
        }
        .padding(.vertical, Spacing.lg.rawValue)
        .frame(maxWidth: .infinity)
        .cardStyle()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stats.map {
            "\($0.matches) matches, win rate \($0.winRate.map { "\(Int(($0 * 100).rounded())) percent" } ?? "not available"), best streak \($0.bestStreak)"
        } ?? "Loading stats")
    }

    private func stat(value: String?, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value ?? "–").font(.title2.weight(.bold)).monospacedDigit().redacted(reason: value == nil ? .placeholder : [])
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
