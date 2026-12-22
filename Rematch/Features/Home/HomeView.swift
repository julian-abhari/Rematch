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
    @State private var feedReload = 0
    @State private var showFriends = false
    @State private var recentMatches: [Match] = []
    @State private var friends: [User] = []
    @State private var me: User?
    @State private var extraUsers: [User] = []
    @State private var rematchRival: User?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var toast: String?
    @State private var knownMatchCount: Int?
    @ScaledMetric(relativeTo: .largeTitle) private var scoreSize: CGFloat = 44
    @ScaledMetric(relativeTo: .footnote) private var heroAvatarWidth: CGFloat = 80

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
    
    /// 1:1 matches between me and the selected rival (shared stats services do the counting).
    private var h2hMatches: [Match] {
        guard let rival = mainRival, let me = myUid else { return [] }
        return HeadToHeadStats.getMatchesBetween(allMatches: rivalMatches, player1Uid: me, player2Uid: rival.id)
    }

    private var headToHeadRecord: HeadToHeadSummary {
        guard let rival = mainRival, let me = myUid else { return HeadToHeadSummary(player1Wins: 0, player2Wins: 0, draws: 0) }
        return HeadToHeadStats.calculateSummary(from: h2hMatches, player1Uid: me, player2Uid: rival.id)
    }

    private var streakInfo: StreakInfo {
        guard let me = myUid else { return StreakInfo(currentStreak: 0, longestWinStreak: 0, longestLossStreak: 0) }
        return HeadToHeadStats.calculateStreakInfo(from: h2hMatches, playerUid: me)
    }

    private var teamRecord: CoopTeamRecord {
        guard let rival = mainRival else { return CoopTeamRecord(wins: 0, losses: 0) }
        return CoopStats.calculateTeamRecord(from: rivalMatches.filter { $0.participantIds.contains(rival.id) })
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
                    FriendsFeedCard(environment: environment, reloadTrigger: feedReload)
                    myMatchesSection
                }
                .padding(.horizontal, Spacing.lg.rawValue)
                .padding(.bottom, Spacing.xl.rawValue)
            }
            .background(Color(.systemGroupedBackground))
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showFriends, onDismiss: { Task { await loadContent() } }) {
                NavigationStack { FriendsView(environment: environment, embedded: true) }
            }
            .refreshable {
                feedReload += 1
                if let uid = myUid { try? await environment.friendRepository.mirrorFriendRequests(uid: uid) }
                await loadContent()
            }
            .overlay(alignment: .top) {
                if let toast {
                    Label(toast, systemImage: "checkmark.circle.fill")
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, Spacing.lg.rawValue)
                        .frame(minHeight: 44)
                        .background(.regularMaterial, in: Capsule())
                        .shadow(color: .black.opacity(0.12), radius: 8, y: 2)
                        .padding(.top, Spacing.sm.rawValue)
                        .transition(.move(edge: .top).combined(with: .opacity))
                        .accessibilityAddTraits(.isStaticText)
                }
            }
            .sensoryFeedback(.success, trigger: toast) { _, new in new != nil }
            .sensoryFeedback(.impact, trigger: streakInfo.currentStreak) { old, new in old != new && new != 0 }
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
                .accessibilityAddTraits(.isHeader)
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
            Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Spacer()
            trailing()
        }
    }

    private func loadContent() async {
        // Only show the loading state on the first load; refreshes keep content on screen
        if recentMatches.isEmpty && friends.isEmpty { isLoading = true }
        errorMessage = nil
        
        guard let uid = environment.authProvider.currentUserUid else {
            errorMessage = "Not signed in"
            isLoading = false
            return
        }
        
        do {
            // Independent reads run in parallel (not serialized behind each other)
            async let meResult = try? environment.userRepository.getUser(uid: uid)
            async let friendsResult = environment.friendRepository.getFriends(uid: uid)
            async let matchesResult = environment.matchRepository.getMatches(for: uid)
            let loadedMe = await meResult
            let loadedFriends = try await friendsResult
            let loadedMatches = try await matchesResult
            let grew = knownMatchCount.map { loadedMatches.count > $0 } ?? false
            knownMatchCount = loadedMatches.count
            me = loadedMe
            friends = loadedFriends
            withAnimation(reduceMotion ? nil : .snappy) { recentMatches = loadedMatches }

            // Resolve opponents who aren't friends (batch, de-duplicated)
            let known = Set(friends.map(\.id) + [uid])
            let unknown = Set(recentMatches.flatMap(\.participantIds)).subtracting(known)
            extraUsers = await withTaskGroup(of: User?.self) { group in
                for id in unknown { group.addTask { try? await environment.userRepository.getUser(uid: id) } }
                var users: [User] = []
                for await u in group { if let u { users.append(u) } }
                return users
            }

            // Default rival = friend I most recently played 1:1
            if selectedRivalId == nil {
                let recentRival = recentMatches
                    .filter { $0.participantIds.count == 2 }
                    .sorted { $0.playedAt > $1.playedAt }
                    .compactMap { m in m.participantIds.first { $0 != uid } }
                    .first { id in friends.contains { $0.id == id } }
                selectedRivalId = recentRival ?? friends.first?.id
            }
            if grew { showSavedToast() }
        } catch {
            errorMessage = "Couldn't load your matches. Check your connection and retry."
        }
        
        isLoading = false
    }

    /// Payoff after logging a match: where the rivalry stands now.
    private func showSavedToast() {
        guard let rival = mainRival else { return }
        let r = headToHeadRecord
        let streak = streakInfo.currentStreak
        var text: String
        if r.totalGames == 0 { text = "Match saved" }
        else if r.player1Wins == r.player2Wins { text = "Tied \(r.player1Wins)–\(r.player2Wins) with \(rival.displayName)" }
        else if r.player1Wins > r.player2Wins { text = "You lead \(r.player1Wins)–\(r.player2Wins)" }
        else { text = "\(rival.displayName) leads \(r.player2Wins)–\(r.player1Wins)" }
        if streak > 1 { text += " · W\(streak)" }
        withAnimation(.snappy) { toast = text }
        Task {
            try? await Task.sleep(for: .seconds(3))
            withAnimation(.snappy) { toast = nil }
        }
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
            } else if isLoading {
                rivalSkeleton
            } else {
                ContentUnavailableView {
                    Label("No rival yet", systemImage: "person.2")
                } description: {
                    Text("Add a friend, then log your first match.")
                } actions: {
                    Button("Find friends") { showFriends = true }
                        .buttonStyle(.borderedProminent)
                        .frame(minHeight: 44)
                }
                .frame(maxWidth: .infinity)
                .cardStyle()
            }
        }
    }

    /// Same footprint as the rival card so the layout doesn't jump when data arrives.
    private var rivalSkeleton: some View {
        VStack(spacing: Spacing.lg.rawValue) {
            HStack(spacing: Spacing.md.rawValue) {
                Circle().frame(width: 64, height: 64)
                Text("0 – 0").font(.system(size: scoreSize, weight: .bold, design: .rounded)).frame(maxWidth: .infinity)
                Circle().frame(width: 64, height: 64)
            }
            RoundedRectangle(cornerRadius: Radius.md.rawValue).frame(height: 50)
        }
        .padding(Spacing.lg.rawValue)
        .cardStyle()
        .redacted(reason: .placeholder)
        .accessibilityLabel("Loading rivalry")
    }

    private func rivalCard(_ rival: User) -> some View {
        let record = headToHeadRecord
        let info = streakInfo
        let streak = info.currentStreak
        return VStack(spacing: Spacing.lg.rawValue) {
            HStack(alignment: .top, spacing: Spacing.md.rawValue) {
                heroAvatar(me?.avatar ?? AvatarConfig(), name: "You", avatarName: me?.displayName, id: me?.id,
                           expression: streak > 0 ? .smug : (streak < 0 ? .shocked : .neutral))
                VStack(spacing: Spacing.sm.rawValue) {
                    Text("\(record.player1Wins) – \(record.player2Wins)")
                        .font(.system(size: scoreSize, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.5)
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .snappy, value: record.player1Wins * 1000 + record.player2Wins)
                    if record.draws > 0 {
                        Text("\(record.draws) draw\(record.draws == 1 ? "" : "s")").font(.caption).foregroundStyle(.secondary)
                    }
                    if record.totalGames == 0 {
                        Text("No matches yet. Play your first!")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                heroAvatar(rival.avatar, name: rival.displayName, avatarName: rival.displayName, id: rival.id,
                           expression: streak < 0 ? .smug : (streak > 0 ? .shocked : .neutral))
            }

            if record.totalGames > 0 { streakStrip(info) }

            if teamRecord.wins > 0 || teamRecord.losses > 0 {
                Label("Co-op team record \(teamRecord.wins)–\(teamRecord.losses)", systemImage: "person.2.fill")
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
        .accessibilityLabel("You versus \(rival.displayName): \(record.player1Wins) wins, \(record.player2Wins) losses\(record.draws > 0 ? ", \(record.draws) draws" : "")")
    }

    private func heroAvatar(_ config: AvatarConfig, name: String, avatarName: String?, id: String?, expression: DinoExpression) -> some View {
        VStack(spacing: Spacing.xs.rawValue) {
            AvatarView(config: config, expression: expression, size: 64, name: avatarName, id: id)
            Text(name).font(.footnote.weight(.medium)).lineLimit(1)
        }
        .frame(width: heroAvatarWidth)
    }

    /// Current streak as a second hero stat, with the best run alongside.
    private func streakStrip(_ info: StreakInfo) -> some View {
        let streak = info.currentStreak
        let title: String
        let symbol: String
        let tint: Color
        if streak > 0 { title = "Win streak \(streak)"; symbol = "flame.fill"; tint = .orange }
        else if streak < 0 { title = "Lost \(-streak) in a row"; symbol = "arrow.down.right"; tint = .secondary }
        else { title = "No streak"; symbol = "equal"; tint = .secondary }
        return HStack(spacing: Spacing.md.rawValue) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(tint)
                .symbolEffect(.bounce, value: streak)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).contentTransition(.numericText())
                if info.longestWinStreak > 0 {
                    Text("Your best: \(info.longestWinStreak) in a row").font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Spacing.md.rawValue)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: Radius.md.rawValue, style: .continuous).fill(tint.opacity(0.12)))
        .accessibilityElement(children: .combine)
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
                    Text("Log your first match to start the scoreboard.")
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
            HStack(spacing: Spacing.md.rawValue) {
                let expression: DinoExpression = didIWin ? (match.mode == .versus ? .smug : .happy) : .neutral
                AvatarView(config: opponent?.avatar ?? AvatarConfig(), expression: expression, size: 44, name: opponent?.displayName, id: opponent?.id)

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

                Text(Self.abbreviated.localizedString(for: match.playedAt, relativeTo: Date()))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(Spacing.lg.rawValue)
            .frame(minHeight: 44)
            .cardStyle()
        }
        .accessibilityLabel("Match: \(match.gameTitle ?? "Casual match"), \(matchResultText), \(Self.spoken.localizedString(for: match.playedAt, relativeTo: Date()))")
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
    
    private static let abbreviated: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter(); f.unitsStyle = .abbreviated; f.dateTimeStyle = .named; return f
    }()
    private static let spoken: RelativeDateTimeFormatter = {
        let f = RelativeDateTimeFormatter(); f.unitsStyle = .full; f.dateTimeStyle = .named; return f
    }()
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
                AvatarView(config: friend.avatar, expression: isSelected ? .happy : .neutral, size: 28, name: friend.displayName, id: friend.id, showsRing: isSelected)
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
