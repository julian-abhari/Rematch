//
//  FriendsFeedView.swift
//  Rematch
//
//  Full friends feed screen - "See all" view
//

import SwiftUI

struct FriendsFeedView: View {
    @ObservedObject var viewModel: FriendsFeedSectionViewModel
    
    var body: some View {
        NavigationStack {
            List {
                if viewModel.isLoading {
                    ProgressView("Loading friend activity...")
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                } else if let errorMessage = viewModel.errorMessage {
                    VStack(spacing: 16) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(.largeTitle)
                            .foregroundColor(.orange)
                        
                        Text("Couldn't load friend activity")
                            .font(.headline)
                        
                        Text(errorMessage)
                            .foregroundColor(.secondary)
                        
                        Button("Retry") {
                            Task {
                                await viewModel.loadFeed(friendIds: [])  // Pass friendIds from parent
                            }
                        }
                        .buttonStyle(.borderedProminent)
                    }
                    .padding()
                    .listRowSeparator(.hidden)
                } else if viewModel.entries.isEmpty {
                    EmptyStateView(
                        message: "No friend activity yet",
                        description: "When your friends log matches, they'll appear here"
                    )
                } else {
                    ForEach(viewModel.entries) { entry in
                        NavigationLink {
                            MatchDetail(match: entry.match)
                        } label: {
                            FriendMatchRow(entry: entry)
                        }
                    }
                }
            }
            .navigationTitle("Friends Activity")
            .refreshable {
                await viewModel.loadFeed(friendIds: [])  // Pass friendIds from parent
            }
        }
    }
}

#Preview("Friends Feed - Full Screen") {
    let viewModel = FriendsFeedSectionViewModel(
        fetchFriendsFeed: { _, _ in [] },
        fetchUserName: { _ in "Test User" },
        fetchUserAvatar: { _ in AvatarConfig(species: .raptor, outfit: "casual", expression: .happy, colorway: "blue") },
        currentUserId: "user1"
    )
    
    let avatar = AvatarConfig(species: .raptor, outfit: "casual", expression: .happy, colorway: "blue")
    let match1 = Match(
        mode: .versus,
        result: MatchResult(type: .win, winnerUids: ["user1"], progressPercent: nil, progressLabel: nil),
        participantIds: ["user1", "user2"],
        participants: [],
        gameId: "chess",
        gameTitle: "Chess",
        playedAt: Date().addingTimeInterval(-3600),
        createdBy: "user1"
    )
    
    let match2 = Match(
        mode: .versus,
        result: MatchResult(type: .draw, winnerUids: nil, progressPercent: nil, progressLabel: nil),
        participantIds: ["user3", "user4"],
        participants: [],
        gameId: "catan",
        gameTitle: "Catan",
        playedAt: Date().addingTimeInterval(-7200),
        createdBy: "user3"
    )
    
    viewModel.entries = [
        FriendFeedEntry(match: match1, primaryActorName: "Shawn", primaryActorAvatar: avatar, secondaryActorName: "Alex"),
        FriendFeedEntry(match: match2, primaryActorName: "Sam", primaryActorAvatar: avatar, secondaryActorName: "Jordan")
    ]
    
    return FriendsFeedView(viewModel: viewModel)
}
