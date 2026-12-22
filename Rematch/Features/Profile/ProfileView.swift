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
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Avatar and user tag
                    if isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 40)
                    } else if let user = user {
                        VStack(spacing: 12) {
                            DinoAvatarView(config: user.avatar, size: 100)
                            
                            Text(user.displayName)
                                .font(.title2)
                                .fontWeight(.semibold)
                            
                            HStack {
                                Text("@\(user.userTag)")
                                    .font(.subheadline)
                                    .foregroundColor(.secondary)
                                
                                Button {
                    copyUserTag(user.userTag)
                } label: {
                                    Image(systemName: "doc.on.doc")
                                        .font(.caption)
                                        .foregroundColor(.accentColor)
                                        .accessibilityLabel("Copy user tag to clipboard")
                                }
                            }
                            
                            if errorMessage != nil {
                                Text(errorMessage!)
                                    .font(.caption)
                                    .foregroundColor(.red)
                            }
                        }
                        
                        // Menu items
                        VStack(spacing: 12) {
                            ProfileMenuItem(icon: "person.badge.plus", title: "Friends") {
                                // Navigate to Friends tab
                            }
                            
                            ProfileMenuItem(icon: "chart.bar", title: "Lifetime Stats") {
                                // Navigate to stats
                            }
                            
                            ProfileMenuItem(icon: "bell", title: "Notifications") {
                                // Navigate to notifications settings
                            }
                            
                            Divider()
                            
                            ProfileMenuItem(icon: "arrow.right.square", title: "Sign Out", color: .orange) {
                                showSignOutConfirm = true
                            }
                            
                            ProfileMenuItem(icon: "trash", title: "Delete Account", color: .red) {
                                showDeleteConfirm = true
                            }
                        }
                    } else {
                        EmptyStateView(
                            title: "Not signed in",
                            message: "Please sign in to view your profile",
                            actionLabel: nil,
                            onAction: nil
                        )
                    }
                }
                .padding()
            }
            .navigationTitle("Me")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        FriendsView(environment: environment, embedded: true)
                    } label: {
                        Label("Friends", systemImage: "person.2")
                    }
                }
            }
            .onAppear {
                loadUser()
            }
            .confirmationDialog("Sign Out", isPresented: $showSignOutConfirm) {
                Button("Sign Out", role: .destructive) {
                    Task { await handleSignOut() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Are you sure you want to sign out?")
            }
            .confirmationDialog("Delete Account", isPresented: $showDeleteConfirm) {
                Button("Delete", role: .destructive) {
                    Task { await handleDeleteAccount() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will permanently delete your account. This action cannot be undone.")
            }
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
    
    private func handleDeleteAccount() async {
        guard let uid = environment.authProvider.currentUserUid else { return }
        
        do {
            // First, clean up Firestore (user document and usernames lock)
            try await environment.userRepository.deleteUser(uid: uid)
            
            // Then delete from Firebase Auth
            try await Auth.auth().currentUser?.delete()
            
            // Sign out after successful deletion
            try environment.authProvider.signOut()
            environment.refreshAuth()
            
        } catch let error as AuthErrorCode {
            errorMessage = "Failed to delete account: \(error.localizedDescription)"
        } catch {
            errorMessage = "Failed to delete account: \(error.localizedDescription)"
        }
    }
    
    private func copyUserTag(_ tag: String) {
        #if os(iOS)
        UIPasteboard.general.string = "@\(tag)"
        // Would show a toast notification here
        print("Copied user tag: @\(tag)")
        #endif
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
