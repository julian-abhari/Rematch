//
//  HomeView.swift
//  Rematch
//
//  Home tab with friends feed and recent matches (M2 UI)
//

import SwiftUI

struct HomeView: View {
    let environment: AppEnvironment
    @Binding var showNewMatchSheet: Bool
    @State private var friendsFeedMatches: [Match] = []
    @State private var recentMatches: [Match] = []
    @State private var friends: [User] = []
    @State private var me: User?
    @State private var isLoading = true
    @State private var errorMessage: String?
    
    // Selected rival (defaults to first friend)
    @State private var selectedRivalId: String?
    
    // Computed properties for rival header (1:1 matches only)
    private var myUid: String? { environment.authProvider.currentUserUid }
    
    private var rivalMatches: [Match] {
        recentMatches.filter { $0.participantIds.count == 2 }
    }
    
    private var mainRival: User? {
        if let rivalId = selectedRivalId,
           let rival = friends.first(where: { $0.id == rivalId }) {
            return rival
        }
        // Default to first friend
        return friends.first
    }
    
    private var headToHeadRecord: (wins: Int, losses: Int) {
        guard let rival = mainRival else { return (0, 0) }
        
        let h2hMatches = rivalMatches.filter { $0.participantIds.contains(rival.id) }
        
        let wins = h2hMatches.filter { match in
            guard let winners = match.result.winnerUids else { return false }
            // Check if I won (myUid is in winners and it's a versus win)
            return winners.contains(myUid ?? "") && match.mode == .versus
        }.count
        
        let losses = h2hMatches.filter { match in
            guard let winners = match.result.winnerUids else { return false }
            // Check if rival won (rival is in winners and it's a versus win)
            return winners.contains(rival.id) && match.mode == .versus
        }.count
        
        return (wins, losses)
    }
    
    private var streakCount: Int {
        // Count consecutive wins/losses from most recent match
        var streak = 0
        let sortedMatches = rivalMatches
            .filter { $0.participantIds.contains(mainRival?.id ?? "") }
            .sorted { $0.playedAt > $1.playedAt }
        
        for match in sortedMatches {
            guard let winners = match.result.winnerUids else { continue }
            
            if streak == 0 {
                // First match sets the direction
                if winners.contains(myUid ?? "") && match.mode == .versus {
                    streak = 1
                } else if winners.contains(mainRival?.id ?? "") && match.mode == .versus {
                    streak = -1
                }
            } else {
                // Continue or break streak
                let currentIsWin = winners.contains(myUid ?? "") && match.mode == .versus
                if (streak > 0 && !currentIsWin) || (streak < 0 && currentIsWin) {
                    break
                } else if currentIsWin {
                    streak += 1
                } else {
                    streak -= 1
                }
            }
        }
        
        return streak
    }
    
    private var teamRecord: (wins: Int, losses: Int) {
        // Co-op team record with selected rival
        guard let rival = mainRival else { return (0, 0) }
        
        let coopMatches = rivalMatches.filter { $0.mode == .coop && $0.participantIds.contains(rival.id) }
        
        let wins = coopMatches.filter { $0.result.type == .coopWin }.count
        let losses = coopMatches.filter { $0.result.type == .coopLoss }.count
        
        return (wins, losses)
    }
    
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
            .onDisappear {
                // Reload when sheet dismisses (new match saved)
                if showNewMatchSheet {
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
            me = try? await environment.userRepository.getUser(uid: uid)
            // Load friends first (needed for rival header)
            friends = try await environment.friendRepository.getFriends(uid: uid)
            
            // Set default rival to first friend if not set
            friendsFeedMatches = try await environment.matchRepository.getFriendsFeed(for: uid, limit: 10)
            recentMatches = try await environment.matchRepository.getMatches(for: uid)

            // Default rival = friend I most recently played 1:1
            if selectedRivalId == nil {
                let recentRival = recentMatches
                    .filter { $0.participantIds.count == 2 }
                    .sorted { $0.playedAt > $1.playedAt }
                    .compactMap { m in m.participantIds.first { $0 != uid } }
                    .first { id in friends.contains { $0.id == id } }
                selectedRivalId = recentRival ?? friends.first?.id
            }
        } catch {
            errorMessage = "Failed to load content: \(error.localizedDescription)"
        }
        
        isLoading = false
    }
    
    private var rivalHeaderSection: some View {
        VStack(spacing: 16) {
            // Friend chips for rival selection
            if friends.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(friends) { friend in
                            RivalChip(
                                friend: friend,
                                isSelected: selectedRivalId == friend.id
                            ) {
                                withAnimation(.snappy) {
                                    selectedRivalId = friend.id
                                    Haptics.selection()
                                }
                            }
                        }
                    }
                }
            }
            
            // Head-to-head score with avatars
            HStack(spacing: 20) {
                // My avatar (winner expression if on winning streak)
                DinoAvatarView(
                    config: me?.avatar ?? AvatarConfig(),
                    expression: streakCount > 0 ? .smug : (streakCount < 0 ? .shocked : .neutral),
                    size: 60
                )
                
                // Score display with numeric transition
                VStack {
                    Text("\(headToHeadRecord.wins) – \(headToHeadRecord.losses)")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .contentTransition(.numericText())
                    
                    if streakCount > 0 {
                        Label("W\(streakCount)", systemImage: "flame.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .symbolEffect(.bounce, value: streakCount)
                    } else if streakCount < 0 {
                        Text("L\(-streakCount) streak...")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                
                // Rival avatar (smug if winning, shocked if losing)
                DinoAvatarView(
                    config: mainRival?.avatar ?? AvatarConfig(),
                    expression: streakCount < 0 ? .smug : (streakCount > 0 ? .shocked : .neutral),
                    size: 60
                )
            }
            
            // Team record for co-op
            if teamRecord.wins > 0 || teamRecord.losses > 0 {
                Text("Team record \(teamRecord.wins)–\(teamRecord.losses)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
    
    private var friendsFeedSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Friends")
                    .font(.headline)
                Spacer()
            }
            
            if isLoading && friendsFeedMatches.isEmpty {
                ProgressView()
                    .padding(.vertical, 20)
            } else if friendsFeedMatches.isEmpty {
                EmptyStateView(
                    title: "No friend activity",
                    message: "Add friends to see their matches!",
                    actionLabel: nil,
                    onAction: nil
                )
            } else {
                ForEach(friendsFeedMatches.prefix(5), id: \.id) { match in
                    HomeFriendMatchRow(match: match, friends: friends)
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
                NavigationLink("See all") {
                    MatchesView(environment: environment, embedded: true)
                }
                .font(.subheadline)
            }
            
            if isLoading && recentMatches.isEmpty {
                ProgressView()
                    .padding(.vertical, 20)
            } else if recentMatches.isEmpty {
                EmptyStateView(
                    title: "No matches yet",
                    message: "Log your first match to start keeping score!",
                    actionLabel: "Log Match",
                    onAction: { showNewMatchSheet = true }
                )
            } else {
                ForEach(recentMatches.prefix(10), id: \.id) { match in
                    MatchRow(match: match, currentUid: myUid ?? "", environment: environment, friends: friends)
                }
            }
        }
    }
}

// MARK: - Match Row Component

struct MatchRow: View {
    let match: Match
    let currentUid: String
    let environment: AppEnvironment
    // Inject friends list to resolve user names/avatars
    let friends: [User]
    
    // Helper to get my uid (use injected currentUid, not participantIds.first)
    private var myUid: String { currentUid }
    
    // Get opponent (non-me participant)
    private var opponent: User? {
        let opponentUid = match.participantIds.first { $0 != myUid }
        return friends.first { $0.id == opponentUid }
    }
    
    // Check if I won this match
    private var didIWin: Bool {
        guard let winners = match.result.winnerUids else { return false }
        
        switch match.result.type {
        case .win:
            // Versus win - check if myUid is in winners
            return winners.contains(myUid) && match.mode == .versus
        case .coopWin:
            // Co-op win - we both won
            return true
        default:
            return false
        }
    }
    
    var body: some View {
        NavigationLink(destination: MatchDetailView(match: match, environment: environment, friends: friends)) {
            HStack(spacing: 12) {
                let expression: DinoExpression = didIWin ? (match.mode == .versus ? .smug : .happy) : .neutral
                DinoAvatarView(config: opponent?.avatar ?? AvatarConfig(), expression: expression, size: 44)

                VStack(alignment: .leading, spacing: 2) {
                    Text(match.gameTitle ?? "Unknown Game")
                        .font(.headline)
                    Text(matchResultText)
                        .font(.subheadline)
                        .foregroundStyle(didIWin ? Color.green : Color.secondary)
                    if let desc = match.description, !desc.isEmpty {
                        Text(desc)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Text(timeAgo(match.playedAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(minHeight: 44)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .accessibilityLabel("Match: \(match.gameTitle ?? "Unknown Game"), \(matchResultText), \(timeAgo(match.playedAt)) ago")
        .buttonStyle(.plain)
    }

    private var matchResultText: String {
        switch match.result.type {
        case .win:
            guard let winners = match.result.winnerUids, !winners.isEmpty else { return "Won" }
            let name = opponent?.displayName ?? "opponent"
            return winners.contains(myUid) ? "You beat \(name)" : "\(name) won"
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
    let friends: [User]
    
    // Helper to resolve participant name from uid
    private func getParticipantName(_ uid: String) -> String {
        friends.first(where: { $0.id == uid })?.displayName ?? "Someone"
    }
    
    // Helper to get result text with actual player names
    private var matchResultText: String {
        let p1Uid = match.participantIds.first ?? ""
        let p2Uid = match.participantIds.last ?? ""
        let p1Name = getParticipantName(p1Uid)
        let p2Name = getParticipantName(p2Uid)
        
        switch match.result.type {
        case .win:
            if let winners = match.result.winnerUids, !winners.isEmpty {
                return "\(p1Name) beat \(p2Name)"
            }
            return "\(p1Name) won"
        case .draw:
            return "Draw between \(p1Name) and \(p2Name)"
        case .coopWin:
            return "\(p1Name) and \(p2Name) won together"
        case .coopLoss:
            return "\(p1Name) and \(p2Name) lost together"
        case .progress:
            if let label = match.result.progressLabel {
                return "Progress: \(label)"
            } else {
                return "Progress: \(match.result.progressPercent ?? 0)%"
            }
        @unknown default:
            return "Friend activity"
        }
    }
    
    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(matchResultText)
                    .font(.subheadline)
                    .fontWeight(.medium)
                
                Text(match.gameTitle ?? "Unknown Game")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            
            Spacer()
            
            Text(timeAgo(match.playedAt))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding()
        .background(Color(.tertiarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityLabel("Friend activity: \(matchResultText), \(match.gameTitle ?? "Unknown Game")")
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

// MARK: - Rival Chip Component

/// Horizontal chip for rival selection in header
struct RivalChip: View {
    let friend: User
    let isSelected: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                DinoAvatarView(
                    config: friend.avatar,
                    expression: isSelected ? .happy : .neutral,
                    size: 32
                )
                Text(friend.displayName)
                    .font(.caption)
                    .fontWeight(isSelected ? .bold : .medium)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                Capsule()
                    .fill(isSelected ? Color.accentColor : Color.secondary.opacity(0.2))
            )
            .foregroundColor(isSelected ? .white : .secondary)
        }
    }
}

#Preview {
    HomeView(environment: AppEnvironment(useInMemory: true), showNewMatchSheet: .constant(false))
}
