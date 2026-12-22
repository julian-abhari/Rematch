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
    @State private var selectedTab = FriendsTab.friends
    @State private var errorMessage: String?
    @State private var senders: [String: User] = [:]
    @State private var searchQuery = ""
    @State private var searchedUser: User?
    @State private var isSearching = false
    @State private var searchError: String?
    
    @State private var pendingRequests: [FriendRequest] = []
    @State private var friendsList: [User] = []
    @State private var isLoadingFriends = true
    
    var body: some View {
        OptionalNavigationStack(embedded: embedded) {
            VStack(spacing: Spacing.md.rawValue) {
                Picker("Section", selection: $selectedTab.animation(.snappy)) {
                    Text("Friends").tag(FriendsTab.friends)
                    Text(pendingRequests.isEmpty ? "Requests" : "Requests (\(pendingRequests.count))").tag(FriendsTab.requests)
                    Text("Add").tag(FriendsTab.search)
                }
                .adaptiveSegmentedStyle()
                .padding(.horizontal, Spacing.lg.rawValue)

                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.red)
                        .padding(.horizontal, Spacing.lg.rawValue)
                }

                switch selectedTab {
                case .search:
                    SearchTab(
                        searchQuery: $searchQuery,
                        searchedUser: $searchedUser,
                        isSearching: isSearching,
                        searchError: searchError,
                        environment: environment,
                        onSearch: { await searchUser() }
                    )
                case .requests:
                    RequestsTab(
                        pendingRequests: pendingRequests,
                        senders: senders,
                        onAccept: { id in Task { await acceptRequest(id) } },
                        onDecline: { id in Task { await declineRequest(id) } }
                    )
                case .friends:
                    FriendsListTab(friendsList: friendsList, isLoading: isLoadingFriends)
                }
            }
            .background(Color(.systemGroupedBackground))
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
            Haptics.success()
            await refreshAll()
        } catch {
            Haptics.error()
            errorMessage = "Couldn't accept request: \(error.localizedDescription)"
        }
    }
    
    private func declineRequest(_ requestId: String) async {
        do {
            try await environment.friendRepository.declineFriendRequest(requestId: requestId)
            // Refresh pending requests
            await refreshAll()
        } catch {
            errorMessage = "Couldn't decline request: \(error.localizedDescription)"
        }
    }
    
    private func loadFriendsData() {
        Task {
            await refreshAll()
            #if DEBUG
            if let tab = DebugLaunch.value(after: "-friendsTab") {
                selectedTab = tab == "requests" ? .requests : (tab == "add" ? .search : .friends)
            }
            if DebugLaunch.has("-autoAccept"), let req = pendingRequests.first {
                try? await Task.sleep(for: .seconds(2))
                await acceptRequest(req.id)
                selectedTab = .friends
            }
            #endif
        }
    }

    private func refreshAll() async {
        guard let uid = environment.authProvider.currentUserUid else { return }
        errorMessage = nil
        isLoadingFriends = true
        defer { isLoadingFriends = false }
        // Sync accepted requests where we were the requester (best effort)
        try? await environment.friendRepository.mirrorFriendRequests(uid: uid)
        do {
            pendingRequests = try await environment.friendRepository.getPendingRequests(uid: uid)
            friendsList = try await environment.friendRepository.getFriends(uid: uid)
        } catch {
            errorMessage = "Couldn't load friends: \(error.localizedDescription)"
        }
        for req in pendingRequests where senders[req.fromUid] == nil {
            senders[req.fromUid] = try? await environment.userRepository.getUser(uid: req.fromUid)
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
                AvatarView(config: user.avatar, size: 50, name: user.displayName, id: user.id)
                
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
    let senders: [String: User]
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
                LazyVStack(spacing: Spacing.md.rawValue) { ForEach(pendingRequests, id: \.id) { request in
                    FriendRequestCard(request: request, senderName: senders[request.fromUid]?.displayName ?? "Someone", onAccept: {
                        onAccept(request.id)
                    }, onDecline: {
                        onDecline(request.id)
                    })
                } }
                .padding(.horizontal, Spacing.lg.rawValue)
            }
        }
    }
}

// MARK: - Friend Request Card

struct FriendRequestCard: View {
    let request: FriendRequest
    let senderName: String
    let onAccept: () -> Void
    let onDecline: () -> Void
    
    @State private var isProcessing = false
    
    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md.rawValue) {
            VStack(alignment: .leading, spacing: Spacing.xs.rawValue) {
                Text("\(senderName) wants to be friends")
                    .font(.subheadline.weight(.medium))
                Text("Requested \(formatDate(request.createdAt))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: Spacing.md.rawValue) {
                Button(action: onAccept) {
                    Label("Accept", systemImage: "checkmark")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(.green)
                .disabled(isProcessing)
                .accessibilityLabel("Accept friend request from \(senderName)")

                Button(role: .destructive, action: onDecline) {
                    Label("Decline", systemImage: "xmark")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.bordered)
                .disabled(isProcessing)
                .accessibilityLabel("Decline friend request from \(senderName)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Spacing.lg.rawValue)
        .cardStyle()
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
                LazyVStack(spacing: Spacing.md.rawValue) {
                    ForEach(friendsList, id: \.id) { friend in
                        FriendCard(friend: friend)
                    }
                }
                .padding(.horizontal, Spacing.lg.rawValue)
            }
        }
    }
}

// MARK: - Friend Card

struct FriendCard: View {
    let friend: User
    
    var body: some View {
        HStack(spacing: 12) {
            AvatarView(config: friend.avatar, size: 40, name: friend.displayName, id: friend.id)
            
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
