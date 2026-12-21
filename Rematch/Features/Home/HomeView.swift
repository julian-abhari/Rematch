//
//  HomeView.swift
//  Rematch
//
//  Home tab with friends feed and recent matches (M2 UI)
//

import SwiftUI

struct HomeView: View {
    let environment: AppEnvironment
    @State private var friendsFeedMatches: [Match] = []
    @State private var recentMatches: [Match] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    
    // Computed properties for rival header (1:1 matches only)
    private var rivalMatches: [Match] {
        recentMatches.filter { $0.participantIds.count == 2 }
    }
    
    private var mainRival: User? { nil } // Would be derived from most frequent opponent
    private var headToHeadRecord: (wins: Int, losses: Int) { (0, 0) } // Derived from rival matches
    private var streakCount: Int { 0 } // Derived from recent match results
    private var teamRecord: (wins: Int, losses: Int) { (0, 0) } // Co-op team record
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Rival header section (placeholder for now - would show H2H with main rival)
                    rivalHeaderSection
                    
                    // Friends feed section
                    friendsFeedSection
                    
                    // My recent matches section
                    myMatchesSection
                }
                .padding()
            }
            .navigationTitle("Home")
            .refreshable {
                await loadContent()
            }
            .onAppear {
                if friendsFeedMatches.isEmpty && recentMatches.isEmpty {
                    Task { await loadContent() }
                }
            }
        }
    }
    
    private func loadContent() async {
        isLoading = true
        errorMessage = nil
        
        guard let uid = environment.authProvider.currentUserUid else {
            errorMessage = "Not signed in"
            isLoading = false
            return
        }
        
        do {
            // Load friends feed
            friendsFeedMatches = try await environment.matchRepository.getFriendsFeed(for: uid, limit: 10)
            
            // Load recent matches
            recentMatches = try await environment.matchRepository.getMatches(for: uid)
        } catch {
            errorMessage = "Failed to load content: \(error.localizedDescription)"
        }
        
        isLoading = false
    }
    
    private var rivalHeaderSection: some View {
        VStack(spacing: 16) {
            HStack(spacing: 20) {
                DinoAvatarView(config: mainRival?.avatar ?? AvatarConfig(), size: 60)
                
                VStack {
                    Text("\(headToHeadRecord.wins) - \(headToHeadRecord.losses)")
                        .font(.system(size: 32, weight: .bold))
                    
                    if streakCount > 0 {
                        Text("You're on a W\(streakCount) streak!")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    } else if streakCount < 0 {
                        Text("L\(-streakCount) streak...")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                
                DinoAvatarView(config: AvatarConfig(), size: 60) // Your avatar
            }
            
            Text("Team record: \(teamRecord.wins)-\(teamRecord.losses)")
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(Color.secondary.opacity(0.1))
        .cornerRadius(12)
    }
    
    private var friendsFeedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Friends")
                    .font(.headline)
                Spacer()
                Button("See all") {}
                    .font(.caption)
            }
            
            if isLoading && friendsFeedMatches.isEmpty {
                ProgressView()
                    .padding(.vertical, 20)
            } else if friendsFeedMatches.isEmpty {
                Text("No friend activity yet")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            } else {
                ForEach(friendsFeedMatches.prefix(5), id: \.id) { match in
                    HomeFriendMatchRow(match: match)
                }
            }
        }
    }
    
    private var myMatchesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("My Matches")
                    .font(.headline)
                Spacer()
            }
            
            if isLoading && recentMatches.isEmpty {
                ProgressView()
                    .padding(.vertical, 20)
            } else if recentMatches.isEmpty {
                EmptyStateView(
                    title: "No matches yet",
                    message: "Log your first match to start keeping score!",
                    actionLabel: "Log Match",
                    onAction: {}
                )
            } else {
                ForEach(recentMatches.prefix(10), id: \.id) { match in
                    MatchRow(match: match)
                }
            }
        }
    }
}

// MARK: - Match Row Component

struct MatchRow: View {
    let match: Match
    
    var body: some View {
        NavigationLink(destination: MatchDetailView(match: match)) {
            HStack(spacing: 12) {
                DinoAvatarView(config: AvatarConfig(), size: 40) // Would use opponent's avatar
                
                VStack(alignment: .leading, spacing: 4) {
                    Text(match.gameTitle ?? "Unknown Game")
                        .font(.subheadline)
                        .fontWeight(.medium)
                    
                    Text(matchResultText)
                        .font(.caption)
                        .foregroundColor(.secondary)
                    
                    if let desc = match.description {
                        Text(desc)
                            .font(.caption2)
                            .foregroundColor(.secondary.opacity(0.7))
                    }
                }
                
                Spacer()
                
                Text(timeAgo(match.playedAt))
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color.secondary.opacity(0.05))
            .cornerRadius(8)
        }
        .accessibilityLabel("Match: \(match.gameTitle ?? "Unknown Game"), \(matchResultText)")
    }
    
    private var matchResultText: String {
        switch match.result.type {
        case .win:
            if let winners = match.result.winnerUids, winners.count == 1 {
                return "You won"
            }
            return "Won"
        case .draw:
            return "Draw"
        case .coopWin:
            return "We won"
        case .coopLoss:
            return "We lost"
        case .progress:
            if let label = match.result.progressLabel {
                return label
            } else {
                return "Progress: \(match.result.progressPercent ?? 0)%"
            }
        @unknown default:
            return "Unknown"
        }
    }
    
    private func timeAgo(_ date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        
        if interval < 60 {
            return "Just now"
        } else if interval < 3600 {
            return "\(Int(interval / 60))m"
        } else if interval < 86400 {
            return "\(Int(interval / 3600))h"
        } else if interval < 604800 {
            return "\(Int(interval / 86400))d"
        } else {
            return "\(Int(interval / 604800))w"
        }
    }
}

// MARK: - Friend Match Row Component

struct HomeFriendMatchRow: View {
    let match: Match
    
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(matchResultText)
                    .font(.subheadline)
                    .fontWeight(.medium)
                
                Text(match.gameTitle ?? "Unknown Game")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
            
            Text(timeAgo(match.playedAt))
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding()
        .background(Color.secondary.opacity(0.05))
        .cornerRadius(8)
        .accessibilityLabel("Friend activity: \(matchResultText), \(match.gameTitle ?? "Unknown Game")")
    }
    
    private var matchResultText: String {
        // Simplified - would show actual player names
        "Friend activity"
    }
    
    private func timeAgo(_ date: Date) -> String {
        let interval = Date().timeIntervalSince(date)
        
        if interval < 3600 {
            return "\(Int(interval / 60))m"
        } else if interval < 86400 {
            return "\(Int(interval / 3600))h"
        } else {
            return "\(Int(interval / 86400))d"
        }
    }
}

#Preview {
    HomeView(environment: AppEnvironment(useInMemory: true))
}
