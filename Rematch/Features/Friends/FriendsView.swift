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
    @State private var hasSearched = false
    @State private var sentRequestUids: Set<String> = []
    @State private var processingRequestIds: Set<String> = []
    
    @State private var pendingRequests: [FriendRequest] = []
    @State private var outgoingRequests: [FriendRequest] = []
    @State private var recipients: [String: User] = [:]
    @State private var unfriendTarget: User?
    @State private var me: User?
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
                        .font(.footnote).foregroundStyle(Brand.heart)
                        .padding(.horizontal, Spacing.lg.rawValue)
                }

                switch selectedTab {
                case .search:
                    SearchTab(
                        searchQuery: $searchQuery,
                        searchedUser: searchedUser,
                        isSearching: isSearching,
                        hasSearched: hasSearched,
                        searchError: searchError,
                        myUid: environment.authProvider.currentUserUid,
                        myTag: me?.userTag,
                        friendIds: Set(friendsList.map(\.id)),
                        sentUids: sentRequestUids,
                        onSearch: { await searchUser() },
                        onAddFriend: { user in try await addFriend(user) }
                    )
                case .requests:
                    RequestsTab(
                        pendingRequests: pendingRequests,
                        outgoing: outgoingRequests,
                        senders: senders,
                        recipients: recipients,
                        processing: processingRequestIds,
                        onAccept: { id in Task { await acceptRequest(id) } },
                        onDecline: { id in Task { await declineRequest(id) } }
                    )
                case .friends:
                    FriendsListTab(friendsList: friendsList, isLoading: isLoadingFriends && friendsList.isEmpty,
                                   onUnfriend: { friend in unfriendTarget = friend })
                }
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Friends")
            .onAppear {
                loadFriendsData()
            }
            .refreshable { await refreshAll() }
            .sensoryFeedback(.error, trigger: errorMessage) { _, new in new != nil }
            .confirmationDialog(
                "Remove \(unfriendTarget?.displayName ?? "friend")?",
                isPresented: Binding(get: { unfriendTarget != nil }, set: { if !$0 { unfriendTarget = nil } }),
                titleVisibility: .visible,
                presenting: unfriendTarget
            ) { friend in
                Button("Remove Friend", role: .destructive) { Task { await unfriend(friend) } }
                Button("Cancel", role: .cancel) {}
            } message: { friend in
                Text("You and \(friend.displayName) will no longer see each other's matches. Your match history stays. You can add each other again later.")
            }
        }
    }
    
    /// "@Tag", " tag " and "tag" all mean the same thing (the app copies tags as "@tag").
    static func normalizedTag(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while t.hasPrefix("@") { t.removeFirst() }
        return t.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func searchUser() async {
        let tag = Self.normalizedTag(searchQuery)
        guard !tag.isEmpty else {
            searchedUser = nil; hasSearched = false; searchError = nil
            return
        }
        isSearching = true
        searchError = nil
        defer { isSearching = false }
        do {
            searchedUser = try await environment.userRepository.getUserByTag(tag)
            hasSearched = true
        } catch {
            searchedUser = nil
            hasSearched = false
            searchError = "Couldn't search right now. Check your connection and try again."
        }
    }

    /// Throws so the result card can show the failure; marks the user as requested on success.
    private func addFriend(_ user: User) async throws {
        guard let myUid = environment.authProvider.currentUserUid else { return }
        do {
            try await environment.friendRepository.sendFriendRequest(fromUid: myUid, toUserTag: user.userTag)
        } catch FriendRepositoryError.requestAlreadyExists {
            // Already asked (or inside the re-send cooldown): the honest state is "Requested", not an error.
            sentRequestUids.insert(user.id)
            await refreshOutgoing()
            return
        } catch FriendRequestError.requestAlreadyExists {
            sentRequestUids.insert(user.id)
            await refreshOutgoing()
            return
        }
        sentRequestUids.insert(user.id)
        Haptics.success()
        await refreshOutgoing()
    }

    private func unfriend(_ friend: User) async {
        guard let myUid = environment.authProvider.currentUserUid else { return }
        do {
            try await environment.friendRepository.unfriend(uid: myUid, friendUid: friend.id)
            withAnimation(.snappy) { friendsList.removeAll { $0.id == friend.id } }
            sentRequestUids.remove(friend.id)
            Haptics.success()
            NotificationCenter.default.post(name: .matchesDidChange, object: nil)
            await refreshAll()
        } catch {
            Haptics.error()
            errorMessage = "Couldn't remove \(friend.displayName). Check your connection and try again."
        }
    }

    private func refreshOutgoing() async {
        guard let uid = environment.authProvider.currentUserUid,
              let list = try? await environment.friendRepository.getOutgoingRequests(uid: uid) else { return }
        outgoingRequests = list
        sentRequestUids.formUnion(list.map(\.toUid))
        for req in list where recipients[req.toUid] == nil {
            recipients[req.toUid] = try? await environment.userRepository.getUser(uid: req.toUid)
        }
    }

    private func acceptRequest(_ requestId: String) async {
        guard processingRequestIds.insert(requestId).inserted else { return }
        defer { processingRequestIds.remove(requestId) }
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
        guard processingRequestIds.insert(requestId).inserted else { return }
        defer { processingRequestIds.remove(requestId) }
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
        if me == nil { me = try? await environment.userRepository.getUser(uid: uid) }
        isLoadingFriends = friendsList.isEmpty
        defer { isLoadingFriends = false }
        // Sync accepted requests where we were the requester (best effort)
        try? await environment.friendRepository.mirrorFriendRequests(uid: uid)
        do {
            pendingRequests = try await environment.friendRepository.getPendingRequests(uid: uid)
            friendsList = try await environment.friendRepository.getFriends(uid: uid)
            outgoingRequests = (try? await environment.friendRepository.getOutgoingRequests(uid: uid)) ?? outgoingRequests
            sentRequestUids.formUnion(outgoingRequests.map(\.toUid))
        } catch {
            errorMessage = "Couldn't load friends: \(error.localizedDescription)"
        }
        for req in pendingRequests where senders[req.fromUid] == nil {
            senders[req.fromUid] = try? await environment.userRepository.getUser(uid: req.fromUid)
        }
        for req in outgoingRequests where recipients[req.toUid] == nil {
            recipients[req.toUid] = try? await environment.userRepository.getUser(uid: req.toUid)
        }
    }
}

// MARK: - Search Tab

struct SearchTab: View {
    @Binding var searchQuery: String
    let searchedUser: User?
    let isSearching: Bool
    let hasSearched: Bool
    let searchError: String?
    let myUid: String?
    var myTag: String? = nil
    let friendIds: Set<String>
    let sentUids: Set<String>
    let onSearch: () async -> Void
    let onAddFriend: (User) async throws -> Void

    @FocusState private var fieldFocused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: Spacing.lg.rawValue) {
                VStack(alignment: .leading, spacing: Spacing.md.rawValue) {
                    Label("Find a friend", systemImage: "person.badge.plus")
                        .font(.headline)
                    Text("Enter their user-tag. Tags aren't case sensitive.")
                        .font(.footnote).foregroundStyle(.secondary)
                    HStack(spacing: Spacing.sm.rawValue) {
                        Image(systemName: "at").foregroundStyle(.secondary).accessibilityHidden(true)
                        TextField("Friend's user-tag", text: $searchQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .focused($fieldFocused)
                            .onSubmit { Task { await onSearch() } }
                        if isSearching {
                            ProgressView()
                        } else if !searchQuery.isEmpty {
                            Button {
                                Task { await onSearch() }
                            } label: {
                                Image(systemName: "magnifyingglass").frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel("Search")
                        }
                    }
                    .padding(.horizontal, Spacing.md.rawValue)
                    .frame(minHeight: 48)
                    .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: Radius.md.rawValue, style: .continuous))
                }
                .padding(Spacing.lg.rawValue)
                .frame(maxWidth: .infinity, alignment: .leading)
                .cardStyle()
                .padding(.horizontal, Spacing.lg.rawValue)

                if let error = searchError {
                    Label(error, systemImage: "wifi.exclamationmark")
                        .font(.footnote)
                        .foregroundStyle(Brand.heart)
                        .padding(.horizontal, Spacing.lg.rawValue)
                }

                if let user = searchedUser {
                    SearchResultCard(user: user, status: status(for: user), onAddFriend: { try await onAddFriend(user) })
                        .padding(.horizontal, Spacing.lg.rawValue)
                } else if hasSearched && !isSearching && searchError == nil {
                    EmptyStateView(
                        title: "No one with that tag",
                        message: "Check the spelling. Tags look like @name and aren't case sensitive.",
                        actionLabel: nil,
                        onAction: nil
                    )
                } else if searchQuery.isEmpty {
                    VStack(spacing: Spacing.md.rawValue) {
                        Image(systemName: "person.2.wave.2")
                            .font(.system(size: 44)).foregroundStyle(Color.accentColor).accessibilityHidden(true)
                        Text("Better with friends").font(.title3.weight(.semibold))
                        Text("Ask a friend for their user-tag, or send them yours.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        if let myTag {
                            ShareLink(item: "Add me on Rematch: @\(myTag)") {
                                Label("Share my tag", systemImage: "square.and.arrow.up")
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.borderedProminent)
                            .padding(.top, Spacing.xs.rawValue)
                        }
                    }
                    .padding(.horizontal, Spacing.xl.rawValue)
                    .padding(.vertical, Spacing.lg.rawValue)
                    .frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, Spacing.lg.rawValue)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func status(for user: User) -> SearchResultCard.Status {
        if user.id == myUid { return .you }
        if friendIds.contains(user.id) { return .friends }
        if sentUids.contains(user.id) { return .requested }
        return .canAdd
    }
}

// MARK: - Search Result Card

struct SearchResultCard: View {
    enum Status { case canAdd, requested, friends, you }

    let user: User
    let status: Status
    let onAddFriend: () async throws -> Void

    @State private var isAdding = false
    @State private var errorMessage: String?

    var body: some View {
        VStack(spacing: Spacing.md.rawValue) {
            HStack(spacing: Spacing.md.rawValue) {
                AvatarView(config: user.avatar, size: 50, name: user.displayName, id: user.id)
                VStack(alignment: .leading, spacing: 2) {
                    Text(user.displayName).font(.headline)
                    Text("@\(user.userTag)").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(Brand.heart)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            switch status {
            case .canAdd:
                Button {
                    Task { await handleAddFriend() }
                } label: {
                    Group {
                        if isAdding { ProgressView() } else { Label("Add Friend", systemImage: "person.badge.plus") }
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(isAdding)
                .accessibilityLabel("Add \(user.displayName) as friend")
            case .requested:
                Label("Requested", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Brand.forest)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityLabel("Friend request sent to \(user.displayName)")
            case .friends:
                Label("Already friends", systemImage: "person.2.fill")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            case .you:
                Label("This is you", systemImage: "person.fill")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(Spacing.lg.rawValue)
        .cardStyle()
        .animation(.snappy, value: status)
    }

    private func handleAddFriend() async {
        isAdding = true
        errorMessage = nil
        defer { isAdding = false }
        do {
            try await onAddFriend()
        } catch let error as FriendRepositoryError {
            errorMessage = error.errorDescription ?? "Couldn't send the request."
            Haptics.error()
        } catch {
            errorMessage = "Couldn't send the request. Check your connection and try again."
            Haptics.error()
        }
    }
}

// MARK: - Requests Tab

struct RequestsTab: View {
    let pendingRequests: [FriendRequest]
    var outgoing: [FriendRequest] = []
    let senders: [String: User]
    var recipients: [String: User] = [:]
    let processing: Set<String>
    let onAccept: (String) -> Void
    let onDecline: (String) -> Void
    
    var body: some View {
        ScrollView {
            if pendingRequests.isEmpty && outgoing.isEmpty {
                EmptyStateView(
                    title: "No pending requests",
                    message: "When friends send you requests, they'll appear here!",
                    actionLabel: nil,
                    onAction: nil
                )
            } else {
                LazyVStack(alignment: .leading, spacing: Spacing.md.rawValue) {
                    if !pendingRequests.isEmpty {
                        Text("Received").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(pendingRequests, id: \.id) { request in
                        FriendRequestCard(request: request, sender: senders[request.fromUid], isProcessing: processing.contains(request.id), onAccept: {
                            onAccept(request.id)
                        }, onDecline: {
                            onDecline(request.id)
                        })
                    }
                    if !outgoing.isEmpty {
                        Text("Sent").font(.footnote.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
                            .padding(.top, pendingRequests.isEmpty ? 0 : Spacing.md.rawValue)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(outgoing, id: \.id) { request in
                            OutgoingRequestCard(request: request, recipient: recipients[request.toUid])
                        }
                    }
                }
                .padding(.horizontal, Spacing.lg.rawValue)
            }
        }
    }
}

// MARK: - Outgoing Request Card

struct OutgoingRequestCard: View {
    let request: FriendRequest
    let recipient: User?

    var body: some View {
        HStack(spacing: Spacing.md.rawValue) {
            AvatarView(config: recipient?.avatar ?? AvatarConfig(), size: 44, name: recipient?.displayName ?? "Someone", id: request.toUid)
            VStack(alignment: .leading, spacing: 2) {
                Text(recipient?.displayName ?? "Someone").font(.subheadline.weight(.medium))
                if let tag = recipient?.userTag { Text("@\(tag)").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer(minLength: 0)
            Label("Requested", systemImage: "clock")
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(Spacing.lg.rawValue)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Request sent to \(recipient?.displayName ?? "someone"), waiting for a response")
    }
}

// MARK: - Friend Request Card

struct FriendRequestCard: View {
    let request: FriendRequest
    let sender: User?
    let isProcessing: Bool
    let onAccept: () -> Void
    let onDecline: () -> Void

    private var senderName: String { sender?.displayName ?? "Someone" }

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.md.rawValue) {
            HStack(spacing: Spacing.md.rawValue) {
                AvatarView(config: sender?.avatar ?? AvatarConfig(), size: 44, name: senderName, id: request.fromUid)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(senderName) wants to be friends")
                        .font(.subheadline.weight(.medium))
                    if let tag = sender?.userTag {
                        Text("@\(tag)").font(.caption).foregroundStyle(.secondary)
                    }
                    Text("Requested \(formatDate(request.createdAt))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: Spacing.md.rawValue) {
                Button(action: onAccept) {
                    Label("Accept", systemImage: "checkmark")
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(Brand.forest)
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
    var onUnfriend: (User) -> Void = { _ in }
    
    var body: some View {
        if isLoading {
            ScrollView { ProgressView("Loading friends...").padding(.vertical, 40) }
        } else if friendsList.isEmpty {
            ScrollView {
                EmptyStateView(
                    title: "No friends yet",
                    message: "Add a friend by their user-tag to start playing together!",
                    actionLabel: nil,
                    onAction: nil
                )
            }
        } else {
            // List (not ScrollView) so rows get native swipe actions.
            List {
                ForEach(friendsList, id: \.id) { friend in
                    FriendCard(friend: friend)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .listRowInsets(EdgeInsets(top: Spacing.xs.rawValue, leading: Spacing.lg.rawValue, bottom: Spacing.xs.rawValue, trailing: Spacing.lg.rawValue))
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button(role: .destructive) { onUnfriend(friend) } label: {
                                Label("Remove", systemImage: "person.badge.minus")
                            }
                        }
                        .contextMenu {
                            Button(role: .destructive) { onUnfriend(friend) } label: {
                                Label("Remove Friend", systemImage: "person.badge.minus")
                            }
                        }
                        .accessibilityAction(named: "Remove friend") { onUnfriend(friend) }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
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
        .padding(Spacing.lg.rawValue)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
        .accessibilityElement(children: .combine)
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
