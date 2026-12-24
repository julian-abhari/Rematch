//
//  GamesView.swift
//  Rematch
//
//  Games tab: My Games grid (real records), filter, catalog search with add-to-My-Games,
//  browsable All Games list (the whole public catalog, paged),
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
    @Namespace private var zoomNamespace
    @State private var viewerItems: [MediaPath] = []
    @State private var viewerSelection: Int?
    @State private var filterTrigger = 0
    @State private var selectedGame: Game?
    @State private var addedTrigger = 0
    @State private var errorTrigger = 0
    @State private var actionError: String?
    @State private var refreshError: String?
    @State private var searchFailed = false
    @State private var toast: String?
    @State private var allGames: [Game] = []
    @State private var hasMoreGames = false
    @State private var isLoadingMore = false
    @State private var allGamesFailed = false

    private static let pageSize = 30

    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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

    private var visibleAllGames: [Game] { allGames.filter(filter.includes) }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 280 : 150), spacing: GamesTheme.spacingLG, alignment: .top)]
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
                        AddGameView(initialTitle: addGameTitle) { _, coverFailed in
                            Task { await load(showSpinner: false) }
                            if coverFailed { showToast("Game added, but the cover photo couldn't be uploaded. Open the game to try again.") }
                        }
                    }
                }
                .navigationDestination(item: $selectedGame) {
                    GameDetailView(game: $0).gamesZoomTransition(id: $0.id, in: zoomNamespace)
                }
                .mediaViewer(items: viewerItems, selection: $viewerSelection)
                .sensoryFeedback(.selection, trigger: filterTrigger)
                .sensoryFeedback(.impact(weight: .light), trigger: selectedGame?.id)
                .refreshable { await load(showSpinner: false) }
                .task { await load(showSpinner: true) }
                .onReceive(NotificationCenter.default.publisher(for: .gamesDidChange)) { _ in
                    catalogResults = []
                    Task { await load(showSpinner: false); await search() }
                }
                .onReceive(NotificationCenter.default.publisher(for: .matchesDidChange)) { _ in Task { await load(showSpinner: false) } }
                .task(id: trimmedQuery) { await search() }
                .sensoryFeedback(.success, trigger: addedTrigger)
                .sensoryFeedback(.error, trigger: errorTrigger)
                .overlay(alignment: .bottom) { toastView }
                .alert("Couldn't add game", isPresented: Binding(get: { actionError != nil }, set: { if !$0 { actionError = nil } })) {
                    Button("OK", role: .cancel) {}
                } message: { Text(actionError ?? "") }
        }
    }

    // MARK: - Toast / banners

    @ViewBuilder private var toastView: some View {
        if let toast {
            Text(toast)
                .font(.subheadline)
                .padding(GamesTheme.spacingMD)
                .background(.regularMaterial, in: GamesTheme.cardShape)
                .padding(.horizontal, GamesTheme.spacingLG)
                .padding(.bottom, 96)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
        }
    }

    private func showToast(_ message: String) {
        UIAccessibility.post(notification: .announcement, argument: message)
        withAnimation(reduceMotion ? nil : .snappy) { toast = message }
        Task {
            try? await Task.sleep(for: .seconds(4))
            withAnimation(reduceMotion ? nil : .snappy) { if toast == message { toast = nil } }
        }
    }

    @ViewBuilder private var refreshErrorBanner: some View {
        if let refreshError {
            HStack(spacing: GamesTheme.spacingSM) {
                Image(systemName: "wifi.exclamationmark")
                Text(refreshError).font(.subheadline)
                Spacer(minLength: 0)
                Button("Retry") { Task { await load(showSpinner: false) } }.font(.subheadline.weight(.semibold))
            }
            .padding(GamesTheme.spacingMD)
            .background(GamesTheme.errorBackground, in: GamesTheme.cardShape)
            .accessibilityElement(children: .combine)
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
            if myGames.isEmpty && allGames.isEmpty && !isSearchActive {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: GamesTheme.spacingXL) {
                        refreshErrorBanner
                        if !isSearchActive { filterPicker }

                        if !visibleGames.isEmpty {
                            VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
                                if isSearchActive { sectionHeader("My Games") }
                                LazyVGrid(columns: columns, alignment: .leading, spacing: GamesTheme.spacingLG) {
                                    ForEach(visibleGames) { entry in
                                        GameCard(game: entry.game, record: entry.record) { selectedGame = entry.game }
                                            .gamesTransitionSource(id: entry.id, in: zoomNamespace)
                                            .transition(reduceMotion ? .opacity : .scale(scale: 0.9).combined(with: .opacity))
                                    }
                                }
                            }
                        } else if !isSearchActive && !myGames.isEmpty {
                            ContentUnavailableView("No \(filter.rawValue) Games", systemImage: "line.3.horizontal.decrease.circle",
                                                   description: Text("Try a different filter."))
                        }

                        if isSearchActive { catalogSection } else { allGamesSection }
                    }
                    .padding(.horizontal, GamesTheme.spacingLG)
                    .padding(.bottom, GamesTheme.spacingXL)
                    .animation(reduceMotion ? nil : .snappy, value: visibleGames)
                }
                .contentMargins(.bottom, 88, for: .scrollContent)   // clear the floating search bar
                .scrollDismissesKeyboard(.interactively)
            }
        }
    }

    private var emptyState: some View {
        EmptyStateIllustration(
            symbol: "gamecontroller.fill", secondarySymbol: "plus",
            title: "No games yet",
            message: "Add a game you play, or search the catalog for one your friends already track.",
            actionTitle: "Add your first game"
        ) { addGameTitle = ""; showingAddGame = true }
        .frame(maxHeight: .infinity)
    }

    private var filterPicker: some View {
        Picker("Filter", selection: $filter.animation(.snappy)) {
            ForEach(GameFilter.allCases) { Text($0.rawValue).tag($0) }
        }
        .adaptiveSegmentedStyle()
        .onChange(of: filter) { filterTrigger += 1 }
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var catalogSection: some View {
        VStack(alignment: .leading, spacing: GamesTheme.spacingMD) {
            sectionHeader("Catalog")
            if trimmedQuery.count < 2 {
                Text("Keep typing to search the catalog.").font(.subheadline).foregroundStyle(.secondary)
            } else if searchFailed && catalogOnly.isEmpty {
                Label("Couldn't search the catalog. Check your connection.", systemImage: "wifi.exclamationmark")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Try again") { Task { await search() } }.buttonStyle(.bordered)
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

    @ViewBuilder private var allGamesSection: some View {
        let owned = Set(myGames.map(\.id))
        LazyVStack(alignment: .leading, spacing: GamesTheme.spacingSM) {
            sectionHeader("All Games")
            if visibleAllGames.isEmpty && !hasMoreGames && !allGamesFailed {
                Text(allGames.isEmpty ? "No games have been added yet." : "No \(filter.rawValue) games yet.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(visibleAllGames) { game in catalogRow(game, isOwned: owned.contains(game.id)) }
            if allGamesFailed {
                Label("Couldn't load all games. Check your connection.", systemImage: "wifi.exclamationmark")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Try again") { Task { await loadAllGames(more: hasMoreGames) } }.buttonStyle(.bordered)
            } else if hasMoreGames {
                Button { Task { await loadAllGames(more: true) } } label: {
                    Text(isLoadingMore ? "Loading..." : "Show more")
                        .frame(maxWidth: .infinity, minHeight: GamesTheme.minHitSize)
                }
                .buttonStyle(.bordered)
                .disabled(isLoadingMore)
            }
        }
    }

    private func catalogRow(_ game: Game, isOwned: Bool = false) -> some View {
        HStack(spacing: GamesTheme.spacingMD) {
            Button { selectedGame = game } label: {
                HStack(spacing: GamesTheme.spacingMD) {
                    GameCoverView(game: game, maxPixel: 160)
                        .frame(width: 44, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: GamesTheme.radiusSM, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(game.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
                        Text("\(game.kind.displayName) · \(game.mode.displayName)").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(game.title), \(game.kind.displayName), \(game.mode.displayName)")
            .accessibilityHint("Opens the game")
            Spacer(minLength: GamesTheme.spacingSM)
            if isOwned {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
                    .frame(width: GamesTheme.minHitSize, height: GamesTheme.minHitSize)
                    .accessibilityLabel("In My Games")
            } else {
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
        }
        .padding(GamesTheme.spacingMD)
        .background(GamesTheme.cardBackground, in: GamesTheme.cardShape)
    }

    private var skeletonGrid: some View {
        LazyVGrid(columns: columns, spacing: GamesTheme.spacingLG) {
            ForEach(0..<6, id: \.self) { _ in
                VStack(alignment: .leading, spacing: GamesTheme.spacingSM) {
                    Color(.systemGray5).aspectRatio(4.0 / 3.0, contentMode: .fit)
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
        await loadAllGames(more: false)
        do {
            let matches = try await environment.matchRepository.getMatches(for: uid)   // one fetch, shared with the game query
            var games = try await environment.gameRepository.getMyGames(uid: uid, matches: matches)
            #if DEBUG
            if CommandLine.arguments.contains("-debugEmptyGames") { games = [] }
            #endif
            let entries = games.map { game -> GameEntry in
                let stats = GameStats.compute(matches: matches, uid: uid, gameId: game.id)
                return GameEntry(game: game, record: stats.cardRecord(mode: game.mode))
            }
            .sorted { $0.game.title.localizedCaseInsensitiveCompare($1.game.title) == .orderedAscending }
            withAnimation(reduceMotion ? nil : .snappy) { myGames = entries; phase = .loaded }
            refreshError = nil
            #if DEBUG
            applyDebugLaunchArguments()
            #endif
        } catch {
            if myGames.isEmpty { phase = .failed(error.localizedDescription) }
            else { refreshError = "Couldn't refresh your games. Showing what's saved on this device."; errorTrigger += 1 }
        }
    }

    /// `more` appends the next page; otherwise everything already shown is re-read from the top.
    private func loadAllGames(more: Bool) async {
        if more && isLoadingMore { return }
        if more { isLoadingMore = true }
        defer { if more { isLoadingMore = false } }
        let limit = more ? Self.pageSize : max(Self.pageSize, allGames.count)
        do {
            let page = try await environment.gameRepository.listGames(after: more ? allGames.last : nil, limit: limit)
            if more {
                let known = Set(allGames.map(\.id))
                allGames += page.filter { !known.contains($0.id) }
            } else {
                allGames = page
            }
            hasMoreGames = page.count == limit
            allGamesFailed = false
        } catch {
            allGamesFailed = true
        }
    }

    private func search() async {
        guard trimmedQuery.count >= 2 else { catalogResults = []; isSearching = false; searchFailed = false; return }
        isSearching = true
        searchFailed = false
        try? await Task.sleep(for: .milliseconds(250))   // debounce; a newer query cancels this task
        guard !Task.isCancelled else { return }
        do {
            let results = try await environment.gameRepository.searchGames(query: trimmedQuery, limit: 20)
            guard !Task.isCancelled else { return }
            catalogResults = results
        } catch {
            guard !Task.isCancelled else { return }
            catalogResults = []
            searchFailed = true
        }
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
    /// Simulator walkthrough helpers: `-debugOpenGame`, `-debugOpenGameTitle <t>`, `-debugAddGame`,
    /// `-debugSearch <text>`, `-debugEmptyGames`, `-debugViewer`.
    private func applyDebugLaunchArguments() {
        let args = CommandLine.arguments
        func value(_ flag: String) -> String? {
            guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        if args.contains("-debugOpenGame"), selectedGame == nil { selectedGame = myGames.first?.game }
        if let t = value("-debugOpenGameTitle"), selectedGame == nil { selectedGame = myGames.first { $0.game.title == t }?.game }
        if args.contains("-debugAddGame"), !showingAddGame { showingAddGame = true }
        if let q = value("-debugSearch"), searchText.isEmpty { searchText = q }
        if args.contains("-debugViewer"), viewerItems.isEmpty { Task { await seedViewer() } }
    }

    /// Uploads two generated photos to the in-memory storage and opens the viewer on them (plus one missing item for the error state).
    private func seedViewer() async {
        var items: [MediaPath] = []
        for (i, hue) in [0.55, 0.05].enumerated() {
            let size = CGSize(width: 900, height: 1200)
            let data = UIGraphicsImageRenderer(size: size).jpegData(withCompressionQuality: 0.8) { ctx in
                UIColor(hue: hue, saturation: 0.6, brightness: 0.8, alpha: 1).setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
                let text = "Photo \(i + 1)" as NSString
                text.draw(at: CGPoint(x: 80, y: 500), withAttributes: [.font: UIFont.boldSystemFont(ofSize: 140), .foregroundColor: UIColor.white])
            }
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("dbg\(i).jpg")
            try? data.write(to: url)
            if let up = try? await environment.storageService.uploadMatchMedia(url: url, matchId: "debug") {
                items.append(MediaPath(path: up.path, type: .photo))
            }
        }
        items.append(MediaPath(path: "matches/debug/missing.jpg", type: .photo))
        viewerItems = items
        viewerSelection = args_startIndex
    }

    private var args_startIndex: Int {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "-debugViewerIndex"), i + 1 < args.count, let n = Int(args[i + 1]) { return n }
        return 0
    }
    #endif
}

#Preview("My Games (in-memory)") {
    GamesView().environmentObject(AppEnvironment(useInMemory: true, signedIn: true))
}

#Preview("Dark") {
    GamesView().environmentObject(AppEnvironment(useInMemory: true, signedIn: true)).preferredColorScheme(.dark)
}
