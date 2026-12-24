//
//  GameDetailView.swift
//  Rematch
//
//  Game detail: hero cover, real stats (record, win %, streak), head-to-head leaderboard,
//  media from matches, house rules, match history, and a sticky "Log match" action.
//

import SwiftUI

struct GameDetailView: View {
    @State private var game: Game
    var matchRepository: MatchRepository?

    @EnvironmentObject var environment: AppEnvironment

    @State private var houseRules = ""
    @State private var matches: [Match] = []
    @State private var stats = GameStats()
    @State private var names: [String: User] = [:]
    @State private var inLibrary = true   // shown in My Games
    @State private var phase: Phase = .loading
    @State private var showNewMatchSheet = false
    @State private var viewerIndex: Int?
    @State private var libraryTrigger = 0
    @State private var actionError: String?
    @State private var isAdmin = false
    @State private var showEdit = false
    @State private var confirmDelete = false
    @State private var manageError: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    enum Phase: Equatable { case loading, loaded, failed(String) }

    init(game: Game, matchRepository: MatchRepository? = nil) {
        _game = State(initialValue: game)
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
        ScrollViewReader { proxy in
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
                        mediaStrip
                        HouseRulesSection(houseRules: $houseRules, onSave: saveHouseRules)
                        history
                    }
                }
                .padding(.horizontal, GamesTheme.spacingLG)
                .padding(.bottom, GamesTheme.spacingXL)
            }
        }
        .contentMargins(.bottom, 24, for: .scrollContent)
        .scrollDismissesKeyboard(.interactively)
        .task(id: phase) {
            #if DEBUG
            if phase == .loaded, CommandLine.arguments.contains("-debugScrollBottom") {
                try? await Task.sleep(for: .milliseconds(400))
                withAnimation(nil) { proxy.scrollTo("history", anchor: .top) }
            }
            #endif
        }
        }
        .ignoresSafeArea(edges: .top)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.automatic, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)   // back button sits on the cover art: keep it legible
        .safeAreaInset(edge: .bottom) { logMatchBar }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { showEdit = true } label: { Label("Edit game", systemImage: "pencil") }
                    if inLibrary {
                        Button { Task { await removeFromMyGames() } } label: { Label("Remove from My Games", systemImage: "minus.circle") }
                    }
                    if isAdmin {
                        Button(role: .destructive) { confirmDelete = true } label: { Label("Delete game", systemImage: "trash") }
                    }
                } label: {
                    Label("Game options", systemImage: "ellipsis")
                }
            }
        }
        .sheet(isPresented: $showEdit) {
            NavigationStack { EditGameView(game: game) { game = $0 } }
        }
        .confirmationDialog("Delete \(game.title) for everyone?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete game", role: .destructive) { Task { await deleteGame() } }
        } message: { Text("This can't be undone. Logged matches are kept.") }
        .alert("Something went wrong", isPresented: Binding(get: { manageError != nil }, set: { if !$0 { manageError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(manageError ?? "") }
        .task { isAdmin = await environment.userRepository.isAdmin(uid: uid) }
        // No onDismiss reload: saving posts `.matchesDidChange`, which reloads once.
        .sheet(isPresented: $showNewMatchSheet) {
            NewMatchSheet(environment: environment, selectedGameId: game.id, selectedGameTitle: game.title)
        }
        .mediaViewer(items: mediaItems, selection: $viewerIndex)
        .task { await loadData() }
        .onReceive(NotificationCenter.default.publisher(for: .matchesDidChange)) { _ in Task { await loadData() } }
        .sensoryFeedback(.success, trigger: libraryTrigger)
        .alert("Couldn't add game", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(actionError ?? "") }
    }

    private func removeFromMyGames() async {
        do {
            try await environment.gameRepository.removeFromLibrary(uid: uid, gameId: game.id)
            NotificationCenter.default.post(name: .gamesDidChange, object: nil)
            dismiss()
        } catch {
            manageError = error.localizedDescription
        }
    }

    private func deleteGame() async {
        do {
            let coverPath = game.coverPhotoPath
            try await environment.gameRepository.deleteGame(id: game.id)
            // Best effort: the game is already gone, so a leftover photo is harmless.
            if let coverPath { try? await environment.storageService.deleteMedia(path: coverPath) }
            NotificationCenter.default.post(name: .gamesDidChange, object: nil)
            dismiss()
        } catch {
            manageError = error.localizedDescription
        }
    }

    // MARK: - Sections

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            Color.clear
                .frame(height: 280)
                .overlay { GameCoverView(game: game, maxPixel: 1200, showsSymbol: !typeSize.isAccessibilitySize) }
                .clipped()
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            LinearGradient(colors: [.black.opacity(0.45), .clear], startPoint: .top, endPoint: .init(x: 0.5, y: 0.35))   // scrim under the back button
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
        .frame(minHeight: 280)
    }

    @ViewBuilder private var statsSection: some View {
        let record = game.mode == .coop ? stats.coop : stats.versus
        VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
            Text(game.mode == .coop ? "Team record" : "Your record").font(.title3.weight(.semibold))
            if phase == .loading {
                skeletonTiles
            } else if record.isEmpty && stats.latestProgress == nil {
                Text("No matches yet. Log one to start your record.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 150 : 76), spacing: GamesTheme.spacingMD)],
                          spacing: GamesTheme.spacingMD) {
                    statTile("Wins", "\(record.wins)", .wins)
                    statTile("Losses", "\(record.losses)", .losses)
                    statTile("Win %", record.winPercent.map { "\($0)%" } ?? "–", nil)
                    if game.mode == .versus { streakTile }
                }
                if let progress = stats.latestProgress {
                    Label("Latest progress: \(progress)", systemImage: "flag.checkered")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Placeholder tiles while the first load is in flight (avoids a misleading "No matches yet" flash).
    private var skeletonTiles: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 150 : 76), spacing: GamesTheme.spacingMD)],
                  spacing: GamesTheme.spacingMD) {
            ForEach(["Wins", "Losses", "Win %", "Streak"], id: \.self) { statTile($0, "00", nil) }
        }
        .redacted(reason: .placeholder)
        .accessibilityLabel("Loading stats")
    }

    private func statTile(_ title: String, _ value: String, _ type: GamesStatType?) -> some View {
        VStack(spacing: 4) {
            HStack(spacing: 4) {
                if let type { Image(systemName: type.icon).foregroundStyle(type.color) }
                Text(value).font(.title2.bold().monospacedDigit()).contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.6)
            }
            Text(title).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(.vertical, GamesTheme.spacingSM)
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
        .padding(.vertical, GamesTheme.spacingSM)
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
                            AvatarView(config: user.avatar, size: 40, name: user.displayName, id: user.id)
                        } else {
                            Image(systemName: "person.crop.circle").font(.title).foregroundStyle(.secondary).frame(width: 40, height: 40)
                        }
                        Text(names[opp.uid]?.displayName ?? "Friend").font(.headline).lineLimit(2)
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
            Text("Photos & videos").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if phase == .loading {
                RoundedRectangle(cornerRadius: GamesTheme.radiusMD, style: .continuous)
                    .fill(Color(.tertiarySystemFill))
                    .frame(height: 120)
                    .redacted(reason: .placeholder)
                    .accessibilityLabel("Loading photos and videos")
            } else if mediaItems.isEmpty {
                HStack(spacing: GamesTheme.spacingMD) {
                    Image(systemName: "photo.on.rectangle.angled").font(.title2).foregroundStyle(.secondary)
                    Text("No photos or videos yet. Attach some when you log a match.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
                .padding(GamesTheme.spacingLG)
                .background(GamesTheme.cardBackground, in: GamesTheme.cardShape)
                .accessibilityElement(children: .combine)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: GamesTheme.spacingSM) {
                        ForEach(Array(mediaItems.enumerated()), id: \.offset) { i, item in
                            MediaThumb(path: item.path, type: item.type == .video ? .video : .photo,
                                       thumbPath: thumbPaths[i], size: CGSize(width: 120, height: 120),
                                       accessibilityName: "\(item.type == .video ? "Video" : "Photo") \(i + 1) of \(mediaItems.count) from \(game.title) matches") { viewerIndex = i }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var history: some View {
        VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
            Text("Match history").font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
            if phase == .loading {
                ProgressView().frame(maxWidth: .infinity, minHeight: 80)
            } else if matches.isEmpty {
                EmptyStateIllustration(
                    symbol: "flag.checkered",
                    title: "No matches yet",
                    message: "Log your first \(game.title) match to start a record and a rivalry.",
                    actionTitle: "Log a match", actionSymbol: "plus", action: { showNewMatchSheet = true }, compact: true
                )
                .background(GamesTheme.cardBackground, in: GamesTheme.cardShape)
            } else {
                VStack(spacing: 0) {
                    let sorted = matches.sorted { $0.playedAt > $1.playedAt }
                    ForEach(Array(sorted.enumerated()), id: \.element.id) { i, match in
                        NavigationLink {
                            MatchDetailView(match: match, environment: environment, friends: Array(names.values))
                        } label: {
                            HStack(spacing: GamesTheme.spacingSM) {
                                MatchSummaryRow(match: match, uid: uid, users: names)
                                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Opens the match")
                        .padding(GamesTheme.spacingMD)
                        if i < sorted.count - 1 { Divider().padding(.leading, 68) }
                    }
                }
                .background(GamesTheme.cardBackground, in: GamesTheme.cardShape)
            }
        }
        .id("history")
    }

    private var logMatchBar: some View {
        VStack(spacing: GamesTheme.spacingSM) {
            if !inLibrary {
                Button {
                    Task {
                        do {
                            try await environment.gameRepository.addToLibrary(uid: uid, gameId: game.id)
                            withAnimation(reduceMotion ? nil : .snappy) { inLibrary = true }
                            libraryTrigger += 1
                        } catch {
                            actionError = error.localizedDescription   // button stays: nothing was added
                        }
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
            async let library = environment.gameRepository.libraryState(uid: uid, gameId: game.id)
            let loaded = try await repo.getMatches(for: uid, gameId: game.id)
            houseRules = (try? await rules) ?? ""
            do { inLibrary = try await library ?? !loaded.isEmpty }   // logged matches list it too
            catch { inLibrary = true }
            withAnimation(reduceMotion ? nil : .snappy) {
                matches = loaded
                stats = GameStats.compute(matches: loaded, uid: uid, gameId: game.id)
                phase = .loaded
            }
            let others = Set(loaded.flatMap(\.participantIds)).subtracting([uid])
            let missing = others.filter { names[$0] == nil }
            let users = environment.userRepository
            let fetched = await withTaskGroup(of: User?.self) { group -> [User] in
                for other in missing { group.addTask { try? await users.getUser(uid: other) } }
                var out: [User] = []
                for await user in group { if let user { out.append(user) } }
                return out
            }
            for user in fetched { names[user.id] = user }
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

    /// Matches the Firestore rule on users/{uid}/games.houseRules.
    static let maxLength = 5000

    @State private var isEditing = false
    @State private var draft = ""
    @State private var isSaving = false
    @State private var failed = false
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
            HStack {
                Text("House rules").accessibilityAddTraits(.isHeader).font(.title3.weight(.semibold))
                Spacer()
                if !isEditing && !houseRules.isEmpty {
                    Button("Edit") { begin() }.frame(minHeight: GamesTheme.minHitSize)
                }
            }
            if isEditing {
                TextField("e.g. No trading in the first 3 turns", text: $draft, axis: .vertical)
                    .lineLimit(3...10)
                    .focused($focused)
                    .onChange(of: draft) { _, new in
                        // The rules reject house rules over 5000 characters: cap at the source.
                        if new.count > Self.maxLength { draft = String(new.prefix(Self.maxLength)) }
                    }
                    .toolbar { ToolbarItemGroup(placement: .keyboard) { Spacer(); Button("Done") { focused = false } } }
                    .padding(GamesTheme.spacingMD)
                    .background(Color(.tertiarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: GamesTheme.radiusMD, style: .continuous))
                if draft.count >= Self.maxLength - 500 {
                    Text("\(draft.count)/\(Self.maxLength)")
                        .font(.caption).foregroundStyle(draft.count >= Self.maxLength ? GamesTheme.error : .secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityLabel("\(draft.count) of \(Self.maxLength) characters")
                }
                if failed {
                    Label("Couldn't save. Check your connection and try again.", systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(GamesTheme.error)
                }
                HStack {
                    Button("Cancel", role: .cancel) { withAnimation(reduceMotion ? nil : .snappy) { isEditing = false; failed = false } }
                        .buttonStyle(.bordered)
                    Spacer()
                    Button {
                        Task {
                            isSaving = true
                            let ok = await onSave(draft.trimmingCharacters(in: .whitespacesAndNewlines))
                            isSaving = false
                            failed = !ok
                            if ok { withAnimation(reduceMotion ? nil : .snappy) { isEditing = false } }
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
        withAnimation(reduceMotion ? nil : .snappy) { isEditing = true }
        focused = true
    }
}

struct MatchSummaryRow: View {
    let match: Match
    var uid: String = ""
    var users: [String: User] = [:]

    private var opponents: [String] { match.participantIds.filter { $0 != uid } }

    private var outcome: (text: String, symbol: String, color: Color) {
        switch match.result.type {
        case .win:
            (match.result.winnerUids ?? []).contains(uid)
                ? ("Win", "arrow.up.circle.fill", GamesTheme.success) : ("Loss", "arrow.down.circle.fill", GamesTheme.error)
        case .draw: ("Draw", "equal.circle.fill", .secondary)
        case .coopWin: ("Win", "arrow.up.circle.fill", GamesTheme.success)
        case .coopLoss: ("Loss", "arrow.down.circle.fill", GamesTheme.error)
        case .progress: ("Progress", "flag.checkered", .blue)
        }
    }

    private var title: String {
        let names = opponents.compactMap { users[$0]?.displayName }
        guard !names.isEmpty else { return match.mode == .coop ? "Co-op session" : "Match" }
        return (match.mode == .coop ? "With " : "vs ") + names.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: GamesTheme.spacingMD) {
            Group {
                if let first = opponents.first, let user = users[first] {
                    AvatarView(config: user.avatar, size: 40, name: user.displayName, id: user.id)
                } else {
                    Image(systemName: "person.crop.circle").font(.title).foregroundStyle(.secondary).frame(width: 40, height: 40)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(1)
                Text(match.playedAt, format: .relative(presentation: .named))
                    .font(.caption).foregroundStyle(.secondary)
                if let desc = match.description, !desc.isEmpty {
                    Text(desc).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: GamesTheme.spacingSM)
            Label(outcome.text, systemImage: outcome.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(outcome.color)
                .labelStyle(.titleAndIcon)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title), \(outcome.text), \(match.playedAt.formatted(.relative(presentation: .named)))")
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
