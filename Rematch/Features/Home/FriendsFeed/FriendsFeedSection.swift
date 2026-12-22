//
//  FriendsFeedSection.swift
//  Rematch
//
//  Friends feed section for Home view - one-line API integration
//

import SwiftUI
import Combine

/// View model for friends feed section
final class FriendsFeedSectionViewModel: ObservableObject {
    @Published var entries: [FriendFeedEntry] = []
    @Published var isLoading: Bool = false
    @Published var errorMessage: String?
    
    private let fetchFriendsFeed: @Sendable ([String], String) async throws -> [Match]
    private let fetchUserName: @Sendable (String) async throws -> String
    private let fetchUserAvatar: @Sendable (String) async throws -> AvatarConfig
    private let currentUserId: String
    
    init(
        fetchFriendsFeed: @escaping @Sendable ([String], String) async throws -> [Match],
        fetchUserName: @escaping @Sendable (String) async throws -> String,
        fetchUserAvatar: @escaping @Sendable (String) async throws -> AvatarConfig,
        currentUserId: String
    ) {
        self.fetchFriendsFeed = fetchFriendsFeed
        self.fetchUserName = fetchUserName
        self.fetchUserAvatar = fetchUserAvatar
        self.currentUserId = currentUserId
    }
    
    /// Convenience: wire the feed to real repositories. Friend ids come from the signed-in user's profile.
    convenience init(environment: AppEnvironment) {
        let users = environment.userRepository
        let matches = environment.matchRepository
        self.init(
            fetchFriendsFeed: { _, uid in try await matches.getFriendsFeed(for: uid, limit: 30) },
            fetchUserName: { try await users.getUser(uid: $0).displayName },
            fetchUserAvatar: { try await users.getUser(uid: $0).avatar },
            currentUserId: environment.authProvider.currentUserUid ?? ""
        )
        self.friendIdsProvider = { [environment] in
            guard let uid = environment.authProvider.currentUserUid,
                  let me = try? await users.getUser(uid: uid) else { return [] }
            return me.friendIds
        }
    }
    
    private var friendIdsProvider: (() async -> [String])?
    private var lastFriendIds: [String] = []
    
    /// Loads friend ids (when wired via `init(environment:)`) and then the feed.
    func load() async {
        if let provider = friendIdsProvider { lastFriendIds = await provider() }
        await loadFeed(friendIds: lastFriendIds)
    }
    
    func loadFeed(friendIds: [String]) async {
        lastFriendIds = friendIds
        isLoading = true
        errorMessage = nil
        
        do {
            // A feed only ever shows matches involving a friend; no friends = empty feed.
            let friendSet = Set(friendIds)
            let matches = friendSet.isEmpty ? [] : try await fetchFriendsFeed(friendIds, currentUserId)
                .filter { !friendSet.isDisjoint(with: $0.participantIds) }
            
            entries = try await FriendsFeedService.enrichFeedEntries(
                matches: matches,
                currentUserId: currentUserId,
                userNames: fetchUserName,
                userAvatars: fetchUserAvatar
            )
        } catch {
            errorMessage = error.localizedDescription
        }
        
        isLoading = false
    }
}

/// Friends feed section view for Home tab
struct FriendsFeedSection: View {
    @ObservedObject var viewModel: FriendsFeedSectionViewModel
    var onSeeAllTapped: (() -> Void)? = nil
    
    var body: some View {
        Section {
            if viewModel.isLoading {
                ProgressView("Loading friend activity...")
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Loading friend activity")
            } else if let errorMessage = viewModel.errorMessage {
                VStack(spacing: 8) {
                    Text("Couldn't load friend activity")
                        .foregroundColor(.secondary)
                    Button("Retry") {
                        Task {
                            await viewModel.load()
                        }
                    }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Retry loading friend activity")
                }
            } else if viewModel.entries.isEmpty {
                EmptyStateView(
                    title: "No friend activity",
                    message: "Your friends haven't logged any matches yet"
                )
            } else {
                // Show top 3-5 entries (no navigation for now - MatchDetail not implemented)
                ForEach(Array(viewModel.entries.prefix(5))) { entry in
                    FriendMatchRow(entry: entry)
                }
                
                if viewModel.entries.count > 5, let onSeeAll = onSeeAllTapped {
                    Button("See all") {
                        onSeeAll()
                    }
                    .foregroundColor(.accentColor)
                    .accessibilityLabel("See all friend activity")
                }
            }
        } header: {
            HStack {
                Text("Friends")
                    .font(.headline)
                
                Spacer()
            }
        }
    }
}

#Preview("Friends Feed Section - With Data") {
    FriendsFeedSection(viewModel: FriendsFeedSectionViewModel(
        fetchFriendsFeed: { _, _ in [] },
        fetchUserName: { _ in "Test User" },
        fetchUserAvatar: { _ in AvatarConfig(species: .raptor, outfit: "casual", expression: .happy, colorway: "blue") },
        currentUserId: "user1"
    ))
}

#Preview("Friends Feed Section - Empty") {
    FriendsFeedSection(viewModel: FriendsFeedSectionViewModel(
        fetchFriendsFeed: { _, _ in [] },
        fetchUserName: { _ in "Test User" },
        fetchUserAvatar: { _ in AvatarConfig(species: .raptor, outfit: "casual", expression: .happy, colorway: "blue") },
        currentUserId: "user1"
    ))
}

/// Self-contained friends feed card for the Home tab. Only needs the `AppEnvironment`
/// (no HomeView-private types). Drop it into any `VStack`/`ScrollView`:
///
///     FriendsFeedCard(environment: environment, reloadTrigger: reloadToken)
///
/// Bump `reloadToken` (e.g. from `.refreshable`) to reload.
struct FriendsFeedCard: View {
    @StateObject private var viewModel: FriendsFeedSectionViewModel
    let reloadTrigger: Int
    
    init(environment: AppEnvironment, reloadTrigger: Int = 0) {
        _viewModel = StateObject(wrappedValue: FriendsFeedSectionViewModel(environment: environment))
        self.reloadTrigger = reloadTrigger
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Friends")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            
            if viewModel.isLoading && viewModel.entries.isEmpty {
                ProgressView("Loading friend activity…")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
            } else if viewModel.errorMessage != nil {
                VStack(spacing: 8) {
                    Label("Couldn't load friend activity", systemImage: "wifi.exclamationmark")
                        .foregroundStyle(.secondary)
                    Button("Retry") { Task { await viewModel.load() } }
                        .buttonStyle(.bordered)
                        .frame(minHeight: 44)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            } else if viewModel.entries.isEmpty {
                Text("No friend activity yet. When your friends log matches, they show up here.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.entries.prefix(5)) { entry in
                    FriendMatchRow(entry: entry)
                }
            }
        }
        .task(id: reloadTrigger) { await viewModel.load() }
    }
}
