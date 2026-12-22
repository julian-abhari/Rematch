//
//  FriendsView.swift
//  Rematch
//
//  Friends tab with search, requests, and friends list (M1)
//

import SwiftUI

struct FriendsView: View {
    let environment: AppEnvironment
    var embedded = false
    @State private var selectedTab = FriendsTab.search
    @State private var searchQuery = ""
    @State private var searchedUser: User?
    @State private var isSearching = false
    @State private var searchError: String?
    
    @State private var pendingRequests: [FriendRequest] = []
    @State private var friendsList: [User] = []
    @State private var isLoadingFriends = true
    
    var body: some View {
        OptionalNavigationStack(embedded: embedded) {
            VStack {
                TabView(selection: $selectedTab) {
                    SearchTab(
                        searchQuery: $searchQuery,
                        searchedUser: $searchedUser,
                        isSearching: isSearching,
                        searchError: searchError,
                        environment: environment,
                        onSearch: { await searchUser() }
                    )
                    .tabItem {
                        Label("Search", systemImage: "magnifyingglass")
                    }
                    
                    RequestsTab(
                        pendingRequests: pendingRequests,
                        onAccept: { requestId in
                            Task { await acceptRequest(requestId) }
                        },
                        onDecline: { requestId in
                            Task { await declineRequest(requestId) }
                        }
                    )
                    .tabItem {
                        Label("Requests", systemImage: "person.badge.clock")
                    }
                    
                    FriendsListTab(
                        friendsList: friendsList,
                        isLoading: isLoadingFriends
                    )
                    .tabItem {
                        Label("Friends", systemImage: "person.2")
                    }
                }
            }
            .navigationTitle("Friends")
            .onAppear {
                loadFriendsData()
            }
        }
    }
    
    private func searchUser() async {
        guard !searchQuery.trimmingCharacters(in: .whitespaces).isEmpty else {
            searchedUser = nil
            return
        }
        
        isSearching = true
        searchError = nil
        
        do {
            searchedUser = try await environment.userRepository.getUserByTag(searchQuery)
        } catch {
            searchError = "User not found: \(searchQuery)"
            searchedUser = nil
        }
        
        isSearching = false
    }
    
    private func acceptRequest(_ requestId: String) async {
        do {
            try await environment.friendRepository.acceptFriendRequest(requestId: requestId)
            // Refresh pending requests
            if let uid = environment.authProvider.currentUserUid {
                pendingRequests = try await environment.friendRepository.getPendingRequests(uid: uid)
            }
        } catch {
            print("Error accepting friend request: \(error)")
        }
    }
    
    private func declineRequest(_ requestId: String) async {
        do {
            try await environment.friendRepository.declineFriendRequest(requestId: requestId)
            // Refresh pending requests
            if let uid = environment.authProvider.currentUserUid {
                pendingRequests = try await environment.friendRepository.getPendingRequests(uid: uid)
            }
        } catch {
            print("Error declining friend request: \(error)")
        }
    }
    
    private func loadFriendsData() {
        guard let uid = environment.authProvider.currentUserUid else { return }
        
        isLoadingFriends = true
        
        Task {
            // Mirror friend requests first (sync accepted requests where we were the requester)
            do {
                try await environment.friendRepository.mirrorFriendRequests(uid: uid)
            } catch {
                print("Error mirroring friend requests: \(error)")
            }
            
            // Load pending requests
            do {
                pendingRequests = try await environment.friendRepository.getPendingRequests(uid: uid)
            } catch {
                print("Error loading pending requests: \(error)")
            }
            
            // Load friends list
            do {
                friendsList = try await environment.friendRepository.getFriends(uid: uid)
            } catch {
                print("Error loading friends: \(error)")
            }
            
            isLoadingFriends = false
        }
    }
}

// MARK: - Search Tab

struct SearchTab: View {
    @Binding var searchQuery: String
    @Binding var searchedUser: User?
    @State var isSearching: Bool
    @State var searchError: String?
    let environment: AppEnvironment
    let onSearch: () async -> Void
    
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // Search input
                HStack {
                    TextField("Search by user-tag", text: $searchQuery)
                        .autocapitalization(.none)
                        .textFieldStyle(RoundedBorderTextFieldStyle())
                    
                    if isSearching {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else if !searchQuery.isEmpty {
                        Button {
                            Task { await onSearch() }
                        } label: {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(.accentColor)
                        }
                    }
                }
                .padding(.horizontal)
                
                if let error = searchError {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.red)
                        .padding(.horizontal)
                }
                
                if let user = searchedUser {
                    SearchResultCard(user: user, onAddFriend: {
                        Task { await addFriend(user) }
                    })
                } else if !searchQuery.isEmpty && !isSearching && searchError == nil {
                    EmptyStateView(
                        title: "No results",
                        message: "Try a different user-tag",
                        actionLabel: nil,
                        onAction: nil
                    )
                }
            }
            .padding(.vertical)
        }
    }
    
    private func addFriend(_ user: User) async {
        guard let myUid = environment.authProvider.currentUserUid else { return }
        
        do {
            try await environment.friendRepository.sendFriendRequest(fromUid: myUid, toUserTag: user.userTag)
            searchedUser = nil
            searchQuery = ""
        } catch let error as FriendRepositoryError {
            // Show appropriate error message
            print("Error sending friend request: \(error)")
        } catch {
            print("Unexpected error: \(error)")
        }
    }
}

// MARK: - Search Result Card

struct SearchResultCard: View {
    let user: User
    let onAddFriend: () async -> Void
    
    @State private var isAdding = false
    @State private var errorMessage: String?
    
    var body: some View {
        VStack(spacing: 12) {
            HStack {
                DinoAvatarView(config: user.avatar, size: 50)
                
                VStack(alignment: .leading) {
                    Text(user.displayName)
                        .font(.headline)
                    
                    Text("@\(user.userTag)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
            }
            
            if let error = errorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundColor(.red)
            }
            
            Button(action: {
                Task { await handleAddFriend() }
            }) {
                Text("Add Friend")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                    .foregroundColor(.white)
                    .padding(.horizontal, 24)
                    .padding(.vertical, 10)
                    .background(Color.accentColor)
                    .cornerRadius(8)
            }
            .disabled(isAdding)
            .accessibilityLabel("Add \(user.displayName) as friend")
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(12)
        .padding(.horizontal)
    }
    
    private func handleAddFriend() async {
        isAdding = true
        errorMessage = nil
        
        do {
            try await onAddFriend()
        } catch let error as FriendRepositoryError {
            errorMessage = error.errorDescription ?? "Failed to add friend"
        } catch {
            errorMessage = "Failed to add friend"
        }
        
        isAdding = false
    }
}

// MARK: - Requests Tab

struct RequestsTab: View {
    let pendingRequests: [FriendRequest]
    let onAccept: (String) -> Void
    let onDecline: (String) -> Void
    
    var body: some View {
        ScrollView {
            if pendingRequests.isEmpty {
                EmptyStateView(
                    title: "No pending requests",
                    message: "When friends send you requests, they'll appear here!",
                    actionLabel: nil,
                    onAction: nil
                )
            } else {
                ForEach(pendingRequests, id: \.id) { request in
                    FriendRequestCard(request: request, onAccept: {
                        onAccept(request.id)
                    }, onDecline: {
                        onDecline(request.id)
                    })
                }
            }
        }
    }
}

// MARK: - Friend Request Card

struct FriendRequestCard: View {
    let request: FriendRequest
    let onAccept: () -> Void
    let onDecline: () -> Void
    
    @State private var isProcessing = false
    
    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 8) {
                Text("Friend request from \(request.fromUid)")
                    .font(.subheadline)
                
                Text("Requested \(formatDate(request.createdAt))")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            VStack {
                Button(action: onAccept) {
                    Image(systemName: "checkmark")
                        .foregroundColor(.green)
                        .font(.headline)
                        .padding(8)
                }
                .disabled(isProcessing)
                .accessibilityLabel("Accept friend request from \(request.fromUid)")
                
                Button(action: onDecline) {
                    Image(systemName: "xmark")
                        .foregroundColor(.red)
                        .font(.headline)
                        .padding(8)
                }
                .disabled(isProcessing)
                .accessibilityLabel("Decline friend request from \(request.fromUid)")
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(12)
        .padding(.horizontal)
    }
    
    private func formatDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}

// MARK: - Friends List Tab

struct FriendsListTab: View {
    let friendsList: [User]
    let isLoading: Bool
    
    var body: some View {
        ScrollView {
            if isLoading {
                ProgressView("Loading friends...")
                    .padding(.vertical, 40)
            } else if friendsList.isEmpty {
                EmptyStateView(
                    title: "No friends yet",
                    message: "Add a friend by their user-tag to start playing together!",
                    actionLabel: nil,
                    onAction: nil
                )
            } else {
                ForEach(friendsList, id: \.id) { friend in
                    FriendCard(friend: friend)
                }
            }
        }
    }
}

// MARK: - Friend Card

struct FriendCard: View {
    let friend: User
    
    var body: some View {
        HStack(spacing: 12) {
            DinoAvatarView(config: friend.avatar, size: 40)
            
            VStack(alignment: .leading) {
                Text(friend.displayName)
                    .font(.subheadline)
                    .fontWeight(.medium)
                
                Text("@\(friend.userTag)")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(12)
        .accessibilityLabel("Friend: \(friend.displayName), @\(friend.userTag)")
    }
}

// MARK: - Friends Tab Enum

enum FriendsTab {
    case search
    case requests
    case friends
}

#Preview {
    FriendsView(environment: AppEnvironment(useInMemory: true))
}
