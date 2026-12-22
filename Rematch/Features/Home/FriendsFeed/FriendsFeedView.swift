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
                            .foregroundStyle(Brand.warning)
                        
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
                        title: "No friend activity yet",
                        message: "When your friends log matches, they'll appear here"
                    )
                } else {
                    ForEach(viewModel.entries) { entry in
                        FriendMatchRow(entry: entry)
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
    FriendsFeedView(viewModel: FriendsFeedSectionViewModel(
        fetchFriendsFeed: { _, _ in [] },
        fetchUserName: { _ in "Test User" },
        fetchUserAvatar: { _ in AvatarConfig(species: .raptor, outfit: "casual", expression: .happy, colorway: "blue") },
        currentUserId: "user1"
    ))
}
