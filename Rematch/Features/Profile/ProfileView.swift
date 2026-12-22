//
//  ProfileView.swift
//  Rematch
//
//  Profile tab with user info, sign out, and account deletion (M1)
//

import SwiftUI
import FirebaseAuth

struct ProfileView: View {
    let environment: AppEnvironment
    @State private var user: User?
    @State private var isLoading = true
    @State private var showSignOutConfirm = false
    @State private var showDeleteConfirm = false
    @State private var errorMessage: String?
    @State private var copied = false
    
    var body: some View {
        NavigationStack {
            List {
                if isLoading {
                    ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
                } else if let user {
                    Section {
                        VStack(spacing: Spacing.md.rawValue) {
                            AvatarView(config: user.avatar, size: 100, name: user.displayName, id: user.id)
                            Text(user.displayName).font(.title2.weight(.semibold))
                            Button {
                                copyUserTag(user.userTag)
                            } label: {
                                Label("@\(user.userTag)", systemImage: copied ? "checkmark" : "doc.on.doc")
                                    .font(.subheadline)
                                    .contentTransition(.symbolEffect(.replace))
                                    .frame(minHeight: 44)
                            }
                            .accessibilityLabel("Copy user tag \(user.userTag)")
                        }
                        .frame(maxWidth: .infinity)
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
                            Label("Delete Account", systemImage: "trash").frame(minHeight: 44)
                        }
                    }
                } else {
                    ContentUnavailableView("Not signed in", systemImage: "person.crop.circle.badge.exclamationmark",
                                           description: Text("Please sign in to view your profile."))
                }
            }
            .navigationTitle("Me")
            .refreshable { loadUser() }
            .onAppear {
                loadUser()
                #if DEBUG
                if DebugLaunch.has("-deleteAccount") {
                    Task { try? await Task.sleep(for: .seconds(2)); await handleDeleteAccount() }
                }
                #endif
            }
            .confirmationDialog("Sign Out", isPresented: $showSignOutConfirm) {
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
    
    private func loadUser() {
        isLoading = true
        errorMessage = nil
        
        guard let uid = environment.authProvider.currentUserUid else {
            user = nil
            isLoading = false
            return
        }
        
        Task {
            do {
                user = try await environment.userRepository.getUser(uid: uid)
            } catch {
                errorMessage = "Failed to load profile"
                user = nil
            }
            
            isLoading = false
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
    
    /// Order matters: Firestore rules need an authenticated user, so cleanup must happen BEFORE the
    /// auth user is deleted. To avoid losing data when Firebase demands a recent login, check that
    /// first and abort before touching anything.
    private func handleDeleteAccount() async {
        guard let uid = environment.authProvider.currentUserUid else { return }
        errorMessage = nil

        guard environment.authProvider.hasRecentSignIn else {
            Haptics.error()
            errorMessage = AuthError.requiresRecentLogin.errorDescription
            return
        }

        do {
            // 1. Firestore cleanup (user document + user-tag lock) while still authenticated
            try await environment.userRepository.deleteUser(uid: uid)
            // 2. Delete the auth user
            try await environment.authProvider.deleteCurrentUser()
            // 3. Route to onboarding
            try? environment.authProvider.signOut()
            environment.refreshAuth()
        } catch {
            Haptics.error()
            errorMessage = "Failed to delete account: \(error.localizedDescription)"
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

// MARK: - Profile Menu Item

struct ProfileMenuItem: View {
    let icon: String
    let title: String
    var color: Color = .secondary
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack {
                Image(systemName: icon)
                    .foregroundColor(color)
                    .frame(width: 30)
                
                Text(title)
                    .font(.body)
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(10)
        }
        .accessibilityLabel(title)
    }
}

#Preview {
    ProfileView(environment: AppEnvironment(useInMemory: true))
}
