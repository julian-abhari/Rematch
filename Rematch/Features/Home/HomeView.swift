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
    @State private var extraUsers: [User] = []
    @State private var rematchRival: User?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
    
    private var directory: [User] { friends + extraUsers + (me.map { [$0] } ?? []) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.xl.rawValue) {
                    header
                    if let errorMessage {
                        errorBanner(errorMessage)
                    }
                    rivalHeaderSection
                    friendsFeedSection
                    myMatchesSection
                }
                .padding(.horizontal, Spacing.lg.rawValue)
                .padding(.bottom, Spacing.xl.rawValue)
            }
            .background(Color(.systemGroupedBackground))
            .toolbar(.hidden, for: .navigationBar)
            .refreshable { await loadContent() }
            .task {
                await loadContent()
                #if DEBUG
                if DebugLaunch.has("-openRematch") { rematchRival = mainRival }
                #endif
            }
            .onReceive(NotificationCenter.default.publisher(for: .matchesDidChange)) { _ in
                Task { await loadContent() }
            }
            .sheet(item: $rematchRival) { rival in
                NewMatchSheet(environment: environment, opponentId: rival.id)
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Text("Home")
                .font(.largeTitle.weight(.bold))
            Spacer()
            Button {
                showNewMatchSheet = true
            } label: {
                Image(systemName: "plus")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(Color.accentColor.opacity(0.15)))
            }
            .accessibilityLabel("New match")
        }
        .padding(.top, Spacing.sm.rawValue)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: Spacing.md.rawValue) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(message).font(.footnote)
            Spacer()
            Button("Retry") { Task { await loadContent() } }
                .font(.footnote.weight(.semibold))
                .frame(minHeight: 44)
        }
        .padding(Spacing.md.rawValue)
        .cardStyle()
    }

    private func sectionHeader<Trailing: View>(_ title: String, @ViewBuilder trailing: () -> Trailing = { EmptyView() }) -> some View {
        HStack {
            Text(title).font(.title3.weight(.semibold))
            Spacer()
            trailing()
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

            // Resolve feed participants who aren't friends (batch, de-duplicated)
            let known = Set(friends.map(\.id) + [uid])
            let unknown = Set(friendsFeedMatches.flatMap(\.participantIds)).subtracting(known)
            var fetched: [User] = []
            for id in unknown {
                if let u = try? await environment.userRepository.getUser(uid: id) { fetched.append(u) }
            }
            extraUsers = fetched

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
        VStack(alignment: .leading, spacing: Spacing.md.rawValue) {
            if friends.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Spacing.sm.rawValue) {
                        ForEach(friends) { friend in
                            RivalChip(friend: friend, isSelected: selectedRivalId == friend.id) {
                                withAnimation(.snappy) { selectedRivalId = friend.id }
                                Haptics.selection()
                            }
                        }
                    }
                    .padding(.vertical, Spacing.xs.rawValue)
                }
            }

            if let rival = mainRival {
                rivalCard(rival)
            } else if !isLoading {
                ContentUnavailableView {
                    Label("No rival yet", systemImage: "person.2")
                } description: {
                    Text("Add a friend from Me > Friends, then log your first match.")
                }
                .frame(maxWidth: .infinity)
                .cardStyle()
            }
        }
    }

    private func rivalCard(_ rival: User) -> some View {
        let record = headToHeadRecord
        let streak = streakCount
        return VStack(spacing: Spacing.lg.rawValue) {
            HStack(alignment: .top, spacing: Spacing.md.rawValue) {
                heroAvatar(me?.avatar ?? AvatarConfig(), name: "You",
                           expression: streak > 0 ? .smug : (streak < 0 ? .shocked : .neutral))
                VStack(spacing: Spacing.sm.rawValue) {
                    Text("\(record.wins) – \(record.losses)")
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .snappy, value: record.wins * 1000 + record.losses)
                    streakChip(streak)
                }
                .frame(maxWidth: .infinity)
                heroAvatar(rival.avatar, name: rival.displayName,
                           expression: streak < 0 ? .smug : (streak > 0 ? .shocked : .neutral))
            }

            if teamRecord.wins > 0 || teamRecord.losses > 0 {
                Label("Team record \(teamRecord.wins)–\(teamRecord.losses)", systemImage: "person.2.fill")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Button {
                Haptics.impact()
                rematchRival = rival
            } label: {
                Label("Rematch \(rival.displayName)", systemImage: "arrow.trianglehead.2.clockwise.rotate.90")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 28)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(Spacing.lg.rawValue)
        .background(
            RoundedRectangle(cornerRadius: Radius.xl.rawValue, style: .continuous)
                .fill(LinearGradient(
                    colors: [Color.accentColor.opacity(0.22), Color.accentColor.opacity(0.06)],
                    startPoint: .topLeading, endPoint: .bottomTrailing))
                .background(
                    RoundedRectangle(cornerRadius: Radius.xl.rawValue, style: .continuous)
                        .fill(Color(.secondarySystemGroupedBackground)))
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("You versus \(rival.displayName): \(record.wins) wins, \(record.losses) losses")
    }

    private func heroAvatar(_ config: AvatarConfig, name: String, expression: DinoExpression) -> some View {
        VStack(spacing: Spacing.xs.rawValue) {
            DinoAvatarView(config: config, expression: expression, size: 64)
            Text(name).font(.footnote.weight(.medium)).lineLimit(1)
        }
        .frame(width: 80)
    }

    @ViewBuilder
    private func streakChip(_ streak: Int) -> some View {
        if streak > 0 {
            Label("W\(streak)", systemImage: "flame.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(.orange)
                .padding(.horizontal, Spacing.md.rawValue).padding(.vertical, Spacing.xs.rawValue + 2)
                .background(Capsule().fill(Color.orange.opacity(0.18)))
                .symbolEffect(.bounce, value: streak)
                .accessibilityLabel("Win streak \(streak)")
        } else if streak < 0 {
            Label("L\(-streak)", systemImage: "arrow.down.right")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, Spacing.md.rawValue).padding(.vertical, Spacing.xs.rawValue + 2)
                .background(Capsule().fill(Color.secondary.opacity(0.18)))
                .accessibilityLabel("Losing streak \(-streak)")
        } else {
            Text("Even").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
        }
    }

    private var friendsFeedSection: some View {
        VStack(alignment: .leading, spacing: Spacing.md.rawValue) {
            sectionHeader("Friends")
            if isLoading && friendsFeedMatches.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, Spacing.xl.rawValue)
            } else if friendsFeedMatches.isEmpty {
                ContentUnavailableView {
                    Label("No friend activity", systemImage: "person.2")
                } description: {
                    Text("Matches between your friends show up here.")
                }
                .frame(maxWidth: .infinity)
                .cardStyle()
            } else {
                VStack(spacing: Spacing.sm.rawValue) {
                    ForEach(friendsFeedMatches.prefix(5), id: \.id) { match in
                        HomeFriendMatchRow(match: match, friends: directory)
                    }
                }
            }
        }
    }

    private var myMatchesSection: some View {
        VStack(alignment: .leading, spacing: Spacing.md.rawValue) {
            sectionHeader("My Matches") {
                NavigationLink("See all") {
                    MatchesView(environment: environment, embedded: true)
                }
                .font(.subheadline)
                .frame(minHeight: 44)
            }
            if isLoading && recentMatches.isEmpty {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, Spacing.xl.rawValue)
            } else if recentMatches.isEmpty {
                ContentUnavailableView {
                    Label("No matches yet", systemImage: "trophy")
                } description: {
                    Text("Someone's about to go extinct.")
                } actions: {
                    Button("Log a match") { showNewMatchSheet = true }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .cardStyle()
            } else {
                VStack(spacing: Spacing.sm.rawValue) {
                    ForEach(recentMatches.prefix(10), id: \.id) { match in
                        MatchRow(match: match, currentUid: myUid ?? "", environment: environment, friends: directory)
                    }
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
                    Text(match.gameTitle ?? "Casual match")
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
        .accessibilityLabel("Match: \(match.gameTitle ?? "Casual match"), \(matchResultText), \(timeAgo(match.playedAt)) ago")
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

    private func user(_ uid: String?) -> User? { friends.first { $0.id == uid } }
    private func name(_ uid: String?) -> String { user(uid)?.displayName ?? "Someone" }

    private var winnerUid: String? { match.result.type == .win ? match.result.winnerUids?.first : nil }
    private var loserUid: String? { match.participantIds.first { $0 != winnerUid } }
    private var lead: User? { user(winnerUid ?? match.participantIds.first) }

    private var matchResultText: String {
        let a = name(match.participantIds.first)
        let b = name(match.participantIds.last)
        switch match.result.type {
        case .win:
            return winnerUid == nil ? "\(a) won" : "\(name(winnerUid)) beat \(name(loserUid))"
        case .draw: return "\(a) and \(b) drew"
        case .coopWin: return "\(a) and \(b) won together"
        case .coopLoss: return "\(a) and \(b) lost together"
        case .progress: return "\(a) and \(b): \(match.result.progressLabel ?? "\(match.result.progressPercent ?? 0)%")"
        @unknown default: return "Friend activity"
        }
    }

    private var subtitle: String {
        "\(match.gameTitle ?? "Casual match") · \(match.playedAt.formatted(.relative(presentation: .named)))"
    }

    var body: some View {
        HStack(spacing: Spacing.md.rawValue) {
            DinoAvatarView(config: lead?.avatar ?? AvatarConfig(),
                           expression: winnerUid != nil ? .smug : .neutral, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(matchResultText).font(.subheadline.weight(.semibold)).lineLimit(2)
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(Spacing.md.rawValue + 4)
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 44)
        .cardStyle()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(matchResultText), \(subtitle)")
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
            HStack(spacing: Spacing.sm.rawValue) {
                DinoAvatarView(config: friend.avatar, expression: isSelected ? .happy : .neutral, size: 28)
                Text(friend.displayName).font(.subheadline.weight(isSelected ? .bold : .medium))
            }
            .padding(.horizontal, Spacing.md.rawValue)
            .frame(minHeight: 44)
            .background(Capsule().fill(isSelected ? Color.accentColor : Color(.tertiarySystemFill)))
            .foregroundStyle(isSelected ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Rival \(friend.displayName)")
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

#Preview {
    HomeView(environment: AppEnvironment(useInMemory: true), showNewMatchSheet: .constant(false))
}
