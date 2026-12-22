//
//  GameDetailView.swift
//  Rematch
//
//  Game detail: hero cover, real stats (record, win %, streak), head-to-head leaderboard,
//  media from matches, house rules, match history, and a sticky "Log match" action.
//

import SwiftUI

struct GameDetailView: View {
    let game: Game
    var matchRepository: MatchRepository?

    @EnvironmentObject var environment: AppEnvironment

    @State private var houseRules = ""
    @State private var matches: [Match] = []
    @State private var stats = GameStats()
    @State private var names: [String: User] = [:]
    @State private var inLibrary = true
    @State private var phase: Phase = .loading
    @State private var showNewMatchSheet = false
    @State private var viewerIndex: Int?
    @State private var libraryTrigger = 0

    enum Phase: Equatable { case loading, loaded, failed(String) }

    init(game: Game, matchRepository: MatchRepository? = nil) {
        self.game = game
        self.matchRepository = matchRepository
    }

    private var uid: String { environment.authProvider.currentUserUid ?? "" }

    private var mediaItems: [MediaPath] {
        matches.flatMap { $0.media }.map { MediaPath(path: $0.path, type: $0.type == .video ? .video : .photo) }
    }

    private var thumbPaths: [String?] {
        matches.flatMap { $0.media }.map { $0.thumbPath }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: GamesTheme.spacingXL) {
                hero
                VStack(alignment: .leading, spacing: GamesTheme.spacingXL) {
                    if case .failed(let message) = phase {
                        ContentUnavailableView {
                            Label("Couldn't Load", systemImage: "wifi.exclamationmark")
                        } description: { Text(message) } actions: {
                            Button("Retry") { Task { await loadData() } }.buttonStyle(.borderedProminent)
                        }
                    } else {
                        statsSection
                        if !stats.opponents.isEmpty { leaderboard }
                        if !mediaItems.isEmpty { mediaStrip }
                        HouseRulesSection(houseRules: $houseRules, onSave: saveHouseRules)
                        history
                    }
                }
                .padding(.horizontal, GamesTheme.spacingLG)
                .padding(.bottom, 100)
            }
        }
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .bottom) { logMatchBar }
        .sheet(isPresented: $showNewMatchSheet, onDismiss: { Task { await loadData() } }) {
            NewMatchSheet(environment: environment, selectedGameId: game.id, selectedGameTitle: game.title)
        }
        .mediaViewer(items: mediaItems, selection: $viewerIndex)
        .task { await loadData() }
        .sensoryFeedback(.success, trigger: libraryTrigger)
    }

    // MARK: - Sections

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .frame(height: 280)
                .overlay { GameCoverView(game: game, maxPixel: 1200) }
                .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            VStack(alignment: .leading, spacing: GamesTheme.spacingSM) {
                Text(game.title)
                    .font(.largeTitle.bold())
                    .foregroundStyle(.white)
                    .lineLimit(3)
                HStack(spacing: GamesTheme.spacingSM) {
                    Text(game.mode.displayName).rematchModeBadge(mode: game.mode)
                    Text(game.kind.displayName).font(.subheadline).foregroundStyle(.white.opacity(0.85))
                }
            }
            .padding(GamesTheme.spacingLG)
            .accessibilityElement(children: .combine)
        }
        .frame(height: 280)
    }

    @ViewBuilder private var statsSection: some View {
        let record = game.mode == .coop ? stats.coop : stats.versus
        VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
            Text(game.mode == .coop ? "Team record" : "Your record").font(.title3.weight(.semibold))
            if record.isEmpty && stats.latestProgress == nil {
                Text("No matches yet. Log one to start your record.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Grid(horizontalSpacing: GamesTheme.spacingMD, verticalSpacing: GamesTheme.spacingMD) {
                    GridRow {
                        statTile("Wins", "\(record.wins)", .wins)
                        statTile("Losses", "\(record.losses)", .losses)
                        statTile("Win %", record.winPercent.map { "\($0)%" } ?? "–", nil)
                        if game.mode == .versus { streakTile }
                    }
                }
                if let progress = stats.latestProgress {
                    Label("Latest progress: \(progress)", systemImage: "flag.checkered")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func statTile(_ title: String, _ value: String, _ type: GamesStatType?) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                if let type { Image(systemName: type.icon).foregroundStyle(type.color) }
                Text(value).font(.title2.bold().monospacedDigit()).contentTransition(.numericText())
            }
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(GamesTheme.cardBackground, in: GamesTheme.cardShape)
        .accessibilityElement(children: .combine)
    }

    private var streakTile: some View {
        let s = stats.streak
        return VStack(spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: s >= 0 ? "flame.fill" : "snowflake").foregroundStyle(s >= 0 ? Color.orange : Color.blue)
                Text(s == 0 ? "–" : "\(abs(s))").font(.title2.bold().monospacedDigit())
            }
            Text(s < 0 ? "Losing" : "Streak").font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(GamesTheme.cardBackground, in: GamesTheme.cardShape)
        .accessibilityElement(children: .combine)
    }

    private var leaderboard: some View {
        VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
            Text("Head to head").font(.title3.weight(.semibold))
            VStack(spacing: 0) {
                ForEach(Array(stats.opponents.enumerated()), id: \.element.id) { i, opp in
                    HStack(spacing: GamesTheme.spacingMD) {
                        if let user = names[opp.uid] {
                            DinoAvatarView(config: user.avatar, size: 40)
                        } else {
                            Image(systemName: "person.crop.circle").font(.title).foregroundStyle(.secondary).frame(width: 40, height: 40)
                        }
                        Text(names[opp.uid]?.displayName ?? "Friend").font(.headline)
                        Spacer()
                        Text(opp.record.label).font(.headline.monospacedDigit())
                            .foregroundStyle(opp.record.wins >= opp.record.losses ? GamesTheme.success : GamesTheme.error)
                    }
                    .padding(GamesTheme.spacingMD)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(names[opp.uid]?.displayName ?? "Friend"): \(opp.record.wins) wins, \(opp.record.losses) losses against you")
                    if i < stats.opponents.count - 1 { Divider().padding(.leading, 68) }
                }
            }
            .background(GamesTheme.cardBackground, in: GamesTheme.cardShape)
        }
    }

    private var mediaStrip: some View {
        VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
            Text("Photos & videos").font(.title3.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: GamesTheme.spacingSM) {
                    ForEach(Array(mediaItems.enumerated()), id: \.offset) { i, item in
                        MediaThumb(path: item.path, type: item.type == .video ? .video : .photo,
                                   thumbPath: thumbPaths[i], size: CGSize(width: 120, height: 120)) { viewerIndex = i }
                    }
                }
            }
        }
    }

    @ViewBuilder private var history: some View {
        VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
            Text("Match history").font(.title3.weight(.semibold))
            if phase == .loading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 80)
            } else if matches.isEmpty {
                ContentUnavailableView("No Matches Yet", systemImage: "list.bullet.clipboard",
                                       description: Text("Log your first match of \(game.title)."))
            } else {
                VStack(spacing: 0) {
                    ForEach(matches.sorted { $0.playedAt > $1.playedAt }) { match in
                        MatchSummaryRow(match: match, uid: uid)
                            .padding(GamesTheme.spacingMD)
                        Divider().padding(.leading, GamesTheme.spacingMD)
                    }
                }
                .background(GamesTheme.cardBackground, in: GamesTheme.cardShape)
            }
        }
    }

    private var logMatchBar: some View {
        VStack(spacing: GamesTheme.spacingSM) {
            if !inLibrary {
                Button {
                    Task {
                        try? await environment.gameRepository.addToLibrary(uid: uid, gameId: game.id)
                        withAnimation(.snappy) { inLibrary = true }
                        libraryTrigger += 1
                    }
                } label: {
                    Label("Add to My Games", systemImage: "plus.circle")
                        .frame(maxWidth: .infinity, minHeight: GamesTheme.minHitSize)
                }
                .buttonStyle(.bordered)
            }
            Button { showNewMatchSheet = true } label: {
                Label("Log match", systemImage: "plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(.horizontal, GamesTheme.spacingLG)
        .padding(.vertical, GamesTheme.spacingMD)
        .background(.bar)
    }

    // MARK: - Data

    private func loadData() async {
        let repo = matchRepository ?? environment.matchRepository
        do {
            async let rules = environment.gameRepository.getHouseRules(uid: uid, gameId: game.id)
            async let library = environment.gameRepository.isInLibrary(uid: uid, gameId: game.id)
            let loaded = try await repo.getMatches(for: uid, gameId: game.id)
            houseRules = (try? await rules) ?? ""
            inLibrary = (try? await library) ?? true
            withAnimation(.snappy) {
                matches = loaded
                stats = GameStats.compute(matches: loaded, uid: uid, gameId: game.id)
                phase = .loaded
            }
            for opp in stats.opponents where names[opp.uid] == nil {
                if let user = try? await environment.userRepository.getUser(uid: opp.uid) { names[opp.uid] = user }
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func saveHouseRules(_ rules: String) async -> Bool {
        do {
            try await environment.gameRepository.updateHouseRules(uid: uid, gameId: game.id,
                                                                  houseRules: rules.isEmpty ? nil : rules)
            houseRules = rules
            return true
        } catch {
            return false
        }
    }
}

// MARK: - House rules (edits a draft; Cancel reverts; failure keeps the editor open)

struct HouseRulesSection: View {
    @Binding var houseRules: String
    let onSave: (String) async -> Bool

    @State private var isEditing = false
    @State private var draft = ""
    @State private var isSaving = false
    @State private var failed = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
            HStack {
                Text("House rules").font(.title3.weight(.semibold))
                Spacer()
                if !isEditing && !houseRules.isEmpty {
                    Button("Edit") { begin() }.frame(minHeight: GamesTheme.minHitSize)
                }
            }
            if isEditing {
                TextField("e.g. No trading in the first 3 turns", text: $draft, axis: .vertical)
                    .lineLimit(3...10)
                    .focused($focused)
                    .padding(GamesTheme.spacingMD)
                    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: GamesTheme.radiusMD, style: .continuous))
                if failed {
                    Label("Couldn't save. Check your connection and try again.", systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(GamesTheme.error)
                }
                HStack {
                    Button("Cancel", role: .cancel) { withAnimation(.snappy) { isEditing = false; failed = false } }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button {
                        Task {
                            isSaving = true
                            let ok = await onSave(draft.trimmingCharacters(in: .whitespacesAndNewlines))
                            isSaving = false
                            failed = !ok
                            if ok { withAnimation(.snappy) { isEditing = false } }
                        }
                    } label: {
                        if isSaving { ProgressView() } else { Text("Save") }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(isSaving)
                }
                .controlSize(.large)
            } else if houseRules.isEmpty {
                Button { begin() } label: {
                    Label("Tap to add house rules", systemImage: "pencil")
                        .frame(maxWidth: .infinity, minHeight: GamesTheme.minHitSize, alignment: .leading)
                }
            } else {
                Text(houseRules).font(.body)
            }
        }
        .padding(GamesTheme.spacingLG)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(GamesTheme.cardBackground, in: GamesTheme.cardShape)
    }

    private func begin() {
        draft = houseRules
        failed = false
        withAnimation(.snappy) { isEditing = true }
        focused = true
    }
}

struct MatchSummaryRow: View {
    let match: Match
    var uid: String = ""

    private var outcome: (text: String, symbol: String, color: Color) {
        switch match.result.type {
        case .win:
            (match.result.winnerUids ?? []).contains(uid)
                ? ("Win", "arrow.up.circle.fill", GamesTheme.success) : ("Loss", "arrow.down.circle.fill", GamesTheme.error)
        case .draw: ("Draw", "equal.circle.fill", .secondary)
        case .coopWin: ("Co-op win", "arrow.up.circle.fill", GamesTheme.success)
        case .coopLoss: ("Co-op loss", "arrow.down.circle.fill", GamesTheme.error)
        case .progress: ("Progress", "flag.checkered", .blue)
        }
    }

    var body: some View {
        HStack(spacing: GamesTheme.spacingMD) {
            Image(systemName: outcome.symbol).foregroundStyle(outcome.color).font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(outcome.text).font(.headline)
                if let desc = match.description, !desc.isEmpty {
                    Text(desc).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            Spacer()
            Text(match.playedAt, format: .dateTime.month(.abbreviated).day().year())
                .font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

extension MatchResult.Kind {
    var displayName: String {
        switch self {
        case .win: "Win"
        case .draw: "Draw"
        case .coopWin: "Co-op Win"
        case .coopLoss: "Co-op Loss"
        case .progress: "Progress"
        }
    }
}

#Preview("Versus (in-memory)") {
    NavigationStack {
        GameDetailView(game: Game(id: "catan", title: "Catan", kind: .board, mode: .versus, createdBy: "user_raptor_001"))
    }
    .environmentObject(AppEnvironment(useInMemory: true, signedIn: true))
}

#Preview("Co-op (dark)") {
    NavigationStack {
        GameDetailView(game: Game(id: "stardew-valley", title: "Stardew Valley", kind: .video, mode: .coop, createdBy: "user_raptor_001"))
    }
    .environmentObject(AppEnvironment(useInMemory: true, signedIn: true))
    .preferredColorScheme(.dark)
}
