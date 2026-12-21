//
//  FriendsFeedSection.swift
//  Rematch
//
//  Friends feed section for Home view - one-line API integration
//

import SwiftUI

/// View model for friends feed section
@Observable
final class FriendsFeedSectionViewModel {
    var entries: [FriendFeedEntry] = []
    var isLoading: Bool = false
    var errorMessage: String?
    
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
    
    func loadFeed(friendIds: [String]) async {
        isLoading = true
        errorMessage = nil
        
        do {
            let matches = try await fetchFriendsFeed(friendIds, currentUserId)
            
            entries = try await FriendsFeedService.enrichFeedEntries(
                matches: matches,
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
            } else if let errorMessage = viewModel.errorMessage {
                VStack(spacing: 8) {
                    Text("Couldn't load friend activity")
                        .foregroundColor(.secondary)
                    Button("Retry") {
                        Task {
                            await viewModel.loadFeed(friendIds: [])  // Pass friendIds from parent
                        }
                    }
                    .buttonStyle(.bordered)
                }
            } else if viewModel.entries.isEmpty {
                EmptyStateView(
                    message: "No friend activity",
                    description: "Your friends haven't logged any matches yet"
                )
            } else {
                // Show top 3-5 entries with "See all" button
                ForEach(Array(viewModel.entries.prefix(5)), { entry in
                    NavigationLink {
                        MatchDetail(match: entry.match)
                    } label: {
                        FriendMatchRow(entry: entry)
                    }
                })
                
                if viewModel.entries.count > 5, let onSeeAll = onSeeAllTapped {
                    Button("See all") {
                        onSeeAll()
                    }
                    .foregroundColor(.accentColor)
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
    let viewModel = FriendsFeedSectionViewModel(
        fetchFriendsFeed: { _, _ in [] },
        fetchUserName: { _ in "Test User" },
        fetchUserAvatar: { _ in AvatarConfig(species: .raptor, outfit: "casual", expression: .happy, colorway: "blue") },
        currentUserId: "user1"
    )
    
    // Add preview data
    let avatar = AvatarConfig(species: .raptor, outfit: "casual", expression: .happy, colorway: "blue")
    let match = Match(
        mode: .versus,
        result: MatchResult(type: .win, winnerUids: ["user1"], progressPercent: nil, progressLabel: nil),
        participantIds: ["user1", "user2"],
        participants: [],
        gameId: "chess",
        gameTitle: "Chess",
        playedAt: Date().addingTimeInterval(-3600),
        createdBy: "user1"
    )
    
    viewModel.entries = [
        FriendFeedEntry(match: match, primaryActorName: "Shawn", primaryActorAvatar: avatar, secondaryActorName: "Alex")
    ]
    
    return FriendsFeedSection(viewModel: viewModel)
}

#Preview("Friends Feed Section - Empty") {
    let viewModel = FriendsFeedSectionViewModel(
        fetchFriendsFeed: { _, _ in [] },
        fetchUserName: { _ in "Test User" },
        fetchUserAvatar: { _ in AvatarConfig(species: .raptor, outfit: "casual", expression: .happy, colorway: "blue") },
        currentUserId: "user1"
    )
    
    return FriendsFeedSection(viewModel: viewModel)
}
