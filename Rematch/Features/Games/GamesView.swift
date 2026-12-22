//
//  GamesView.swift
//  Rematch
//
//  Games tab: My Games grid (real records), filter, catalog search with add-to-My-Games,
//  empty / loading / error states.
//

import SwiftUI

struct GamesView: View {
    @EnvironmentObject var environment: AppEnvironment

    @State private var searchText = ""
    @State private var catalogResults: [Game] = []
    @State private var isSearching = false
    @State private var myGames: [GameEntry] = []
    @State private var phase: LoadPhase = .loading
    @State private var filter: GameFilter = .all
    @State private var showingAddGame = false
    @State private var addGameTitle = ""
    @State private var selectedGame: Game?
    @State private var addedTrigger = 0
    @State private var errorTrigger = 0
    @State private var actionError: String?

    @Environment(\.dynamicTypeSize) private var typeSize

    struct GameEntry: Identifiable, Equatable {
        let game: Game
        var record: String?
        var id: String { game.id }
        static func == (l: Self, r: Self) -> Bool { l.game.id == r.game.id && l.record == r.record }
    }

    enum LoadPhase: Equatable { case loading, loaded, failed(String) }

    enum GameFilter: String, CaseIterable, Identifiable {
        case all = "All", video = "Video", board = "Board", coop = "Co-op"
        var id: String { rawValue }
        func includes(_ game: Game) -> Bool {
            switch self {
            case .all: true
            case .video: game.kind == .video
            case .board: game.kind == .board
            case .coop: game.mode == .coop
            }
        }
    }

    private var uid: String { environment.authProvider.currentUserUid ?? "" }
    private var trimmedQuery: String { searchText.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isSearchActive: Bool { !trimmedQuery.isEmpty }

    private var visibleGames: [GameEntry] {
        myGames.filter { entry in
            filter.includes(entry.game)
                && (!isSearchActive || entry.game.title.localizedCaseInsensitiveContains(trimmedQuery))
        }
    }

    private var catalogOnly: [Game] {
        let owned = Set(myGames.map(\.id))
        return catalogResults.filter { !owned.contains($0.id) }
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 150), spacing: GamesTheme.spacingLG)]
    }

    var body: some View {
        NavigationStack {
            content
                .navigationTitle("Games")
                .navigationBarTitleDisplayMode(.large)
                .searchable(text: $searchText, prompt: "Search games")
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { addGameTitle = ""; showingAddGame = true } label: { Label("Add Game", systemImage: "plus") }
                    }
                }
                .sheet(isPresented: $showingAddGame) {
                    NavigationStack {
                        AddGameView(initialTitle: addGameTitle) { _ in Task { await load(showSpinner: false) } }
                    }
                }
                .navigationDestination(item: $selectedGame) { GameDetailView(game: $0) }
                .refreshable { await load(showSpinner: false) }
                .task { await load(showSpinner: true) }
                .task(id: trimmedQuery) { await search() }
                .sensoryFeedback(.success, trigger: addedTrigger)
                .sensoryFeedback(.error, trigger: errorTrigger)
                .alert("Couldn't add game", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: { Text(actionError ?? "") }
        }
    }

    // MARK: - Content

    @ViewBuilder private var content: some View {
        switch phase {
        case .loading:
            ScrollView { skeletonGrid.padding(GamesTheme.spacingLG) }
                .scrollDisabled(true)
                .accessibilityLabel("Loading games")
        case .failed(let message):
            ContentUnavailableView {
                Label("Couldn't Load Games", systemImage: "wifi.exclamationmark")
            } description: {
                Text(message)
            } actions: {
                Button("Retry") { Task { await load(showSpinner: true) } }
                    .buttonStyle(.borderedProminent)
            }
        case .loaded:
            if myGames.isEmpty && !isSearchActive {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: GamesTheme.spacingXL) {
                        if !myGames.isEmpty && !isSearchActive { filterPicker }

                        if !visibleGames.isEmpty {
                            VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
                                if isSearchActive { sectionHeader("My Games") }
                                LazyVGrid(columns: columns, spacing: GamesTheme.spacingXL) {
                                    ForEach(visibleGames) { entry in
                                        GameCard(game: entry.game, record: entry.record) { selectedGame = entry.game }
                                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                                    }
                                }
                            }
                        } else if !isSearchActive {
                            ContentUnavailableView("No \(filter.rawValue) Games", systemImage: "line.3.horizontal.decrease.circle",
                                                   description: Text("Try a different filter."))
                        }

                        if isSearchActive { catalogSection }
                    }
                    .padding(.horizontal, GamesTheme.spacingLG)
                    .padding(.bottom, GamesTheme.spacingXL)
                    .animation(.snappy, value: visibleGames)
                }
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: GamesTheme.spacingLG) {
            Text("🦖").font(.system(size: 72)).accessibilityHidden(true)
            Text("No games yet").font(.title2.bold())
            Text("Add a game you play, or search the catalog to find one your friends already track.")
                .font(.body).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button { addGameTitle = ""; showingAddGame = true } label: {
                Label("Add your first game", systemImage: "plus")
                    .frame(minHeight: GamesTheme.minHitSize)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(GamesTheme.spacingXL)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var filterPicker: some View {
        Picker("Filter", selection: $filter.animation(.snappy)) {
            ForEach(GameFilter.allCases) { Text($0.rawValue).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var catalogSection: some View {
        VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
            sectionHeader("Catalog")
            if trimmedQuery.count < 2 {
                Text("Keep typing to search the catalog.").font(.subheadline).foregroundStyle(.secondary)
            } else if isSearching && catalogOnly.isEmpty {
                ProgressView().frame(maxWidth: .infinity, minHeight: GamesTheme.minHitSize)
            } else if catalogOnly.isEmpty && !catalogResults.isEmpty {
                Text("Everything in the catalog that matches is already in My Games.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button { addGameTitle = trimmedQuery; showingAddGame = true } label: {
                    Label("Add \"\(trimmedQuery)\" as a new game", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: GamesTheme.minHitSize)
                }
                .buttonStyle(.bordered)
            } else if catalogOnly.isEmpty {
                ContentUnavailableView.search(text: trimmedQuery)
                Button { addGameTitle = trimmedQuery; showingAddGame = true } label: {
                    Label("Add \"\(trimmedQuery)\" as a new game", systemImage: "plus.circle.fill")
                        .frame(maxWidth: .infinity, minHeight: GamesTheme.minHitSize)
                }
                .buttonStyle(.bordered)
            } else {
                VStack(spacing: GamesTheme.spacingSM) {
                    ForEach(catalogOnly) { game in catalogRow(game) }
                }
            }
        }
    }

    private func catalogRow(_ game: Game) -> some View {
        HStack(spacing: GamesTheme.spacingMD) {
            GameCoverView(game: game, maxPixel: 160)
                .frame(width: 44, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: GamesTheme.radiusSM, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(game.title).font(.headline).lineLimit(2)
                Text("\(game.kind.displayName) · \(game.mode.displayName)").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: GamesTheme.spacingSM)
            Button {
                Task { await add(game) }
            } label: {
                Label("Add to My Games", systemImage: "plus.circle.fill")
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .frame(width: GamesTheme.minHitSize, height: GamesTheme.minHitSize)
            }
            .accessibilityLabel("Add \(game.title) to My Games")
        }
        .padding(GamesTheme.spacingMD)
        .background(GamesTheme.cardBackground, in: GamesTheme.cardShape)
        .contentShape(Rectangle())
        .onTapGesture { selectedGame = game }
    }

    private var skeletonGrid: some View {
        LazyVGrid(columns: columns, spacing: GamesTheme.spacingXL) {
            ForEach(0..<6, id: \.self) { _ in
                VStack(alignment: .leading, spacing: GamesTheme.spacingSM) {
                    Color(.systemGray5).aspectRatio(3.0 / 4.0, contentMode: .fit)
                        .clipShape(GamesTheme.cardShape)
                    Text("Game title").font(.headline)
                    Text("Versus").font(.subheadline)
                }
                .redacted(reason: .placeholder)
            }
        }
    }

    // MARK: - Data

    private func load(showSpinner: Bool) async {
        if showSpinner && myGames.isEmpty { phase = .loading }
        do {
            let games = try await environment.gameRepository.getMyGames(uid: uid, matchRepository: environment.matchRepository)
            let matches = try await environment.matchRepository.getMatches(for: uid)
            let entries = games.map { game -> GameEntry in
                let stats = GameStats.compute(matches: matches, uid: uid, gameId: game.id)
                return GameEntry(game: game, record: stats.cardRecord(mode: game.mode))
            }
            .sorted { $0.game.title.localizedCaseInsensitiveCompare($1.game.title) == .orderedAscending }
            withAnimation(.snappy) { myGames = entries; phase = .loaded }
            #if DEBUG
            applyDebugLaunchArguments()
            #endif
        } catch {
            if myGames.isEmpty { phase = .failed(error.localizedDescription) }
        }
    }

    private func search() async {
        guard trimmedQuery.count >= 2 else { catalogResults = []; isSearching = false; return }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(250))   // debounce; a newer query cancels this task
        guard !Task.isCancelled else { return }
        let results = (try? await environment.gameRepository.searchGames(query: trimmedQuery, limit: 20)) ?? []
        guard !Task.isCancelled else { return }
        catalogResults = results
        isSearching = false
    }

    private func add(_ game: Game) async {
        do {
            try await environment.gameRepository.addToLibrary(uid: uid, gameId: game.id)
            addedTrigger += 1
            await load(showSpinner: false)
        } catch {
            errorTrigger += 1
            actionError = error.localizedDescription
        }
    }

    #if DEBUG
    /// Simulator walkthrough helpers: `-debugOpenGame`, `-debugAddGame`, `-debugSearch <text>`.
    private func applyDebugLaunchArguments() {
        let args = CommandLine.arguments
        if args.contains("-debugOpenGame"), selectedGame == nil { selectedGame = myGames.first?.game }
        if args.contains("-debugAddGame"), !showingAddGame { showingAddGame = true }
        if let i = args.firstIndex(of: "-debugSearch"), i + 1 < args.count, searchText.isEmpty { searchText = args[i + 1] }
    }
    #endif
}

#Preview("My Games (in-memory)") {
    GamesView().environmentObject(AppEnvironment(useInMemory: true))
}

#Preview("Dark") {
    GamesView().environmentObject(AppEnvironment(useInMemory: true)).preferredColorScheme(.dark)
}
